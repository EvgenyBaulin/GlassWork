import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// Borderless glass window that can take keyboard focus without activating the app.
final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool {
        true
    }

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        canHide = false
        becomesKeyOnlyIfNeeded = false
    }

    override func close() {
        super.close()
        // AppKit may keep the closed window; its charts and layer tree are no longer needed.
        // Wait until the hosted view's own callback returns before releasing it. Closed panels are never reused.
        DispatchQueue.main.async { [self] in contentView = nil }
    }

    /// Panels grow once data arrives; without this they would grow upwards, under the menu bar.
    func keepTopEdge() -> NSObjectProtocol {
        let top = frame.maxY
        return NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: self,
            queue: .main
        ) { [weak window = self] _ in
            MainActor.assumeIsolated {
                guard let window, window.frame.maxY != top else { return }
                window.setFrameTopLeftPoint(CGPoint(x: window.frame.minX, y: top))
            }
        }
    }
}

/// Shows module panels and the Hub under the menu bar.
@MainActor
final class PanelController {
    private enum Content: Equatable {
        case module(ModuleID)
        case hub
    }

    private unowned let model: AppModel
    private var panel: GlassPanel?
    let clipboardPreview = ClipboardPreviewController()
    private var content: Content?
    private var dismissal: TransientDismissal?
    private lazy var floating = DetachedPanels(model: model)
    private var keyMonitor: Any?
    private var resize: NSObjectProtocol?
    /// The window a card opened from. Clicks on it are left to the card's tile, which toggles the card itself.
    private var anchor: NSWindow?

    init(model: AppModel) {
        self.model = model
        floating.didClose = { [weak self] in
            guard let self else { return }
            self.model.panelsChanged(openDemand)
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags == .command, event.charactersIgnoringModifiers == "d" else { return event }
            let window = event.window
            let isHandled = MainActor.assumeIsolated { self?.toggleDetached(in: window) ?? false }
            return isHandled ? nil : event
        }
    }

    /// True while a card opened from this window is showing.
    func hasCard(from window: NSWindow) -> Bool {
        anchor === window
    }

    /// Opens a module's panel as a card of the Dock, or closes it if it is already open.
    ///
    /// - Parameter place: Where the card goes, given its size.
    func toggleCard(_ module: ModuleID, from window: NSWindow, room: CGSize, place: (CGSize) -> CGRect) {
        let wasOpen = content == .module(module) && anchor === window
        closeTransient()
        guard !wasOpen else { return }
        anchor = window
        show(
            .module(module), from: nil, view: AnyView(DockWidgetCard(
                module: module,
                monitor: model.monitor,
                customize: { [weak self] in self?.model.dock.customizeCard(module) }
            )),
            screen: NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) },
            maxHeight: room.height
        )
        guard let panel else { return }
        panel.setFrame(place(panel.frame.size), display: false)
        // The edge to keep has just moved.
        if let resize {
            NotificationCenter.default.removeObserver(resize)
        }
        resize = panel.keepTopEdge()
    }

    func toggle(_ module: ModuleID, from button: NSStatusBarButton) {
        // Show, never toggle: the panel of this module may already be open under its item.
        closeTransient()
        show(.module(module), from: button, view: AnyView(ModulePanel(module: module, monitor: model.monitor)))
    }

    /// Writes any floating window position that is still waiting to be saved.
    func flushDetached() {
        floating.flush()
    }

    /// The floating windows' titles in the new language.
    func relocalize() {
        floating.relocalize()
    }

    func toggleHub(from button: NSStatusBarButton?) {
        toggle(.hub, from: button) {
            AnyView(HubView(monitor: self.model.monitor, store: self.model.store))
        } size: { limit in
            HubView.size(maxHeight: limit)
        }
    }

    /// Opens a panel next to a desktop widget, on whichever side has room.
    func show(_ module: ModuleID, beside frame: CGRect) {
        closeTransient()
        let screen = NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main
        let view = AnyView(ModulePanel(module: module, monitor: model.monitor))
        show(.module(module), from: nil, view: view, screen: screen)
        guard let panel, let visible = screen?.visibleFrame else { return }
        panel.setFrame(ScreenFit.besideFrame(size: panel.frame.size, anchor: frame, visible: visible), display: false)
    }

    /// What panels can ask for, with the picture preview placed beside the panel that asks.
    var panelActions: PanelActions {
        var actions = model.actions
        actions.previewClipboardImage = { [weak self] target in
            guard let self else { return }
            clipboardPreview.show(target, beside: panel ?? NSApp.keyWindow)
        }
        return actions
    }

    func closeTransient() {
        clipboardPreview.hide()
        dismissal?.stop()
        dismissal = nil
        if let resize {
            NotificationCenter.default.removeObserver(resize)
        }
        resize = nil
        panel?.close()
        panel = nil
        content = nil
        anchor = nil
        model.panelsChanged(openDemand)
    }

    /// What the open panels need from the monitor: the shown one and the floating windows together.
    private var openDemand: PanelDemand {
        var demand = floating.modules.reduce(PanelDemand.none) { $0.union(.module($1)) }
        switch content {
        case let .module(module):
            demand = demand.union(.module(module))
        case .hub:
            let shown = model.store.settings.modules.filter { $0.mode != .off }.map(\.id)
            demand = demand.union(.hub(modules: shown))
        case nil:
            break
        }
        return demand
    }

    /// Moves a panel into a floating window that stays until closed.
    func detach(_ module: ModuleID) {
        closeTransient()
        floating.open(module)
        model.panelsChanged(openDemand)
    }

    /// Puts a floating window back as the panel under its menu bar item (or the Hub icon, for a module that has none).
    func attach(_ module: ModuleID) {
        floating.close(module)
        let button = model.statusBar.button(for: module) ?? model.statusBar.hubButton
        toggle(.module(module), from: button) {
            AnyView(ModulePanel(module: module, monitor: self.model.monitor))
        }
    }

    /// ⌘D: a floating window goes back under the menu bar, and the open panel becomes a floating window.
    /// Returns whether the key was used.
    private func toggleDetached(in window: NSWindow?) -> Bool {
        if let module = floating.module(of: window) {
            attach(module)
            return true
        }
        if case let .module(module) = content, window === panel {
            detach(module)
            return true
        }
        return false
    }

    private func toggle(
        _ new: Content,
        from button: NSStatusBarButton?,
        view: () -> AnyView,
        size: ((Double?) -> CGSize)? = nil
    ) {
        let wasOpen = content == new
        closeTransient()
        guard !wasOpen else { return }
        show(new, from: button, view: view(), knownSize: size)
    }

    private func show(
        _ new: Content,
        from button: NSStatusBarButton?,
        view: AnyView,
        screen: NSScreen? = nil,
        maxHeight: Double? = nil,
        knownSize: ((Double?) -> CGSize)? = nil
    ) {
        model.closeQuickPaste()
        model.closeQuickQuit()
        let screen = screen ?? button?.window?.screen ?? NSScreen.main
        let limit = maxHeight ?? screen.map { ScreenFit.maxPanelHeight(visible: $0.visibleFrame) }
        let root = view
            .modifier(PanelFit(limit: limit))
            .modifier(PanelGlass())
            .environment(\.panelActions, panelActions)
            .environment(\.fanControl, model.fans)
            .environment(\.chargeControl, model.charging)
            .appLocale()
            .tracksWindowVisibility()
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = [.intrinsicContentSize]
        let window = GlassPanel()
        window.contentView = hosting
        // A panel of fixed size skips the measuring pass.
        let size = knownSize?(limit) ?? hosting.fittingSize
        window.setFrame(frame(size: size, under: button, on: screen), display: false)
        window.makeKeyAndOrderFront(nil)
        resize = window.keepTopEdge()
        panel = window
        content = new
        model.panelsChanged(openDemand)
        let dismissal = TransientDismissal(
            panel: window,
            isStatusItem: { [weak self] in
                guard let self else { return false }
                return model.isStatusItem($0) || $0 === anchor
            },
            dismiss: { [weak self] in self?.closeTransient() }
        )
        dismissal.start()
        self.dismissal = dismissal
    }

    /// Centers the panel under its item and keeps it on screen, whatever the screen's size.
    private func frame(size: CGSize, under button: NSStatusBarButton?, on screen: NSScreen?) -> CGRect {
        let visible = screen?.visibleFrame ?? .zero
        let midX = button?.window?.frame.midX ?? visible.maxX - size.width / 2
        return ScreenFit.panelFrame(size: size, anchorMidX: midX, visible: visible)
    }
}
