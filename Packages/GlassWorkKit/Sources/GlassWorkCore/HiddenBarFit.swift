import Foundation

/// How wide the separator has to be to hide what is left of it.
///
/// The menu bar lays its items out from the right and shows only those that fit: an item that does not fit is
/// left out together with everything further left, and an item wider than the bar is ignored altogether. So the
/// separator is made exactly as wide as the room left of it. It still fits, and nothing left of it does.
public enum HiddenBarFit {
    /// The room the menu bar keeps right of the camera housing for its own mark of left-out items (measured:
    /// the widest separator it showed began 120 pt right of the housing). Only a first guess; a search corrects it.
    public static let overflowReserve: CGFloat = 120

    /// `chrome`: how much wider the item's window is than the length it was given.
    public static func length(separatorMaxX: CGFloat, leftLimit: CGFloat, chrome: CGFloat, thin: CGFloat) -> CGFloat {
        max(thin, (separatorMaxX - leftLimit - chrome).rounded(.down))
    }
}

/// Finds the widest separator the menu bar still shows when the room left of it is not known for sure.
///
/// The first guess is tried as it is. When the menu bar leaves the separator out, the search halves the range
/// between a length known to be shown and one known not to be until they are close.
public struct HiddenBarFitSearch: Sendable, Equatable {
    /// Closer than the narrowest menu bar item, so nothing fits in what is left over.
    public static let resolution: CGFloat = 16

    /// The length to try now. The answer once `isDone`.
    public private(set) var candidate: CGFloat
    public private(set) var isDone = false
    private var shown: CGFloat
    private var notShown: CGFloat
    private var isFirst = true

    public init(thin: CGFloat, guess: CGFloat) {
        shown = thin
        notShown = max(thin, guess)
        candidate = max(thin, guess)
        isDone = guess <= thin
    }

    /// Call with whether the menu bar shows the separator at `candidate`.
    public mutating func report(isShown: Bool) {
        guard !isDone else { return }
        if isShown, isFirst {
            isDone = true
            return
        }
        isFirst = false
        if isShown {
            shown = candidate
        } else {
            notShown = candidate
        }
        if notShown - shown <= Self.resolution {
            candidate = shown
            isDone = true
        } else {
            candidate = ((shown + notShown) / 2).rounded()
        }
    }
}
