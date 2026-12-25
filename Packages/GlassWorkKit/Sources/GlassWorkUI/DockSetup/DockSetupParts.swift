import SwiftUI

/// The Appearance / Items / Behaviour switch in the window's header.
enum DockTab: String, CaseIterable, Identifiable, Sendable {
    case appearance, items, behaviour

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .appearance: loc("Appearance")
        case .items: loc("Items")
        case .behaviour: loc("Behaviour")
        }
    }
}

/// The small heading above a block of the Dock screens.
struct DockHeading: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.primary.opacity(0.7))
            // Lines the title up with the rows of the card under it.
            .padding(.leading, 14)
    }
}

/// A 38 high row of a settings card: the name (and a note under it) on the left, the control on the right.
struct DockSettingRow<Control: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let control: Control

    var body: some View {
        LabeledContent {
            control
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .medium))
                if let note {
                    Text(note).font(.system(size: 11)).foregroundStyle(SetupStyle.note)
                }
            }
            .fixedSize()
        }
        .labeledContentStyle(SetupLabeledContentStyle())
        .frame(height: 38)
    }
}

extension View {
    /// The card that holds rows of settings.
    func dockSettingsCard() -> some View {
        padding(.horizontal, 14)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .setupCard()
    }
}
