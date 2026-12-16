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
        public fileprivate(set) var revision: UInt64 = 0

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

    private var order: [UUID] = []
    private var head = 0
    private var nextRevision: UInt64 = 0
    private var evicted: [Handle] = []
    private var forgotten = Set<UUID>()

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
        if entries.updateValue(entry, forKey: id) == nil {
            order.append(id)
        }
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
        entries.removeValue(forKey: id)
    }

    /// Forgotten flows that must be dropped now.
    public mutating func takeEvicted() -> [Handle] {
        defer { evicted.removeAll() }
        return evicted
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
            let id = order[head]
            head += 1
            guard let old = entries.removeValue(forKey: id), !Self.rebuildable(old.flow) else { continue }
            if let handle = old.handle {
                evicted.append(handle)
            }
            if forgotten.count >= Self.forgottenLimit {
                forgotten.removeAll(keepingCapacity: true)
            }
            forgotten.insert(id)
        }
        // The order list keeps ids of finished flows until they reach its head or it is compacted, so
        // this stays O(1) amortized.
        if order.count - head > 2 * limit || head > limit {
            let live = entries
            order = order[head...].filter { live[$0] != nil }
            head = 0
        }
    }
}
