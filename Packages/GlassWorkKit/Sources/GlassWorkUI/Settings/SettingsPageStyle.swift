import AppKit
import SwiftUI

/// Metrics and colours of the Settings pages: the grouped form of System Settings, in system colours.
enum PageStyle {
    static let horizontalInset: CGFloat = 20
    static let cornerRadius: CGFloat = 10
    /// The grouped card: a shade off the window in both themes. White on the white light window could not be seen.
    static let cardFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.07)
            : NSColor.black.withAlphaComponent(0.035)
    })
    static let cardBorder = Color(nsColor: .separatorColor)
    static let caption = Color.secondary
    static let value = Color.secondary
    static let sectionTitle = Color.secondary
    static let button = Color(nsColor: .quaternarySystemFill)
    static let field = Color(nsColor: .quaternarySystemFill)
    static let fieldBorder = Color(nsColor: .separatorColor)
    static let green = Color.green
    static let red = Color.red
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
        .keyboardListNavigation(capturesWindowKeys: false)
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
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PageStyle.sectionTitle)
                .padding(.leading, 10)
                .padding(.bottom, 6)
            SettingsCard { content }
        }
    }
}

/// The rounded card of a grouped form: rows inset by 10 on each side, hairline separators between them.
public struct SettingsCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PageStyle.cardFill, in: .rect(cornerRadius: PageStyle.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: PageStyle.cornerRadius)
                .strokeBorder(PageStyle.cardBorder, lineWidth: 0.5)
        }
    }
}

/// An explanatory sentence inside a card: a caption, not a row title.
public struct SettingsNote: View {
    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(PageStyle.caption)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }
}

public struct SettingsDivider: View {
    public init() {}

    public var body: some View {
        Divider()
    }
}

/// A row of a card: an optional symbol, a title, an optional line under it, and what the row holds on the right.
public struct SettingsRow<Trailing: View>: View {
    private let title: String
    private let caption: String?
    private let height: CGFloat?
    private let systemImage: String?
    private let imageTint: Color
    private let trailing: Trailing
    private let activate: (() -> Void)?
    private let navigationID: String

    /// `height` is the row's minimum height; the default is 30, or 40 with a caption.
    public init(
        _ title: String,
        caption: String? = nil,
        height: CGFloat? = nil,
        systemImage: String? = nil,
        imageTint: Color = .accentColor,
        activate: (() -> Void)? = nil,
        file: String = #fileID, line: Int = #line,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.caption = caption
        self.height = height
        self.systemImage = systemImage
        self.imageTint = imageTint
        self.trailing = trailing()
        self.activate = activate
        navigationID = "\(file):\(line):\(title)"
    }

    public var body: some View {
        LabeledContent {
            trailing
        } label: {
            HStack(spacing: 12) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .symbolRenderingMode(.hierarchical)
                        .font(.body)
                        .foregroundStyle(imageTint)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let caption {
                        Text(caption)
                            .font(.subheadline)
                            .foregroundStyle(PageStyle.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .labeledContentStyle(SetupLabeledContentStyle())
        .padding(.vertical, 6)
        .frame(minHeight: height ?? (caption == nil ? 30 : 40))
        .frame(maxWidth: .infinity, alignment: .leading)
        .keyboardNavigationItem(navigationID, activate: activate)
    }
}

public extension SettingsRow where Trailing == EmptyView {
    init(
        _ title: String, caption: String? = nil, height: CGFloat? = nil, systemImage: String? = nil,
        imageTint: Color = .accentColor, file: String = #fileID, line: Int = #line
    ) {
        self.init(
            title, caption: caption, height: height, systemImage: systemImage, imageTint: imageTint,
            file: file, line: line
        ) {
            EmptyView()
        }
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
        SettingsRow(title, caption: caption, systemImage: systemImage, activate: { isOn.wrappedValue.toggle() }) {
            SetupSwitch(isOn: isOn).help(help ?? "")
        }
    }
}

/// A push button in the system style: bordered, prominent for the main action, red for a destructive one.
public struct SettingsButton: View {
    public enum Kind: Sendable {
        case secondary, primary, destructive
    }

    private let title: String
    private let kind: Kind
    private let action: () -> Void
    private let navigationID: String

    public init(
        _ title: String, kind: Kind = .secondary,
        file: String = #fileID, line: Int = #line, action: @escaping () -> Void
    ) {
        self.title = title
        self.kind = kind
        self.action = action
        navigationID = "\(file):\(line):\(title)"
    }

    public var body: some View {
        Group {
            if kind == .primary {
                Button(title, action: action).buttonStyle(.borderedProminent)
            } else {
                Button(title, role: kind == .destructive ? .destructive : nil, action: action)
                    .buttonStyle(.bordered)
            }
        }
        .keyboardNavigationItem(navigationID, activate: action)
    }
}

/// A row of buttons at the bottom of a card.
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
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }
}

/// The system segmented control, for a few exclusive choices.
public struct SettingsSegmented<Value: Hashable>: View {
    private let options: [(value: Value, title: String)]
    @Binding private var selection: Value

    public init(_ options: [(value: Value, title: String)], selection: Binding<Value>) {
        self.options = options
        _selection = selection
    }

    public var body: some View {
        Picker("", selection: $selection) {
            ForEach(options.indices, id: \.self) { index in
                Text(options[index].title).tag(options[index].value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

/// The system pop-up button: the chosen value and the up-down arrows.
public struct SettingsPopUp<Value: Hashable>: View {
    private let title: String
    private let options: [(value: Value, title: String)]
    @Binding private var selection: Value

    public init(_ options: [(value: Value, title: String)], selection: Binding<Value>, title: String? = nil) {
        self.title = title ?? ""
        self.options = options
        _selection = selection
    }

    public var body: some View {
        Picker(title, selection: $selection) {
            ForEach(options.indices, id: \.self) { index in
                Text(options[index].title).tag(options[index].value)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }
}
