import AppKit
import GlassWorkCore

/// Makes a hiding separator wide enough to hide what is left of it, and no wider.
///
/// The menu bar leaves out an item that does not fit, so a separator that is simply very wide disappears itself
/// and hides nothing. This gives the separator the room left of it (see `HiddenBarFit`), then checks that the
/// menu bar still shows it and narrows it when it does not.
@MainActor
final class SeparatorFitter {
    private let item: NSStatusItem
    private let thin: CGFloat
    private(set) var isWide = false
    private var search: HiddenBarFitSearch?
    private var work: Task<Void, Never>?
    /// The room found by searching, per display, so the next time starts from the answer.
    private var foundLimits: [CGDirectDisplayID: CGFloat] = [:]

    /// The menu bar needs a moment to lay out again after a length changes.
    private static let settle = Duration.milliseconds(350)
    private static let measureAttempts = 12

    init(item: NSStatusItem, thin: CGFloat) {
        self.item = item
        self.thin = thin
    }

    func set(_ length: HiddenBarSeparatorLength) {
        let wide = length == .wide
        guard wide != isWide else { return }
        isWide = wide
        if wide {
            fit()
        } else {
            work?.cancel()
            work = nil
            search = nil
            item.length = thin
        }
    }

    /// The display or its arrangement changed: measure again from the thin state.
    func refit() {
        guard isWide else { return }
        foundLimits = [:]
        fit()
    }

    /// Another app's menus may have taken the room: measure again only when the separator is no longer shown.
    func recheck() {
        guard isWide, search == nil, !isShown else { return }
        fit()
    }

    private var isShown: Bool {
        guard let window = item.button?.window, let screen = window.screen else { return false }
        return window.occlusionState.contains(.visible) && window.frame.width < screen.frame.width
    }

    private func fit() {
        work?.cancel()
        search = nil
        let wasWide = item.length != thin
        item.length = thin
        work = Task { [weak self] in
            // Measured thin: only then is the item's frame where the menu bar really draws it.
            for attempt in 0 ..< Self.measureAttempts {
                guard !Task.isCancelled, let self else { return }
                // Already thin and in place when collapsing from the open state: no need to wait.
                if isShown, attempt > 0 || !wasWide { break }
                try? await Task.sleep(for: Self.settle)
            }
            guard let self, isWide, let search = startSearch() else { return }
            self.search = search
            await run()
        }
    }

    private func startSearch() -> HiddenBarFitSearch? {
        guard isShown, let window = item.button?.window, let screen = window.screen else { return nil }
        let chrome = window.frame.width - thin + 2
        // What a search found before is exact. Next to a camera housing the bar keeps some room for its own
        // mark of left-out items; without one the app menus end somewhere unknown, so the search starts wide.
        let limit = foundLimits[screen.displayID]
            ?? screen.auxiliaryTopRightArea.map { $0.minX + HiddenBarFit.overflowReserve }
            ?? screen.frame.minX
        let guess = HiddenBarFit.length(
            separatorMaxX: window.frame.maxX,
            leftLimit: limit,
            chrome: chrome,
            thin: thin
        )
        return HiddenBarFitSearch(thin: thin, guess: guess)
    }

    private func run() async {
        while var search, isWide {
            item.length = search.candidate
            if search.isDone { break }
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled else { return }
            search.report(isShown: isShown)
            self.search = search
        }
        remember()
        search = nil
    }

    private func remember() {
        guard isWide, isShown, let window = item.button?.window, let screen = window.screen else { return }
        // Less the margin `startSearch` adds, so the same room gives the same length again.
        foundLimits[screen.displayID] = window.frame.minX - 2
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0
    }
}
