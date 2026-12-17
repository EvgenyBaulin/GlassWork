/// Which mark the hiding separator draws.
///
/// Once items are left out, the menu bar draws its own double chevron next to them, and that chevron shows them.
/// A second arrow of ours beside it would only raise the question of which one to press, so collapsed, the
/// separator draws nothing. Open, it draws the same kind of double chevron, pointing the way the items go.
public enum HiddenBarMark {
    public static let hide = "chevron.right.2"

    public static let show = "chevron.left.2"

    /// `systemDrawsMark`: the menu bar draws its own mark for left-out items (macOS 27 and later). Earlier the
    /// separator is the only way back, so it keeps its arrow.
    public static func symbol(isCollapsed: Bool, systemDrawsMark: Bool) -> String? {
        guard isCollapsed else { return hide }
        return systemDrawsMark ? nil : show
    }
}
