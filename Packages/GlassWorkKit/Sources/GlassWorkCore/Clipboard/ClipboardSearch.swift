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

/// Grouping is prepared with search, rather than repeated by each part of a view.
public struct ClipboardSearchResult: Sendable {
    public let entries: [ClipboardEntry]
    public let pinned: [ClipboardEntry]
    public let recent: [ClipboardEntry]
    public let ordered: [ClipboardEntry]
    public let byID: [UUID: ClipboardEntry]
    public var sectionCount: Int { (pinned.isEmpty ? 0 : 1) + (recent.isEmpty ? 0 : 1) }

    public init(entries: [ClipboardEntry] = []) {
        self.entries = entries
        pinned = entries.filter(\.isPinned)
        recent = entries.filter { !$0.isPinned }
        ordered = pinned + recent
        byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

@MainActor
@Observable
public final class ClipboardSearch {
    public private(set) var result: ClipboardSearchResult
    @ObservationIgnored private var generation: UInt64 = 0

    public init(result: ClipboardSearchResult = ClipboardSearchResult()) {
        self.result = result
    }

    public func update(history: ClipboardHistory, request: ClipboardSearchRequest) async {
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
    }
}
