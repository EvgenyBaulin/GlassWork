/// Which mark the hiding separator draws.
///
/// Open, the separator draws a double chevron pointing the way the items go. Collapsed, its arrow opens the
/// Hidden Bar. From macOS 27 the menu bar also draws its own double chevron next to the items it left out, so the
/// separator's arrow is a single chevron there, to tell the two apart.
public enum HiddenBarMark {
    public static let hide = "chevron.right.2"

    public static let show = "chevron.left.2"

    /// The arrow that opens the Hidden Bar beside the menu bar's own mark.
    public static let openBar = "chevron.left"

    /// `systemDrawsMark`: the menu bar draws its own mark for left-out items (macOS 27 and later).
    public static func symbol(isCollapsed: Bool, systemDrawsMark: Bool) -> String {
        guard isCollapsed else { return hide }
        return systemDrawsMark ? openBar : show
    }
}
