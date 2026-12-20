import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// A window that never takes focus or clicks: a picture to look at.
private final class PeekPanel: NSPanel {
    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false
        canHide = false
        ignoresMouseEvents = true
    }
}

/// The larger picture of the chosen clipboard image, beside the panel like a Quick Look peek.
@MainActor
final class ClipboardPreviewController {
    private var window: PeekPanel?
    private var hosting: NSHostingView<AnyView>?
    private var shown: (id: UUID, size: CGSize)?

    /// Shows the picture beside `host`, level with the row, or hides it when there is no target.
    func show(_ target: ClipboardImagePreviewTarget?, beside host: NSWindow?) {
        guard let target, let host, host.isVisible else {
            hide()
            return
        }
        let size = ClipboardImagePeek.size(pixels: target.pixelSize)
        let screen = host.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        // The row may be partly scrolled out of the panel; the picture stays level with what is still visible.
        let top = min(max(target.rowFrame.midY, 0), host.frame.height)
        let frame = ScreenFit.peekFrame(
            size: size, panel: host.frame, rowMidY: host.frame.maxY - top, visible: visible
        )
        let panel = window ?? makeWindow()
        // The window's size is set here and the hosting view never sizes it, or the two would chase each other.
        if shown?.id != target.id || shown?.size != size {
            hosting?.rootView = AnyView(ClipboardImagePeek(url: target.url, size: size).id(target.id))
            shown = (target.id, size)
        }
        panel.setFrame(frame, display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        guard let window else { return }
        window.orderOut(nil)
        window.contentView = nil
        self.window = nil
        hosting = nil
        shown = nil
    }

    private func makeWindow() -> PeekPanel {
        let panel = PeekPanel()
        let view = NSHostingView(rootView: AnyView(EmptyView()))
        view.sizingOptions = []
        view.safeAreaRegions = []
        panel.contentView = view
        window = panel
        hosting = view
        return panel
    }
}
