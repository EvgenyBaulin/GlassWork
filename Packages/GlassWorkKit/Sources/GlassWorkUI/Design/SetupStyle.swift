import AppKit
import SwiftUI

/// Colours and small parts shared by the setup screens of the main window (Menu Bar, Widgets). The numbers come from
/// the design.
enum SetupStyle {
    static let selection = Color.accentColor

    /// The card behind a group, an item or a block of rows: the grouped-form fill of System Settings.
    static let card = PageStyle.cardFill
    /// Value chips and other quiet controls.
    static let control = Color(nsColor: .quaternarySystemFill)
    /// A secondary button, such as "Add app".
    static let button = Color(nsColor: .quaternarySystemFill)
    /// Style previews and the wells behind them.
    static let field = Color(nsColor: .quaternarySystemFill)
    static let selectedSegment = Color(nsColor: .controlColor)
    static let note = Color.secondary
    /// The small heading above a group of rows.
    static let dataTitle = Color.secondary
    /// A highlighted item of the menu bar strip.
    static let activeItem = Color.primary.opacity(0.14)

    static func wallpaperStops(_ scheme: ColorScheme) -> [Gradient.Stop] {
        if scheme == .dark {
            [
                .init(color: Color(red: 46 / 255, green: 58 / 255, blue: 140 / 255), location: 0),
                .init(color: Color(red: 107 / 255, green: 91 / 255, blue: 181 / 255), location: 0.35714),
                .init(color: Color(red: 201 / 255, green: 162 / 255, blue: 212 / 255), location: 0.71429),
            ]
        } else {
            [
                .init(color: Color(red: 185 / 255, green: 192 / 255, blue: 240 / 255), location: 0),
                .init(color: Color(red: 214 / 255, green: 204 / 255, blue: 242 / 255), location: 0.35714),
                .init(color: Color(red: 243 / 255, green: 226 / 255, blue: 242 / 255), location: 0.71429),
            ]
        }
    }
}

extension View {
    /// The rounded card behind a group of rows.
    func setupCard(radius: CGFloat = PageStyle.cornerRadius) -> some View {
        modifier(SetupCardBackground(radius: radius))
    }
}

private struct SetupCardBackground: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(SetupStyle.card, in: .rect(cornerRadius: radius))
            // The same edge as the settings cards, so a card is visible on a white window too.
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(PageStyle.cardBorder, lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
    }
}

/// The wallpaper colours behind the live menu bar, at a CSS-style angle (0 is up, clockwise).
struct SetupWallpaper: View {
    let angle: Double
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let radians = angle * .pi / 180
            let stepX = sin(radians)
            let stepY = -cos(radians)
            let length = abs(width * stepX) + abs(height * stepY)
            let start = UnitPoint(
                x: (width / 2 - stepX * length / 2) / width,
                y: (height / 2 - stepY * length / 2) / height
            )
            let end = UnitPoint(
                x: (width / 2 + stepX * length / 2) / width,
                y: (height / 2 + stepY * length / 2) / height
            )
            Rectangle().fill(LinearGradient(
                stops: SetupStyle.wallpaperStops(scheme),
                startPoint: start,
                endPoint: end
            ))
        }
    }
}

/// An icon exported from the design. They are white, so they are drawn as templates in the text colour.
struct SetupAsset: View {
    let name: String
    let width: CGFloat
    let height: CGFloat

    init(_ name: String, width: CGFloat, height: CGFloat? = nil) {
        self.name = name
        self.width = width
        self.height = height ?? width
    }

    var body: some View {
        Image(name, bundle: .module)
            .renderingMode(.template)
            .resizable()
            .frame(width: width, height: height)
            .foregroundStyle(.primary)
    }
}

/// A pop-up button with a value that opens a menu, drawn by the system.
struct SetupChip<Items: View>: View {
    let title: String
    /// A choice the app has no setting for yet: drawn off and disabled.
    var isUnavailable = false
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            items
        } label: {
            Text(title)
        }
        .menuStyle(.button)
        .controlSize(.small)
        .fixedSize()
        .disabled(isUnavailable)
        .help(isUnavailable ? loc("Not available yet") : "")
    }
}

/// The system switch. Callers label it for VoiceOver with `accessibilityLabel`.
struct SetupSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle("", isOn: $isOn)
            .labelsHidden()
            .toggleStyle(.switch)
    }
}
