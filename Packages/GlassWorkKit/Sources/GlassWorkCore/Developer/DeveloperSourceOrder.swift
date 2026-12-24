/// Reorders visible selections without selecting hidden rows or discarding unavailable identifiers.
public enum DeveloperSourceOrder {
    public static func movingUp(_ id: String, selected: [String], available: [String]) -> [String] {
        var result = selected.isEmpty ? available : selected
        let visible = result.indices.filter { available.contains(result[$0]) }
        guard let position = visible.firstIndex(where: { result[$0] == id }), position > 0 else { return result }
        result.swapAt(visible[position], visible[position - 1])
        return result
    }
}
