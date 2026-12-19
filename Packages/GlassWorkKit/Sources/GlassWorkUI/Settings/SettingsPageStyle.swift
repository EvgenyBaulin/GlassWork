import AppKit
import SwiftUI

/// Colours of the Settings pages. The numbers come from the design.
enum PageStyle {
    static let horizontalInset: CGFloat = 24
    static let cardFill = themed(
        dark: .white.withAlphaComponent(0x0A / 255),
        light: .black.withAlphaComponent(0x08 / 255)
    )
    static let cardBorder = themed(
        dark: .white.withAlphaComponent(0x14 / 255),
        light: .black.withAlphaComponent(0x12 / 255)
    )
    static let divider = themed(
        dark: .white.withAlphaComponent(0x14 / 255),
        light: .black.withAlphaComponent(0x0F / 255)
    )
    static let button = themed(
        dark: .white.withAlphaComponent(0x1F / 255),
        light: .black.withAlphaComponent(0x14 / 255)
    )
    static let popUp = themed(dark: .white.withAlphaComponent(0x1A / 255), light: .black.withAlphaComponent(0.07))
    static let field = themed(dark: .white.withAlphaComponent(0x0F / 255), light: .black.withAlphaComponent(0.04))
    static let fieldBorder = themed(dark: .white.withAlphaComponent(0x24 / 255), light: .black.withAlphaComponent(0.12))
    static let caption = Color.primary.opacity(0x8C / 255)
    static let value = Color.primary.opacity(0xB3 / 255)
    static let sectionTitle = Color.primary.opacity(0xE6 / 255)
    static let green = Color(red: 0x5B / 255, green: 0xD4 / 255, blue: 0x5F / 255)
    static let red = Color(red: 0xEF / 255, green: 0x44 / 255, blue: 0x44 / 255)

    private static func themed(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

/// A Settings page: groups of rows in the window's content area, scrolling when they do not fit.
public struct SettingsPageScroll<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                content
            }
            .padding(.horizontal, PageStyle.horizontalInset)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

/// A small heading over a rounded card of rows.
public struct SettingsGroup<Content: View>: View {
    private let title: String
    private let content: Content

    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PageStyle.sectionTitle)
                .frame(height: 18, alignment: .top)
            SettingsCard { content }
        }
    }
}

/// The rounded card: radius 16, a faint fill and border, rows inset by 12 on each side.
public struct SettingsCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PageStyle.cardFill, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(PageStyle.cardBorder, lineWidth: 1) }
    }
}

public struct SettingsDivider: View {
    public init() {}

    public var body: some View {
        PageStyle.divider.frame(height: 1)
    }
}

/// A row of a card: an optional symbol, a title, an optional line under it, and what the row holds on the right.
public struct SettingsRow<Trailing: View>: View {
    private let title: String
    private let caption: String?
    private let height: CGFloat?
    private let systemImage: String?
    private let trailing: Trailing

    /// `height` is the row's own height; the default is 33, or 44 with a caption.
    public init(
        _ title: String,
        caption: String? = nil,
        height: CGFloat? = nil,
        systemImage: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.caption = caption
        self.height = height
        self.systemImage = systemImage
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 20)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let caption {
                    Text(caption)
                        .font(.system(size: 11))
                        .foregroundStyle(PageStyle.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            trailing
        }
        .frame(minHeight: height ?? (caption == nil ? 33 : 44))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public extension SettingsRow where Trailing == EmptyView {
    init(_ title: String, caption: String? = nil, height: CGFloat? = nil, systemImage: String? = nil) {
        self.init(title, caption: caption, height: height, systemImage: systemImage) { EmptyView() }
    }
}

/// A row with a switch.
public struct SettingsToggleRow: View {
    private let title: String
    private let caption: String?
    private let isOn: Binding<Bool>
    private let help: String?
    private let systemImage: String?

    public init(
        _ title: String,
        caption: String? = nil,
        isOn: Binding<Bool>,
        help: String? = nil,
        systemImage: String? = nil
    ) {
        self.title = title
        self.caption = caption
        self.isOn = isOn
        self.help = help
        self.systemImage = systemImage
    }

    public var body: some View {
        SettingsRow(title, caption: caption, systemImage: systemImage) {
            SetupSwitch(isOn: isOn).help(help ?? "")
        }
    }
}

/// The secondary button of the design: 13 semibold, radius 10, 28 high.
public struct SettingsButton: View {
    public enum Kind: Sendable {
        case secondary, primary, destructive
    }

    private let title: String
    private let kind: Kind
    private let action: () -> Void

    public init(_ title: String, kind: Kind = .secondary, action: @escaping () -> Void) {
        self.title = title
        self.kind = kind
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(
                    kind == .destructive ? PageStyle
                        .red : (kind == .primary ? Color.white : Color.primary)
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(kind == .primary ? SetupStyle.selection : PageStyle.button, in: .rect(cornerRadius: 10))
                .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

/// A row of buttons at the bottom of a card, 40 high.
public struct SettingsButtonRow<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: 12) {
            content
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
    }
}

/// The segmented control of the design, for a few exclusive choices.
public struct SettingsSegmented<Value: Hashable>: View {
    private let options: [(value: Value, title: String)]
    @Binding private var selection: Value

    public init(_ options: [(value: Value, title: String)], selection: Binding<Value>) {
        self.options = options
        _selection = selection
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isSelected = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0xBF / 255))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                        .background(isSelected ? SetupStyle.selectedSegment : .clear, in: .rect(cornerRadius: 8))
                        .contentShape(.rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(SetupStyle.field, in: .rect(cornerRadius: 10))
    }
}

/// A pop-up button: the chosen value and an up-down chevron.
public struct SettingsPopUp<Value: Hashable>: View {
    private let options: [(value: Value, title: String)]
    private let title: String
    @Binding private var selection: Value

    public init(_ options: [(value: Value, title: String)], selection: Binding<Value>, title: String? = nil) {
        self.options = options
        _selection = selection
        self.title = title ?? options.first { $0.value == selection.wrappedValue }?.title ?? ""
    }

    public var body: some View {
        Menu {
            ForEach(options.indices, id: \.self) { index in
                Button(options[index].title) { selection = options[index].value }
            }
        } label: {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12))
                Image("SettingsChevronUpDown", bundle: .module)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: 12, height: 12)
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.vertical, 4)
            .background(PageStyle.popUp, in: .rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
