import AppKit
import SwiftUI

/// Colours and small parts shared by the Menu Bar setup screens. The numbers come from the design.
enum MenuBarSetupStyle {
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
    /// Style previews and the segmented controls behind them.
    static let field = themed(dark: .white.withAlphaComponent(0.08), light: .black.withAlphaComponent(0.06))
    static let selectedSegment = themed(dark: .white.withAlphaComponent(0.2), light: .white)
    static let note = Color.primary.opacity(0.55)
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
    func menuBarCard(radius: CGFloat = 10) -> some View {
        modifier(MenuBarCardBackground(radius: radius))
    }
}

private struct MenuBarCardBackground: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.background(MenuBarSetupStyle.card, in: .rect(cornerRadius: radius))
    }
}

/// The wallpaper colours behind the live menu bar, at a CSS-style angle (0 is up, clockwise).
struct MenuBarWallpaper: View {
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
                stops: MenuBarSetupStyle.wallpaperStops(scheme),
                startPoint: start,
                endPoint: end
            ))
        }
    }
}

/// An icon exported from the design. They are white, so they are drawn as templates in the text colour.
struct MenuBarAsset: View {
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
struct MenuBarChip<Items: View>: View {
    let title: String
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 11.5, weight: .medium))
                MenuBarAsset("MenuBarChevronDown", width: 11)
            }
            .padding(.leading, 9)
            .padding(.trailing, 6)
            .frame(height: 24)
            .background(MenuBarSetupStyle.control, in: .rect(cornerRadius: 6))
            .contentShape(.rect(cornerRadius: 6))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// The 34 × 20 switch of the design.
struct MenuBarSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Image(isOn ? "MenuBarToggleOn" : "MenuBarToggleOff", bundle: .module)
                .resizable()
                .frame(width: 34, height: 21)
                .frame(width: 34, height: 20, alignment: .top)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
    }
}

/// The Items / Options switch in the window's header.
public enum MenuBarTab: String, CaseIterable, Identifiable, Sendable {
    case items, options

    public var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .items: loc("Items")
        case .options: loc("Options")
        }
    }
}

public struct MenuBarTabs: View {
    @Binding private var selection: MenuBarTab

    public init(selection: Binding<MenuBarTab>) {
        _selection = selection
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(MenuBarTab.allCases) { tab in
                let isSelected = tab == selection
                Button {
                    selection = tab
                } label: {
                    Text(tab.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.75))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                        .background(isSelected ? MenuBarSetupStyle.selectedSegment : .clear, in: .rect(cornerRadius: 8))
                        .contentShape(.rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(MenuBarSetupStyle.field, in: .rect(cornerRadius: 10))
    }
}
