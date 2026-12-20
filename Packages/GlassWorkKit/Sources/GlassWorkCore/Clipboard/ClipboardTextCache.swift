import Foundation
import Synchronization

/// Full texts read back from disk, least recently used first out, capped by bytes.
/// Rebuildable, so it is the first thing to go under memory pressure.
final class ClipboardTextCache: Sendable {
    static let defaultLimit = 4 * 1024 * 1024

    private struct State {
        var texts: [UUID: String] = [:]
        var order: [UUID] = []
        var bytes = 0
    }

    private let limit: Int
    private let state = Mutex(State())

    init(limit: Int = ClipboardTextCache.defaultLimit) {
        self.limit = max(limit, 0)
    }

    var byteCount: Int { state.withLock(\.bytes) }
    var count: Int { state.withLock { $0.texts.count } }

    func text(for id: UUID) -> String? {
        state.withLock { state in
            guard let text = state.texts[id] else { return nil }
            state.order.removeAll { $0 == id }
            state.order.append(id)
            return text
        }
    }

    /// A text bigger than the whole cache is not kept.
    func set(_ text: String, for id: UUID) {
        let cost = text.utf8.count
        guard cost <= limit else { return }
        state.withLock { state in
            if let old = state.texts.removeValue(forKey: id) {
                state.bytes -= old.utf8.count
                state.order.removeAll { $0 == id }
            }
            state.texts[id] = text
            state.order.append(id)
            state.bytes += cost
            while state.bytes > limit, let oldest = state.order.first {
                state.order.removeFirst()
                if let removed = state.texts.removeValue(forKey: oldest) { state.bytes -= removed.utf8.count }
            }
        }
    }

    func remove(_ id: UUID) {
        state.withLock { state in
            if let old = state.texts.removeValue(forKey: id) {
                state.bytes -= old.utf8.count
                state.order.removeAll { $0 == id }
            }
        }
    }

    func removeAll() {
        state.withLock { $0 = State() }
    }
}
