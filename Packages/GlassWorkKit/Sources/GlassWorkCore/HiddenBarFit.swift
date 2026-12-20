import Foundation

/// How long the hiding separator has to be to push everything left of it out of the menu bar.
///
/// The menu bar lays its items out from the right and shows only those that fit: an item that does not fit is
/// left out together with everything further left, and an item wider than the bar is ignored altogether. So the
/// separator is made as long as the room left of it, then shortened a step at a time while the menu bar leaves
/// the separator itself out.
public enum HiddenBarFit {
    /// The room the menu bar keeps right of the camera housing for its own mark of left-out items (measured:
    /// the widest separator it showed began 120 pt right of the housing).
    public static let overflowReserve: CGFloat = 120
    /// Without a camera housing the app menus end somewhere unknown: a fifth of the width is left to them.
    public static let menusShare: CGFloat = 0.2
    /// Narrower than the narrowest menu bar item, so nothing fits in the room a step leaves over.
    public static let step: CGFloat = 16
    public static let maxSteps = 24

    /// The left edge of the room the separator may fill. `notchRightMinX` is where the right part of a notched
    /// display's menu bar begins.
    public static func leftLimit(screenMinX: CGFloat, screenWidth: CGFloat, notchRightMinX: CGFloat?) -> CGFloat {
        if let notchRightMinX {
            return notchRightMinX + overflowReserve
        }
        return screenMinX + (screenWidth * menusShare).rounded()
    }

    /// `rightEdge`: where the separator ends, which is where the toggle begins. `chrome`: how much wider the
    /// item's window is than the length it was given. Never wider than the display, never narrower than `thin`.
    public static func length(
        rightEdge: CGFloat,
        leftLimit: CGFloat,
        chrome: CGFloat,
        thin: CGFloat,
        screenWidth: CGFloat
    ) -> CGFloat {
        let room = (rightEdge - leftLimit - chrome).rounded(.down)
        return min(max(thin, room), max(thin, screenWidth - chrome - 1))
    }

    /// The next length to try when the menu bar left the separator out at `length`. Nil when it cannot get
    /// shorter, or after `maxSteps` shortenings from the first guess.
    public static func shorter(than length: CGFloat, thin: CGFloat, taken: Int) -> CGFloat? {
        guard taken < maxSteps, length - step > thin else { return nil }
        return length - step
    }
}
