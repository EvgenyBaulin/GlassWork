import AppKit
import SwiftUI

/// A small label at the top of the screen that goes by itself. A newer one takes its place.
@MainActor
enum AppToast {
    private static var panel: NSPanel?

    static func show(_ text: String) {
        let controller = NSHostingController(
            rootView: Text(text)
                .font(.system(size: 13, weight: .medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .rect(cornerRadius: 16))
        )
        let size = controller.sizeThatFits(in: CGSize(width: 480, height: 400))
        let toast = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        toast.isOpaque = false
        toast.backgroundColor = .clear
        toast.level = .statusBar
        toast.ignoresMouseEvents = true
        toast.isReleasedWhenClosed = false
        toast.contentViewController = controller
        if let screen = NSScreen.screens.first {
            let origin = CGPoint(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.maxY - size.height - 16)
            toast.setFrame(CGRect(origin: origin, size: size), display: true)
        }
        panel?.orderOut(nil)
        toast.orderFrontRegardless()
        panel = toast
        Task {
            try? await Task.sleep(for: .seconds(6))
            toast.orderOut(nil)
            if panel === toast {
                panel = nil
            }
        }
    }
}
