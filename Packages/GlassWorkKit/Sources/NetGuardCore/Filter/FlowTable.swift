import Foundation

/// The flows the filter keeps inspecting, bounded to `limit`, oldest forgotten first.
///
/// Every stored entry has a revision. A result computed outside the filter's lock (a name read from the
/// first bytes, a class after a rules change) is stored only if the entry still has the revision it was
/// computed from, so a slower update can never overwrite a newer one.
///
/// A forgotten flow whose class cannot be rebuilt from the flow itself (its name came from its bytes, or
/// was still being read) must not come back as an unnamed flow: it is handed out for dropping.
public struct FlowTable<Handle> {
    public struct Entry {
        public var handle: Handle?
        public var token: Data?
        public var flow: TrackedFlow
        public var outboundDone = false
        public var inboundDone = false
        /// When the flow first had to wait for more bytes to read its name.
        public var waitingSince: Date?
        public fileprivate(set) var revision: UInt64 = 0
        /// Position in the eviction order; an id stored again after removal gets a new one.
        fileprivate var slot: UInt64 = 0

        public init(handle: Handle?, token: Data?, flow: TrackedFlow) {
            self.handle = handle
            self.token = token
            self.flow = flow
        }
    }

    public static var forgottenLimit: Int {
        4096
    }

    public let limit: Int
    public private(set) var entries: [UUID: Entry] = [:]
    /// Flows counted as having no determinable name (block-listed mode).
    public private(set) var undetermined = 0
    /// Outbound bytes held by all stored flows while their names are read.
    public private(set) var heldBytes = 0

    private var order: [(id: UUID, slot: UInt64)] = []
    private var head = 0
    private var nextRevision: UInt64 = 0
    private var nextSlot: UInt64 = 0
    private var evicted: [Handle] = []
    private var forgotten = Set<UUID>()
    /// The ids in `forgotten`, oldest first from `forgottenHead`: the oldest goes when the set is full.
    private var forgottenOrder: [UUID] = []
    private var forgottenHead = 0

    public init(limit: Int) {
        self.limit = limit
    }

    public subscript(id: UUID) -> Entry? {
        entries[id]
    }

    /// Stores `entry` when the stored entry still has revision `expected` (nil: nothing is stored).
    /// Counts a flow without a determinable name once. Returns false when another update came first.
    @discardableResult
    public mutating func commit(_ id: UUID, _ entry: Entry, expected: UInt64?, decider: FlowDecider) -> Bool {
        guard entries[id]?.revision == expected else { return false }
        var entry = entry
        nextRevision &+= 1
        entry.revision = nextRevision
        noteUndetermined(&entry.flow, decider: decider)
        if let old = entries[id] {
            entry.slot = old.slot
            heldBytes -= old.flow.prefix.count
        } else {
            nextSlot &+= 1
            entry.slot = nextSlot
            order.append((id, nextSlot))
        }
        heldBytes += entry.flow.prefix.count
        entries[id] = entry
        evictOverflow()
        return true
    }

    /// Counts a flow without a determinable name once (also for flows that are not stored: dropped or
    /// paused at the start).
    public mutating func noteUndetermined(_ flow: inout TrackedFlow, decider: FlowDecider) {
        guard !flow.countedUndetermined, flow.info.nameFinal,
              decider.isUndeterminedName(flow.info, class: flow.flowClass)
        else { return }
        flow.countedUndetermined = true
        undetermined += 1
    }

    @discardableResult
    public mutating func remove(_ id: UUID) -> Entry? {
        let old = entries.removeValue(forKey: id)
        heldBytes -= old?.flow.prefix.count ?? 0
        return old
    }

    /// Forgotten flows that must be dropped now.
    public mutating func takeEvicted() -> [Handle] {
        defer { evicted.removeAll() }
        return evicted
    }

    /// Removes a flow the filter has dropped; any data it still shows is dropped too (it is never rebuilt
    /// from the flow, which would lose what was read from its bytes).
    @discardableResult
    public mutating func drop(_ id: UUID) -> Entry? {
        remember(id)
        return remove(id)
    }

    /// Remembers a dropped flow; past `forgottenLimit` the oldest remembered one is let go, so a flow
    /// dropped just now is always remembered.
    public mutating func remember(_ id: UUID) {
        guard forgotten.insert(id).inserted else { return }
        if forgottenOrder.count < Self.forgottenLimit {
            forgottenOrder.append(id)
            return
        }
        forgotten.remove(forgottenOrder[forgottenHead])
        forgottenOrder[forgottenHead] = id
        forgottenHead = (forgottenHead + 1) % Self.forgottenLimit
    }

    /// The flow was forgotten although it could not be rebuilt: any data it still shows is dropped.
    public func wasForgotten(_ id: UUID) -> Bool {
        forgotten.contains(id)
    }

    static func rebuildable(_ flow: TrackedFlow) -> Bool {
        flow.info.nameFinal && !flow.nameFromBytes
    }

    private mutating func evictOverflow() {
        while entries.count > limit, head < order.count {
            let (id, slot) = order[head]
            head += 1
            // A later entry under the same id keeps its own place in the order.
            guard entries[id]?.slot == slot, let old = remove(id), !Self.rebuildable(old.flow) else { continue }
            if let handle = old.handle {
                evicted.append(handle)
            }
            remember(id)
        }
        // The order list keeps ids of finished flows until they reach its head or it is compacted, so
        // this stays O(1) amortized.
        if order.count - head > 2 * limit || head > limit {
            let live = entries
            order = order[head...].filter { live[$0.id]?.slot == $0.slot }
            head = 0
        }
    }
}
