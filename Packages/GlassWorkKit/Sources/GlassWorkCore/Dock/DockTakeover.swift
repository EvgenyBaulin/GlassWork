import Foundation

/// The system Dock's preferences that hiding it changes. An absent value means the owner never set the key.
public struct DockHideSettings: Equatable, Sendable {
    public var autoHides: Bool?
    public var delay: Double?

    public init(autoHides: Bool? = nil, delay: Double? = nil) {
        self.autoHides = autoHides
        self.delay = delay
    }

    /// What keeps the system Dock out of the way.
    public static let hidden = DockHideSettings(autoHides: true, delay: 1000)
}

/// Everything taking over the system Dock touches.
public protocol DockPreferencesStore {
    /// The system Dock's current values.
    func read() -> DockHideSettings
    /// False when the values could not be stored. A nil value removes the key.
    func write(_ settings: DockHideSettings) -> Bool
    /// GlassWork's own copy of the originals. Nil while the system Dock is untouched.
    var original: DockHideSettings? { get nonmutating set }
    /// Records which process holds the Dock hidden; nil removes the record.
    func setOwner(_ pid: Int32?)
    /// Restarts the system Dock so that it reads its preferences. False when macOS refused.
    func restart() -> Bool
}

public enum DockTakeoverResult: Equatable, Sendable {
    case hidden
    /// No watchdog could be started, so the system Dock was not hidden.
    case noWatchdog
    /// macOS refused to store the settings or to restart the Dock.
    case refused
    /// The system Dock could not be given back.
    case notRestored
}

/// Hides the system Dock and gives it back. The originals are saved once and only dropped after they are back.
public struct DockTakeover<Store: DockPreferencesStore> {
    public let store: Store

    public init(store: Store) {
        self.store = store
    }

    /// The system Dock is hidden only with a watchdog to give it back after a crash. When hiding is not possible
    /// it is left, or put back, as it was.
    public func takeOver(pid: Int32, watchdogRunning: Bool) -> DockTakeoverResult {
        guard watchdogRunning else {
            restore()
            return .noWatchdog
        }
        store.setOwner(pid)
        if store.original == nil {
            var current = store.read()
            // Hidden values with nothing saved are left over from a takeover, never the owner's own: keeping them
            // as "original" would hide the Dock for good.
            if current == .hidden {
                current = DockHideSettings()
            }
            store.original = current
        } else if store.read() == .hidden {
            // Still hidden since an earlier run: nothing to change, and no restart.
            return .hidden
        }
        guard store.write(.hidden), store.restart() else {
            restore()
            return .refused
        }
        return .hidden
    }

    /// Hides it again if its auto-hide was turned off while GlassWork's Dock stands in.
    public func keepHidden() {
        guard store.original != nil, store.read().autoHides != true else { return }
        if store.write(.hidden) {
            _ = store.restart()
        }
    }

    /// Puts the originals back; absent keys are removed again. False keeps the saved copy for another attempt.
    @discardableResult
    public func restore() -> Bool {
        store.setOwner(nil)
        guard let original = store.original else { return true }
        guard store.write(original), store.restart() else { return false }
        store.original = nil
        return true
    }

    /// `restore()` with one more try: macOS now and then refuses to restart the Dock the first time.
    @discardableResult
    public func restoreRetrying() -> Bool {
        restore() || restore()
    }

    /// The owner asked for their Dock back. Works with nothing saved too: hidden values are removed, and the Dock
    /// is restarted in any case.
    @discardableResult
    public func forceRestore() -> Bool {
        if store.original != nil {
            return restore()
        }
        store.setOwner(nil)
        if store.read() == .hidden, !store.write(DockHideSettings()) {
            return false
        }
        return store.restart()
    }
}
