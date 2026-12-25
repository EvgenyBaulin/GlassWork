import GlassWorkCore
import SwiftUI

/// The strip at the top of the Dock screens: the real Dock, drawn from the current settings at half size.
struct DockLivePreview: View {
    let settings: DockSettings
    let monitor: SystemMonitor
    private static let scale = 0.5
    /// What the design leaves of the card's width on both sides of the Dock.
    private static let width = 596.0

    /// The Dock as it would stand at the bottom of the screen, sized so it grows and shrinks with the icon size.
    private var state: DockLiveState {
        var shown = settings
        shown.position = .bottom
        shown.magnifies = false
        shown.iconSize = settings.iconSize * 7 / 6
        let state = DockLiveState(settings: shown)
        state.available = Self.width / Self.scale
        return state
    }

    var body: some View {
        let state = state
        let fitted = state.fittedSettings
        let size = DockBarLayout.windowSize(for: .rest, count: state.arrangement.slots.count, settings: fitted)
        ZStack(alignment: .topLeading) {
            SetupWallpaper(angle: 169.01587293733243)
            Text(
                settings.isEnabled
                    ? loc("Your Dock, live. Every change shows here at once.")
                    : loc("Preview only. You are using the macOS Dock now.")
            )
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.primary.opacity(0.85))
            .padding(.leading, 14)
            .padding(.top, 12)
            DockView(
                state: state,
                monitor: monitor,
                actions: DockActions(
                    open: { _ in },
                    clickWidget: { _ in },
                    holdWidget: { _ in },
                    update: { _ in },
                    needsSpace: { _ in }
                )
            )
            // While the Dock is off this is only a preview; the live one says honestly what it has not read.
            .environment(\.showsSampleValues, !settings.isEnabled)
            .frame(width: size.width, height: size.height)
            .scaleEffect(Self.scale)
            .frame(width: size.width * Self.scale, height: size.height * Self.scale)
            .allowsHitTesting(false)
            .opacity(settings.isEnabled ? 1 : 0.45)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 8)
        }
        .frame(height: 92)
        .frame(maxWidth: .infinity)
        .clipShape(.rect(cornerRadius: 10))
    }
}
