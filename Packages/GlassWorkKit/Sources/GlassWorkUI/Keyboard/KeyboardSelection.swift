import Foundation

/// Finder-style selection: preserve identity, then clamp the old position when rows disappear.
enum KeyboardSelection {
    static func clamped(_ index: Int?, count: Int) -> Int? {
        guard count > 0 else { return nil }
        return min(max(index ?? 0, 0), count - 1)
    }

    static func moved(_ index: Int?, by step: Int, count: Int) -> Int? {
        guard let current = clamped(index, count: count) else { return nil }
        return clamped(index == nil ? 0 : current + step, count: count)
    }

    static func reconciled<ID: Equatable>(_ selected: ID?, old: [ID], new: [ID]) -> ID? {
        guard let selected else { return nil }
        if new.contains(selected) { return selected }
        let index = old.firstIndex(of: selected)
        return clamped(index, count: new.count).map { new[$0] }
    }
}
