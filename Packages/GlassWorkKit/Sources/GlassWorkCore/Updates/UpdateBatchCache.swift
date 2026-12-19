import Foundation

/// Bounded readers rotate through their inventory, retaining observations from previous batches.
/// A checked item with no updates clears its previous rows; a failed item keeps them.
actor UpdateBatchCache {
    private var offset = 0
    private var cached: [String: [AvailableUpdate]] = [:]

    func select(_ inventory: [String], limit: Int) -> [String] {
        var seen: Set<String> = []
        let items = inventory.filter { seen.insert($0).inserted }
        cached = cached.filter { seen.contains($0.key) }
        guard !items.isEmpty else { offset = 0; return [] }
        let count = min(max(0, limit), items.count)
        let start = offset % items.count
        let selection = (0 ..< count).map { items[(start + $0) % items.count] }
        offset = (start + count) % items.count
        return selection
    }

    func record(_ observations: [String: [AvailableUpdate]]) -> [AvailableUpdate] {
        cached.merge(observations) { _, latest in latest }
        return cached.values.flatMap(\.self).sorted { $0.id < $1.id }
    }
}
