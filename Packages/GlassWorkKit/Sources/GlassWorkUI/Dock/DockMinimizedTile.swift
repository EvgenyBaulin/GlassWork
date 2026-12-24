import GlassWorkCore
import SwiftUI

/// A minimised window in the Dock: its picture where macOS gives one, otherwise the app's icon and the title.
struct MinimizedTile: View {
    let window: DockMinimizedWindow
    var picture: CGImage?
    let size: CGFloat
    var position = DockPosition.bottom
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DockIndicated(position: position, isLit: false) {
                face.frame(width: size, height: size)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(window.name)
        .accessibilityValue(loc("Minimized window of \(window.app.name)"))
    }

    @ViewBuilder
    private var face: some View {
        if let picture {
            Image(decorative: picture, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .clipShape(.rect(cornerRadius: size * 0.08))
                .frame(width: size, height: size)
                .overlay(alignment: .bottomTrailing) {
                    AppIcon(app: window.app, size: size * 0.42)
                }
        } else {
            VStack(spacing: size * 0.04) {
                AppIcon(app: window.app, size: size * 0.56)
                Text(window.name)
                    .font(.system(size: max(size * 0.15, 7), weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(size * 0.08)
            .frame(width: size, height: size)
            .background(.primary.opacity(0.1), in: .rect(cornerRadius: size / 4.5))
            .overlay(RoundedRectangle(cornerRadius: size / 4.5).strokeBorder(.primary.opacity(0.18), lineWidth: 0.5))
        }
    }
}

/// How many windows are minimised into an app's tile.
struct DockMinimizedBadge: View {
    let count: Int
    let size: CGFloat

    var body: some View {
        let height = max(size * 0.32, 13)
        HStack(spacing: height * 0.12) {
            Image(systemName: "macwindow")
                .font(.system(size: height * 0.5, weight: .semibold))
            Text(DockBadges.text(forCount: count) ?? "")
                .font(.system(size: height * 0.62, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .padding(.horizontal, height * 0.24)
        .frame(minWidth: height, minHeight: height)
        .background(.regularMaterial, in: .capsule)
        .overlay(Capsule().strokeBorder(.primary.opacity(0.25), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

extension DockView {
    func minimizedTile(_ window: DockMinimizedWindow, size: CGFloat) -> some View {
        MinimizedTile(
            window: window,
            picture: state.minimizedPictures[window.id],
            size: size,
            position: position
        ) { actions.restoreWindow(window) }
            .contextMenu {
                Button(loc("Restore Window")) { actions.restoreWindow(window) }
                Button(loc("Close Window")) { actions.closeWindow(window) }
            }
    }

    /// An app tile's badge, attention and dimming, with the windows counted into it.
    func tileState(for app: DockApp) -> DockTileState {
        var tile = DockTileStates.state(
            for: app,
            badges: state.badges,
            attention: state.attention,
            hidden: state.hidden
        )
        tile.minimizedCount = state.minimizedSection.counts[app.path] ?? 0
        return tile
    }

    /// The windows listed in an app tile's menu: only those counted into it.
    func minimizedWindows(of app: DockApp) -> [DockMinimizedWindow] {
        guard state.minimizesIntoApp else { return [] }
        let key = DockApp.normalizedPath(app.path)
        return state.minimized.filter { DockApp.normalizedPath($0.app.path) == key }
    }
}
