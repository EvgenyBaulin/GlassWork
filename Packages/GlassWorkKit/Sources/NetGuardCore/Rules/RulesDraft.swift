import Foundation

/// The rule text one editor is working on. Several editors can be open on the same saved rules, so an editor
/// writes only what it changed itself: an untouched one follows the saved text, and one with unsaved edits
/// takes over the lines added or removed elsewhere instead of overwriting them.
public struct RulesDraft: Equatable, Sendable {
    public var text: String
    /// The saved text the edits started from.
    public private(set) var base: String

    public init(_ saved: String) {
        text = saved
        base = saved
    }

    public var isEdited: Bool {
        text != base
    }

    /// Call whenever the saved text may have changed, and before and after saving.
    public mutating func sync(saved: String) {
        guard saved != base else { return }
        if !isEdited {
            text = saved
        } else if saved != text {
            text = Self.merged(text, base: base, saved: saved)
        }
        base = saved
    }

    private static func merged(_ draft: String, base: String, saved: String) -> String {
        func lines(_ text: String) -> [String] {
            text.isEmpty ? [] : text.components(separatedBy: "\n")
        }
        let old = Set(lines(base))
        let new = lines(saved)
        let removed = old.subtracting(new)
        var result = lines(draft).filter { !removed.contains($0) }
        let present = Set(result)
        result += new.filter { !old.contains($0) && !present.contains($0) }
        return result.joined(separator: "\n")
    }
}
