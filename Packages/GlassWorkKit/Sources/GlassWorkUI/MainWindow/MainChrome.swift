import AppKit
import GlassWorkCore
import SwiftUI

/// The frame of the main window. The window itself, its toolbar and the sidebar are the system's; this holds the few
/// numbers and parts that are ours.
enum MainChrome {
    static let sidebarMinWidth: CGFloat = 190
    static let sidebarIdealWidth: CGFloat = 212
    static let sidebarMaxWidth: CGFloat = 280

    /// The window's content background.
    static let windowFill = Color(nsColor: .windowBackgroundColor)
}

public extension View {
    /// Puts `accessory` at the trailing end of the main window's toolbar while this view is on screen.
    func mainHeaderAccessory(@ViewBuilder _ accessory: () -> some View) -> some View {
        toolbar {
            ToolbarItem(placement: .primaryAction) { accessory() }
        }
    }
}

/// The sidebar: the sections as a system source list, "Set up" under the others.
struct MainSidebar: View {
    let sections: [MainSection]
    @Binding var selection: MainSection
    @FocusState private var focused: Bool

    var body: some View {
        List(selection: Binding<MainSection?>(get: { selection }, set: { new in if let new { selection = new } })) {
            ForEach(sections.filter { !$0.isSetUp }) { row($0) }
            let setUp = sections.filter(\.isSetUp)
            if !setUp.isEmpty {
                Section(loc("Set up")) {
                    ForEach(setUp) { row($0) }
                }
            }
        }
        .listStyle(.sidebar)
        .focused($focused)
        .task { focused = true }
    }

    private func row(_ section: MainSection) -> some View {
        Label {
            Text(section.title)
        } icon: {
            MainNavTile(section: section)
        }
        .tag(section)
    }
}

/// The sidebar icon: a white symbol on a rounded square in the section's colour, as in System Settings.
struct MainNavTile: View {
    let section: MainSection

    var body: some View {
        Image(systemName: section.symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(section.tint.gradient, in: .rect(cornerRadius: 5.5))
            .accessibilityHidden(true)
    }
}

/// A search field in the system's look, for the pages that filter their own content.
public struct MainSearchField: View {
    @Binding private var text: String
    private let width: CGFloat
    private let placeholder: String
    private let focus: FocusState<Bool>.Binding?
    @FocusState private var localFocus: Bool

    public init(
        text: Binding<String>, width: CGFloat = 192, placeholder: String = loc("Search"),
        focus: FocusState<Bool>.Binding? = nil
    ) {
        _text = text
        self.width = width
        self.placeholder = placeholder
        self.focus = focus
    }

    public var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .focused(focus ?? $localFocus)
                .accessibilityLabel(placeholder)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loc("Clear search"))
            }
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: 28)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary, lineWidth: 0.5) }
    }
}
