import AppKit
import GlassWorkCore
import SwiftUI

/// The frame of the main window: the glass behind it, the sidebar and the header. The numbers come from the design
/// (window 900 × 640, sidebar 212 wide, header 44 high).
enum MainChrome {
    static let sidebarWidth: CGFloat = 212
    static let sidebarInset: CGFloat = 8
    static let headerHeight: CGFloat = 44

    /// The window's fill over the blurred wallpaper.
    static let windowFill = themed(
        dark: NSColor(srgbRed: 0x1C / 255, green: 0x1A / 255, blue: 0x2A / 255, alpha: 0xEB / 255),
        light: NSColor(srgbRed: 0xF7 / 255, green: 0xF6 / 255, blue: 0xFB / 255, alpha: 0xF0 / 255)
    )
    static let sidebarFill = themed(dark: .white.withAlphaComponent(0.05), light: .white.withAlphaComponent(0x99 / 255))
    static let sidebarBorder = themed(
        dark: .white.withAlphaComponent(0.12),
        light: .white.withAlphaComponent(0x99 / 255)
    )
    /// The selected row: darker blue on dark glass, the module blue on light.
    static let selectedRow = themed(
        dark: NSColor(srgbRed: 0x25 / 255, green: 0x63 / 255, blue: 0xEB / 255, alpha: 1),
        light: NSColor(srgbRed: 0x3B / 255, green: 0x82 / 255, blue: 0xF5 / 255, alpha: 1)
    )
    static let rowText = themed(
        dark: .white.withAlphaComponent(0xF2 / 255),
        light: NSColor(srgbRed: 0x1C / 255, green: 0x1C / 255, blue: 0x21 / 255, alpha: 0xF2 / 255)
    )
    static let groupLabel = themed(dark: .white.withAlphaComponent(0x8C / 255), light: .black.withAlphaComponent(0.5))
    static let historyButton = themed(
        dark: .white.withAlphaComponent(0x59 / 255),
        light: .black.withAlphaComponent(0.35)
    )
    static let historyButtonEnabled = themed(
        dark: .white.withAlphaComponent(0.8),
        light: .black.withAlphaComponent(0.7)
    )
    /// The search field: the shared field fill in dark, the design's 6% black in light.
    static let searchField = themed(dark: .white.withAlphaComponent(0.08), light: .black.withAlphaComponent(0x0F / 255))
    static let searchPlaceholder = themed(
        dark: .white.withAlphaComponent(0x8C / 255),
        light: NSColor(srgbRed: 0x1D / 255, green: 0x1D / 255, blue: 0x1F / 255, alpha: 0x73 / 255)
    )

    private static func themed(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

/// What the window's content area puts in the header's right end, such as a page switch.
struct MainHeaderAccessoryKey: PreferenceKey {
    static var defaultValue: AnyView? { nil }

    static func reduce(value: inout AnyView?, nextValue: () -> AnyView?) {
        if let next = nextValue() {
            value = next
        }
    }
}

public extension View {
    /// Puts `accessory` at the right end of the main window's header while this view is on screen.
    func mainHeaderAccessory(@ViewBuilder _ accessory: () -> some View) -> some View {
        preference(key: MainHeaderAccessoryKey.self, value: AnyView(accessory()))
    }
}

/// The sidebar's glass over the window.
struct MainSidebar: View {
    let sections: [MainSection]
    let selection: MainSection
    @Binding var query: String
    let select: (MainSection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MainSearchField(text: $query)
                .padding(.top, 36)
                .padding(.horizontal, 10)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(sections.filter { !$0.isSetUp }) { row($0) }
                let setUp = sections.filter(\.isSetUp)
                if !setUp.isEmpty {
                    Text(loc("Set up"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MainChrome.groupLabel)
                        .padding(.leading, 8)
                        .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24, alignment: .bottomLeading)
                    ForEach(setUp) { row($0) }
                }
            }
            .padding(.top, 10)
            .padding(.leading, 6)
            .frame(width: 206, alignment: .leading)
            Spacer(minLength: 0)
        }
        .frame(width: MainChrome.sidebarWidth, alignment: .topLeading)
        .background(MainChrome.sidebarFill, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(MainChrome.sidebarBorder, lineWidth: 1) }
    }

    private func row(_ section: MainSection) -> some View {
        Button {
            select(section)
        } label: {
            MainSidebarRow(section: section, isSelected: section == selection)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(section == selection ? .isSelected : [])
    }
}

/// The search field of the design: 28 high, radius 10, 192 wide in the sidebar and 280 elsewhere.
public struct MainSearchField: View {
    @Binding private var text: String
    private let width: CGFloat
    private let placeholder: String

    public init(text: Binding<String>, width: CGFloat = 192, placeholder: String = loc("Search")) {
        _text = text
        self.width = width
        self.placeholder = placeholder
    }

    public var body: some View {
        HStack(spacing: 6) {
            Image("MainSearch", bundle: .module)
                .renderingMode(.template)
                .resizable()
                .frame(width: 10.5, height: 10.5)
                .frame(width: 14, height: 14)
                .foregroundStyle(.primary.opacity(0.55))
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 12))
                        .foregroundStyle(MainChrome.searchPlaceholder)
                        .allowsHitTesting(false)
                }
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .accessibilityLabel(placeholder)
            }
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: 28)
        .background(MainChrome.searchField, in: .rect(cornerRadius: 10))
    }
}

struct MainSidebarRow: View {
    let section: MainSection
    var isSelected = false

    var body: some View {
        HStack(spacing: 9) {
            MainNavTile(section: section)
            Text(section.title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isSelected ? Color.white : MainChrome.rowText)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(width: 200, height: 30, alignment: .leading)
        .background(isSelected ? MainChrome.selectedRow : .clear, in: .rect(cornerRadius: 7))
        .contentShape(.rect(cornerRadius: 7))
    }
}

/// The 20 × 20 tile with the section's colour and its glyph.
struct MainNavTile: View {
    let section: MainSection

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            glyph
        }
        .frame(width: 11.429, height: 11.429)
        .frame(width: 20, height: 20)
        .background(section.tint, in: .rect(cornerRadius: 5))
    }

    /// Two of the exports are cropped to their strokes, so they sit at an offset inside the 11.429 square.
    private var glyph: some View {
        let (size, origin): (CGSize, CGPoint) = switch section {
        case .overview: (CGSize(width: 9.619, height: 9.619), CGPoint(x: 0.905, y: 0.905))
        case .clipboard: (CGSize(width: 7.619, height: 9.762), CGPoint(x: 1.905, y: 0.714))
        default: (CGSize(width: 11.429, height: 11.429), .zero)
        }
        return Image(section.glyphAsset, bundle: .module)
            .renderingMode(.template)
            .resizable()
            .frame(width: size.width, height: size.height)
            .foregroundStyle(.white)
            .offset(x: origin.x, y: origin.y)
    }
}

/// The ‹ › buttons and the title above the content.
struct MainHeader: View {
    let title: String
    let canGoBack: Bool
    let canGoForward: Bool
    let back: () -> Void
    let forward: () -> Void

    var body: some View {
        HStack(spacing: 20) {
            HStack(spacing: 0) {
                step("‹", label: loc("Back"), isEnabled: canGoBack, action: back)
                step("›", label: loc("Forward"), isEnabled: canGoForward, action: forward)
            }
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.leading, 16)
        .padding(.top, 17)
        .frame(maxWidth: .infinity, maxHeight: MainChrome.headerHeight, alignment: .topLeading)
    }

    private func step(_ glyph: String, label: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(glyph)
                .font(.system(size: 15))
                .foregroundStyle(isEnabled ? MainChrome.historyButtonEnabled : MainChrome.historyButton)
                .frame(width: 10, alignment: .center)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }
}

/// Blurs what is behind the window, as the glass of the design does. The window itself has to be transparent.
struct MainWindowGlass: NSViewRepresentable {
    func makeNSView(context _: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .underWindowBackground
        view.state = .active
        return view
    }

    func updateNSView(_: NSVisualEffectView, context _: Context) {}
}
