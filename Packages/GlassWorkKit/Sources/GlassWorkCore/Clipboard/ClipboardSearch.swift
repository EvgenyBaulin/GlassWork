import Foundation
import Observation

public struct ClipboardSearchRequest: Equatable, Sendable {
    public let query: String
    public let kind: ClipboardKind?
    public let revision: UInt64

    public init(query: String, kind: ClipboardKind?, revision: UInt64) {
        self.query = query
        self.kind = kind
        self.revision = revision
    }
}

/// Reads the full text of entries by id and says which contain the query. Used to search past the summaries.
public typealias ClipboardPayloadMatcher = @Sendable (_ ids: [UUID], _ query: String) async -> Set<UUID>

/// Grouping is prepared with search, rather than repeated by each part of a view.
/// Lookup by id keeps indexes into `entries`, not a second copy of every entry.
public struct ClipboardSearchResult: Sendable {
    public let entries: [ClipboardEntry]
    public let pinned: [ClipboardEntry]
    public let recent: [ClipboardEntry]
    public let ordered: [ClipboardEntry]
    public let byID: Lookup
    public var sectionCount: Int { (pinned.isEmpty ? 0 : 1) + (recent.isEmpty ? 0 : 1) }

    public struct Lookup: Sendable {
        fileprivate let entries: [ClipboardEntry]
        fileprivate let positions: [UUID: Int]

        public subscript(id: UUID) -> ClipboardEntry? {
            positions[id].map { entries[$0] }
        }
    }

    public init(entries: [ClipboardEntry] = []) {
        self.entries = entries
        pinned = entries.filter(\.isPinned)
        recent = entries.filter { !$0.isPinned }
        ordered = pinned + recent
        var positions: [UUID: Int] = [:]
        positions.reserveCapacity(entries.count)
        for (position, entry) in entries.enumerated()
            where positions[entry.id] == nil { positions[entry.id] = position }
        byID = Lookup(entries: entries, positions: positions)
    }
}

private struct ClipboardScanKey: Equatable {
    let query: String
    let kind: ClipboardKind?
}

@MainActor
@Observable
public final class ClipboardSearch {
    public private(set) var result: ClipboardSearchResult
    @ObservationIgnored private var generation: UInt64 = 0
    /// What the payload scan already covered for the open query, so a new revision scans only new entries.
    @ObservationIgnored private var scanKey: ClipboardScanKey?
    @ObservationIgnored private var scanned: Set<UUID> = []
    @ObservationIgnored private var scanHits: Set<UUID> = []

    public init(result: ClipboardSearchResult = ClipboardSearchResult()) {
        self.result = result
    }

    /// Searches the summaries first and shows that result. With a `payloads` matcher, the full texts of the
    /// long entries are then scanned in chunks, off the main thread, and each chunk's hits are added as it ends.
    public func update(
        history: ClipboardHistory, request: ClipboardSearchRequest, payloads: ClipboardPayloadMatcher? = nil
    ) async {
        generation &+= 1
        let current = generation
        if !request.query.isEmpty {
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
        }
        guard !Task.isCancelled else { return }
        let worker = Task.detached(priority: .userInitiated) {
            ClipboardSearchResult(entries: history.matching(request.query, kind: request.kind))
        }
        let next = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, generation == current else { return }
        result = next
        guard let payloads, !request.query.isEmpty else { return }
        let key = ClipboardScanKey(query: request.query, kind: request.kind)
        if scanKey != key {
            scanKey = key
            scanned = []
            scanHits = []
        }
        let found = Set(next.entries.map(\.id))
        let pending = history.entries.filter {
            $0.isSummary && !found.contains($0.id) && !scanned.contains($0.id)
                && (request.kind == nil || $0.kind == request.kind)
        }
        var hits = found.union(scanHits)
        if hits.count != found.count {
            result = ClipboardSearchResult(entries: history.entries.filter { hits.contains($0.id) })
        }
        for start in stride(from: 0, to: pending.count, by: Self.chunkSize) {
            let chunk = pending[start ..< min(start + Self.chunkSize, pending.count)].map(\.id)
            let matched = await payloads(chunk, request.query)
            guard !Task.isCancelled, generation == current else { return }
            scanned.formUnion(chunk)
            guard !matched.isEmpty else { continue }
            scanHits.formUnion(matched)
            hits.formUnion(matched)
            result = ClipboardSearchResult(entries: history.entries.filter { hits.contains($0.id) })
        }
    }

    private static let chunkSize = 25
}
