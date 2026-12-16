import SwiftUI

/// The segmented control of the setup screens: the tabs in the window's header and the choices inside a row.
struct SetupSegments<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    selection = option
                } label: {
                    Text(title(option))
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
