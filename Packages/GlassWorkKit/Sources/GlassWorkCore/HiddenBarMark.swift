/// The one mark the hiding feature draws: the toggle right of the separators.
///
/// It points left while the items are shown (a click hides them) and right while they are hidden (a click
/// brings them back). The separators draw nothing, so there is never more than one mark.
public enum HiddenBarMark {
    /// Shown items: the arrow of the way they go when hidden.
    public static let shown = "chevron.left"

    /// Hidden items: the arrow back.
    public static let hidden = "chevron.right"

    public static func symbol(isCollapsed: Bool) -> String {
        isCollapsed ? hidden : shown
    }

    /// The count drawn before the arrow while items are hidden, as "+3". Nothing while they are shown, when
    /// none are hidden, or when the count is not known.
    public static func count(_ hidden: Int?, isCollapsed: Bool) -> String? {
        guard isCollapsed, let hidden, hidden > 0 else { return nil }
        return hidden > 99 ? "+99" : "+\(hidden)"
    }
}
