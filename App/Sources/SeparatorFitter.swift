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
    /// The length that last fitted, per display. Tried first, so hiding again does not search in sight. Kept
    /// across launches: the first hiding after a launch would otherwise search, and show it.
    private var foundLengths: [CGDirectDisplayID: CGFloat] {
        get {
            let saved = UserDefaults.standard.dictionary(forKey: lengthsKey) as? [String: Double] ?? [:]
            return Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in
                CGDirectDisplayID(key).map { ($0, CGFloat(value)) }
            })
        }
        set {
            let saved = Dictionary(uniqueKeysWithValues: newValue.map { (String($0.key), Double($0.value)) })
            UserDefaults.standard.set(saved, forKey: lengthsKey)
        }
    }

    private var lengthsKey: String {
        "SeparatorLengths." + (item.autosaveName ?? "separator")
    }

    private var watchers: [NSObjectProtocol] = []
    private var watchedWindow: NSWindow?
    private var adjusting: Task<Void, Never>?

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
            fitFromKnownLength()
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
        foundLengths = [:]
        fit()
    }

    /// The length that fitted last time is most likely right again: set it at once and search only when the
    /// menu bar leaves the separator out. Going thin first would show every hidden item for a moment.
    private func fitFromKnownLength() {
        guard let window = item.button?.window, let screen = window.screen,
              let known = foundLengths[screen.displayID]
        else {
            fit()
            return
        }
        work?.cancel()
        search = HiddenBarFitSearch(thin: thin, guess: known)
        work = Task { [weak self] in
            await self?.run()
        }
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
        foundLengths[screen.displayID] = item.length
        watch(window)
    }

    // MARK: Following the menu bar

    /// Items right of the separator grow and shrink as their figures change, which moves the separator: it
    /// follows, so it neither runs out of room (and leaves the menu bar, showing everything) nor leaves room
    /// for a hidden item to come back.
    private func watch(_ window: NSWindow) {
        guard window !== watchedWindow else { return }
        watchers.forEach(NotificationCenter.default.removeObserver)
        watchedWindow = window
        watchers = [
            NSWindow.didMoveNotification,
            NSWindow.didResizeNotification,
            NSWindow.didChangeOcclusionStateNotification,
        ].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.adjustSoon() }
            }
        }
    }

    private func adjustSoon() {
        guard isWide, search == nil, adjusting == nil else { return }
        adjusting = Task { [weak self] in
            // Several changes come together: look once they have settled.
            try? await Task.sleep(for: Self.settle)
            guard let self else { return }
            adjusting = nil
            adjust()
        }
    }

    private func adjust() {
        guard isWide, search == nil, let window = item.button?.window, let screen = window.screen else { return }
        guard isShown else {
            // Left out of the menu bar: try a little narrower first, then search.
            let shorter = max(thin, item.length - HiddenBarFitSearch.resolution * 2)
            foundLengths[screen.displayID] = shorter
            fitFromKnownLength()
            return
        }
        guard let limit = foundLimits[screen.displayID] else { return }
        let slack = window.frame.minX - 2 - limit
        // Room opened up left of the separator: take it, so nothing hidden fits there.
        guard slack > HiddenBarFitSearch.resolution / 2 else { return }
        item.length += slack.rounded()
        foundLengths[screen.displayID] = item.length
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0
    }
}
