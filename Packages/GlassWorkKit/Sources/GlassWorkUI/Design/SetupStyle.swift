import AppKit
import SwiftUI

/// Colours and small parts shared by the setup screens of the main window (Menu Bar, Widgets). The numbers come from
/// the design.
enum SetupStyle {
    static let selection = Color(red: 0x25 / 255, green: 0x63 / 255, blue: 0xEB / 255)

    /// A colour that is one thing in the dark theme and another in the light one.
    private static func themed(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    /// The card behind a group, an item or a block of rows.
    static let card = themed(dark: .white.withAlphaComponent(0.05), light: .white.withAlphaComponent(0.6))
    /// Menu buttons and value chips.
    static let control = themed(dark: .white.withAlphaComponent(0.1), light: .black.withAlphaComponent(0.07))
    /// A secondary button, such as "Add app".
    static let button = themed(dark: .white.withAlphaComponent(0.12), light: .black.withAlphaComponent(0.08))
    /// Style previews and the segmented controls behind them.
    static let field = themed(dark: .white.withAlphaComponent(0.08), light: .black.withAlphaComponent(0.06))
    static let selectedSegment = themed(dark: .white.withAlphaComponent(0.2), light: .white)
    static let note = Color.primary.opacity(0.55)
    /// The small heading above a group of rows.
    static let dataTitle = Color.primary.opacity(0.6)
    /// A highlighted item of the menu bar strip.
    static let activeItem = themed(dark: .white.withAlphaComponent(0.24), light: .black.withAlphaComponent(0.12))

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
    func setupCard(radius: CGFloat = 10) -> some View {
        modifier(SetupCardBackground(radius: radius))
    }
}

private struct SetupCardBackground: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.background(SetupStyle.card, in: .rect(cornerRadius: radius))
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

/// A button with a value and a chevron that opens a menu.
struct SetupChip<Items: View>: View {
    let title: String
    /// A choice the app has no setting for yet: drawn off and disabled.
    var isUnavailable = false
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 11.5, weight: .medium))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 9)
            .padding(.trailing, 6)
            .frame(height: 24)
            .background(SetupStyle.control, in: .rect(cornerRadius: 6))
            .contentShape(.rect(cornerRadius: 6))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(isUnavailable)
        .opacity(isUnavailable ? 0.5 : 1)
        .help(isUnavailable ? loc("Not available yet") : "")
    }
}

/// The 34 × 20 switch of the design. The design draws it for the dark theme only (the light frames reuse the "on"
/// picture), so the light "off" picture is the dark one with its track in the light text colour at the same 18%.
struct SetupSwitch: View {
    @Binding var isOn: Bool
    @Environment(\.colorScheme) private var scheme

    private var imageName: String {
        if isOn { return "MenuBarToggleOn" }
        return scheme == .dark ? "MenuBarToggleOff" : "MenuBarToggleOffLight"
    }

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Image(imageName, bundle: .module)
                .resizable()
                .frame(width: 34, height: 21)
                .frame(width: 34, height: 20, alignment: .top)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
    }
}
