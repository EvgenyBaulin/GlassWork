import SwiftUI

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
        SetupSegments(options: MenuBarTab.allCases, selection: $selection, title: \.title)
    }
}
