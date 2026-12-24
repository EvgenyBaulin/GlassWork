import GlassWorkCore
import SwiftUI

@MainActor
public extension DockClickModifiers {
    /// The keys held right now, for a click that has just happened.
    static var current: DockClickModifiers {
        let flags = NSEvent.modifierFlags
        var result: DockClickModifiers = []
        if flags.contains(.option) {
            result.insert(.option)
        }
        if flags.contains(.command) {
            result.insert(.command)
        }
        return result
    }
}

/// The small glass circle on a running app's tile that quits it.
struct DockCloseButton: View {
    let name: String
    let size: CGFloat
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme

    /// How big the circle is for an icon of this size.
    static func diameter(for size: CGFloat) -> CGFloat {
        max(size * 0.34, 16)
    }

    var body: some View {
        let diameter = Self.diameter(for: size)
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: diameter * 0.46, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: diameter, height: diameter)
                // An opaque base and an outer border keep the circle visible over pale icons.
                .background(scheme == .dark ? Color(white: 0.18) : .white, in: .circle)
                .glassEffect(.regular.interactive(), in: .circle)
                .overlay(Circle().strokeBorder(.primary.opacity(0.35), lineWidth: 1))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("Quit \(name)"))
    }
}

/// An app that is running and not pinned. A close button comes up over its corner while the pointer is on it.
struct RunningTile: View {
    let app: DockApp
    let size: CGFloat
    var isLaunching = false
    var showsIndicator = true
    var showsClose = true
    var position = DockPosition.bottom
    var tile = DockTileState()
    /// Fixes the hover state in place of the pointer, for snapshots.
    var forcedHover: Bool?
    let action: () -> Void
    let quit: () -> Void
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        AppTile(
            app: app,
            size: size,
            isRunning: true,
            isLaunching: isLaunching,
            showsIndicator: showsIndicator,
            position: position,
            tile: tile,
            action: action
        )
        .overlay(alignment: .topLeading) {
            if showsClose, forcedHover ?? isHovering {
                let overhang = min(DockCloseButton.diameter(for: size) * 0.3, 6)
                DockCloseButton(name: app.name, size: size, action: quit)
                    // A tile with its dot on the left starts that far in.
                    .padding(.leading, position == .left ? 7 : 0)
                    .offset(x: -overhang, y: -overhang)
                    .transition(reducesMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .onHover { hovering in
            withAnimation(reducesMotion ? nil : .easeOut(duration: 0.12)) { isHovering = hovering }
        }
        .accessibilityAction(named: loc("Quit")) { quit() }
    }
}
