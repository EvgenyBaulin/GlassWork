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
