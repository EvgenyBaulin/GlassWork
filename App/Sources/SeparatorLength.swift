import AppKit
import GlassWorkCore

/// Gives an invisible separator the length that pushes what is left of it out of the menu bar, and back to a
/// thin one to show it again.
///
/// The menu bar leaves out an item that does not fit, so the length starts at the room left of the separator
/// (`HiddenBarFit`) and is shortened a step at a time while the menu bar leaves the separator itself out.
@MainActor
final class SeparatorLength {
    typealias Anchor = (edge: CGFloat, screen: NSScreen)

    private let item: NSStatusItem
    private let thin: CGFloat
    /// Where the separator ends, as seen from the item right of it. For when its own window says nothing.
    private let fallback: () -> Anchor?
    private(set) var isWide = false
    private var task: Task<Void, Never>?

    /// The menu bar needs a moment to lay out again after a length changes.
    private static let settle = Duration.milliseconds(300)
    /// How long to wait for the item to be placed on a display.
    private static let placementAttempts = 20
    /// An estimate of how much wider the item's window is than its length.
    private static let chrome: CGFloat = 4

    init(item: NSStatusItem, thin: CGFloat, fallback: @escaping () -> Anchor?) {
        self.item = item
        self.thin = thin
        self.fallback = fallback
    }

    func set(wide: Bool) {
        guard wide != isWide else { return }
        isWide = wide
        if wide {
            start()
        } else {
            task?.cancel()
            task = nil
            item.length = thin
        }
    }

    /// The room changed (a display, an app's menus, the items right of the separator): fit again.
    func refit() {
        guard isWide else { return }
        start()
    }

    private var window: NSWindow? {
        item.button?.window
    }

    private var isShown: Bool {
        guard let window, let screen = window.screen, window.frame.height > 0 else { return false }
        return window.occlusionState.contains(.visible) && window.frame.width < screen.frame.width
    }

    private var anchor: Anchor? {
        if isShown, let window, let screen = window.screen {
            return (window.frame.maxX, screen)
        }
        return fallback()
    }

    private func start() {
        task?.cancel()
        task = Task { [weak self] in
            await self?.fit()
        }
    }

    private func fit() async {
        guard let found = await settledAnchor() else { return }
        let first = guess(for: found)
        // Already shown at about this length: nothing to do, and nothing to flicker.
        if item.length > thin, isShown, abs(item.length - first) < HiddenBarFit.step { return }
        var length = first
        var taken = 0
        while true {
            item.length = length
            guard length > thin else { return }
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled else { return }
            if isShown { return }
            guard let next = HiddenBarFit.shorter(than: length, thin: thin, taken: taken) else { break }
            length = next
            taken += 1
        }
        // Never shown: the menu bar has left the separator out with what was left of it, which is the point.
        item.length = first
    }

    /// Where the separator ends once the menu bar has laid out. Read at once it is stale: the windows still have
    /// the places from before the other separator changed its length, and a new item has no place yet. So it is
    /// read until it says the same twice in a row.
    private func settledAnchor() async -> Anchor? {
        var last: Anchor?
        for _ in 0 ..< Self.placementAttempts {
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled else { return nil }
            let next = anchor
            if let next, next.edge == last?.edge { return next }
            last = next
        }
        return last
    }

    private func guess(for anchor: Anchor) -> CGFloat {
        let screen = anchor.screen
        let limit = HiddenBarFit.leftLimit(
            screenMinX: screen.frame.minX,
            screenWidth: screen.frame.width,
            notchRightMinX: screen.auxiliaryTopRightArea.map(\.minX)
        )
        return HiddenBarFit.length(
            rightEdge: anchor.edge,
            leftLimit: limit,
            chrome: Self.chrome,
            thin: thin,
            screenWidth: screen.frame.width
        )
    }
}
