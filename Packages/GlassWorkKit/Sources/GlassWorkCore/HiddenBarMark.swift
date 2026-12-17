/// Which mark the hiding separator draws.
///
/// Once items are left out, the menu bar draws its own double chevron next to them, and that chevron shows them.
/// A second arrow of ours beside it would only raise the question of which one to press, so collapsed, the
/// separator draws nothing. Open, it draws the same kind of double chevron, pointing the way the items go.
public enum HiddenBarMark {
    public static let hide = "chevron.right.2"

    public static func symbol(isCollapsed: Bool) -> String? {
        isCollapsed ? nil : hide
    }
}
