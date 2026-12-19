import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// A non-activating panel with one explicit measurement, independent of subsequent countdown layouts.
@MainActor
final class SessionUndoController {
    private var panel: GlassPanel?
    private var dismissal: Task<Void, Never>?

    func show(state: SessionState, newlyFinished: Set<UUID> = [], cancel: @escaping () -> Void) {
        close()
        let now = Date()
        let deadline = now.addingTimeInterval(10)
        let items = SessionRestoreSummary.items(state, now: now, newlyFinished: newlyFinished)
        guard !items.isEmpty else { return }
        let content = TimelineView(.periodic(from: now, by: 1)) { [weak self] context in
            SessionUndoView(
                items: items,
                seconds: max(0, min(10, Int(ceil(deadline.timeIntervalSince(context.date))))),
                cancel: { self?.close(); cancel() },
                keep: { self?.close() }
            )
        }
        .fixedSize()
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .appLocale()
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        let window = GlassPanel()
        window.level = .floating
        window.title = loc("Restored after restart")
        window.contentView = hosting
        let size = hosting.fittingSize
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        window.setFrame(CGRect(
            x: screen.midX - size.width / 2,
            y: screen.midY - size.height / 2,
            width: size.width,
            height: size.height
        ), display: false)
        panel = window
        window.makeKeyAndOrderFront(nil)
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    func close() {
        dismissal?.cancel()
        dismissal = nil
        panel?.close()
        panel = nil
    }
}
