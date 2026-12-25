import AppKit
import ApplicationServices
import Carbon.HIToolbox
import GlassWorkCore
import GlassWorkUI
import SwiftUI

extension PasteAccess {
    /// The Clipboard settings ask through the app's own permission flow.
    static var app: PasteAccess {
        PasteAccess(
            isTrusted: { Accessibility.isTrusted },
            request: { Task { await PermissionAsker.fix(.accessibility, isNotAsked: false) } },
            openSettings: { Accessibility.openSettings() }
        )
    }
}

/// Accessibility is needed to press ⌘V in another app and to move another app's windows.
@MainActor
enum Accessibility {
    /// Only looks. It never shows a macOS dialog, so it is safe to call from a view.
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Shows the macOS dialog. Only the "Paste on click" switch calls this, at the moment it is turned on.
    /// Window Tiles must not: it checks `isTrusted` and points to System Settings with `openSettings()`.
    static func requestAccess() {
        // The literal value of kAXTrustedCheckOptionPrompt, which Swift 6 treats as shared mutable state.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func openSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Does nothing without access: an untrusted app must not try to type into others.
    static func pressPaste() {
        guard isTrusted else { return }
        let source = CGEventSource(stateID: .combinedSessionState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cgAnnotatedSessionEventTap)
        }
    }
}

/// The real pasteboard, seen through what capture needs.
@MainActor
private struct SystemPasteboard: PasteboardReading {
    let board: NSPasteboard

    var typeNames: [String] {
        board.types?.map(\.rawValue) ?? []
    }

    func plainText() -> String? {
        board.string(forType: .string)
    }

    func declaredSource() -> String? {
        board.string(forType: NSPasteboard.PasteboardType("org.nspasteboard.source"))
    }

    func filePaths() -> [String] {
        guard board.types?.contains(.fileURL) == true else { return [] }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL]
        return urls?.map { $0.path(percentEncoded: false) } ?? []
    }

    func colorHex() -> String? {
        guard board.types?.contains(.color) == true,
              let color = NSColor(from: board)?.usingColorSpace(.sRGB)
        else { return nil }
        let channels = [color.redComponent, color.greenComponent, color.blueComponent]
        return "#" + channels.map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }

    func imagePNG(limit: Int) -> Data? {
        if let png = board.data(forType: .png) {
            return png.count <= limit ? png : nil
        }
        return nil
    }

    func imageTIFF() -> Data? {
        board.data(forType: .tiff)
    }
}

/// Watches the pasteboard, puts entries back on it and owns the quick paste panel.
///
/// Nothing here touches the general pasteboard until recording is turned on: macOS shows an access
/// alert for programmatic reads, so that moment has to be the user's choice.
@MainActor
final class ClipboardController {
    private unowned let model: AppModel
    private var timer: Timer?
    private var lastChange = 0
    private var captureTask: Task<Void, Never>?
    private var useTask: Task<Void, Never>?
    private var isWanted = false
    private var isPaused = false
    private var quickPanel: GlassPanel?
    private var dismissal: TransientDismissal?

    /// A copy lasts until the next poll, so a fast second copy is only lost below this interval.
    private static let pollInterval: TimeInterval = 0.5
    /// Long enough for the panel to close and the other app to take the keyboard back.
    private static let pasteDelay = Duration.milliseconds(120)

    private var store: ClipboardStore {
        model.monitor.clipboard
    }

    /// The last app other than GlassWork that was in front: where a paste from the main window goes.
    private var lastExternalApp: NSRunningApplication?

    init(model: AppModel) {
        self.model = model
        model.shortcuts.bind(.quickPaste) { [weak self] in self?.toggleQuickPaste() }
        lastExternalApp = Self.external(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app = Self.external(app) { self?.lastExternalApp = app }
            }
        }
    }

    private static func external(_ app: NSRunningApplication?) -> NSRunningApplication? {
        app?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : app
    }

    /// Brings the app that should get the paste to the front and waits until it is there. False when it never
    /// was, so the paste is dropped instead of landing in GlassWork or in an app the user moved on to.
    private func restoreDestination(_ target: NSRunningApplication?) async -> Bool {
        guard let target, !target.isTerminated else { return false }
        if NSWorkspace.shared.frontmostApplication != target {
            target.activate()
        }
        for _ in 0 ..< 20 {
            if NSWorkspace.shared.frontmostApplication == target { return true }
            do { try await Task.sleep(for: .milliseconds(30)) } catch { return false }
        }
        return NSWorkspace.shared.frontmostApplication == target
    }

    func apply(_ settings: ClipboardSettings, isEnabled: Bool) {
        isWanted = settings.isRecording && isEnabled
        update()
    }

    /// Nothing is read during sleep, on a locked screen or for another user.
    func setPaused(_ paused: Bool) {
        isPaused = paused
        update()
    }

    private func update() {
        let shouldRun = isWanted && !isPaused
        guard shouldRun != (timer != nil) else { return }
        if shouldRun {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        // What is already there was not copied now, and reading it would raise the alert for no reason.
        lastChange = NSPasteboard.general.changeCount
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        model.shortcuts.setActive(.quickPaste, true)
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        model.shortcuts.setActive(.quickPaste, false)
    }

    private func poll() {
        let board = NSPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        store.isAccessDenied = board.accessBehavior == .alwaysDeny
        guard !store.isAccessDenied else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let app = ClipboardSourceApp(bundleID: front?.bundleIdentifier, name: front?.localizedName)
        if let pending = ClipboardReader.captureInBackground(
            from: SystemPasteboard(board: board),
            app: app,
            settings: store.settings,
            at: Date()
        ) {
            let previous = captureTask
            captureTask = Task {
                await previous?.value
                if let capture = await pending.value { store.add(capture) }
            }
        }
    }

    /// Copies an entry, then pastes it into the app in front if the user asked for that.
    /// `plainText` is true when ⌥ was held, which flips the "plain text by default" setting.
    func use(_ entry: ClipboardEntry, plainText: Bool) {
        useTask?.cancel()
        let plain = plainText != store.settings.pastesPlainByDefault
        // Taken now: the main window is in front when the click comes from there.
        let destination = Self.external(NSWorkspace.shared.frontmostApplication) ?? lastExternalApp
        model.closePanels()
        closeQuickPaste()
        useTask = Task {
            let imageData = await store.imageData(for: entry)
            // Long texts are kept as summaries in memory; the whole text comes from the cache or the disk.
            let fullText = await store.fullText(for: entry)
            // An unreadable payload must not paste the cut summary.
            guard !Task.isCancelled, entry.kind != .image || imageData != nil, let text = fullText else { return }
            write(entry, text: text, plainText: plain, imageData: imageData)
            guard store.settings.pasteOnClick, Accessibility.isTrusted else { return }
            // Wait for the panel to close and the destination to take the keyboard back.
            do { try await Task.sleep(for: Self.pasteDelay) } catch { return }
            guard await restoreDestination(destination), !Task.isCancelled else { return }
            Accessibility.pressPaste()
        }
    }

    /// Copies text made inside the app. The next poll treats it like any other copy, so the history keeps
    /// it only if recording is on and the app in front is not excluded.
    func copy(_ text: String) {
        useTask?.cancel()
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    private func write(_ entry: ClipboardEntry, text: String, plainText: Bool, imageData: Data?) {
        let board = NSPasteboard.general
        board.clearContents()
        // Only a link has a richer form to give up. Images and files have no plain text to fall back to,
        // and the history keeps text without its formatting, so text is plain either way.
        switch entry.kind {
        case .image:
            if let imageData {
                board.setData(imageData, forType: .png)
            }
        case .file:
            board.writeObjects(entry.paths.map { URL(filePath: $0) as NSURL })
        case .link where !plainText:
            board.setString(text, forType: .URL)
            board.setString(text, forType: .string)
        default:
            board.setString(text, forType: .string)
        }
        // Without this the next poll would take the app's own write for a new copy.
        lastChange = board.changeCount
    }

    private func toggleQuickPaste() {
        if quickPanel != nil {
            closeQuickPaste()
        } else {
            showQuickPaste()
        }
    }

    func showQuickPaste() {
        guard quickPanel == nil else { return }
        model.closePanels()
        model.closeQuickQuit()
        let view = QuickPasteView(
            store: store,
            onUse: { [weak self] in self?.use($0, plainText: false) },
            onCancel: { [weak self] in self?.closeQuickPaste() }
        )
        let hosting = NSHostingView(rootView: view.modifier(PanelGlass()).appLocale())
        hosting.sizingOptions = [.intrinsicContentSize]
        let window = GlassPanel()
        window.contentView = hosting
        window.setFrame(Self.frame(size: hosting.fittingSize, at: NSEvent.mouseLocation), display: false)
        window.makeKeyAndOrderFront(nil)
        quickPanel = window
        let dismissal = TransientDismissal(panel: window) { [weak self] in self?.closeQuickPaste() }
        dismissal.start()
        self.dismissal = dismissal
    }

    func closeQuickPaste() {
        dismissal?.stop()
        dismissal = nil
        quickPanel?.close()
        quickPanel = nil
    }

    /// Hangs below the cursor and stays on the screen the cursor is on.
    private static func frame(size: CGSize, at cursor: CGPoint) -> CGRect {
        let screen = NSScreen.screens.first { NSMouseInRect(cursor, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(origin: cursor, size: size)
        return ScreenFit.belowPointFrame(size: size, point: cursor, visible: visible)
    }
}
