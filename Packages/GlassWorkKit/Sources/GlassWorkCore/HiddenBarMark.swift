/// Which mark the hiding separator draws.
///
/// Open, the separator draws a double chevron pointing the way the items go. Collapsed, its arrow brings them
/// back. From macOS 27 the menu bar draws its own double chevron next to the items it left out, and that one
/// already shows them, so the separator draws nothing there.
public enum HiddenBarMark {
    public static let hide = "chevron.right.2"

    public static let show = "chevron.left.2"

    /// `systemDrawsMark`: the menu bar draws its own mark for left-out items (macOS 27 and later).
    public static func symbol(isCollapsed: Bool, systemDrawsMark: Bool) -> String? {
        guard isCollapsed else { return hide }
        return systemDrawsMark ? nil : show
    }

    /// The count drawn at the separator's right end while items are hidden, as "+3". Nothing while they are
    /// shown, when none are hidden, or when the count is not known.
    public static func count(_ hidden: Int?, isCollapsed: Bool) -> String? {
        guard isCollapsed, let hidden, hidden > 0 else { return nil }
        return hidden > 99 ? "+99" : "+\(hidden)"
    }
}
