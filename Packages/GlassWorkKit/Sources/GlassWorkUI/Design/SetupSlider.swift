import SwiftUI

/// A system slider with a localized name and whole-number steps.
struct SetupSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String
    @State private var isEditing = false
    @Environment(\.settingsEditing) private var editing

    var body: some View {
        Slider(value: $value, in: range, step: 1, onEditingChanged: { began in
            isEditing = began
            editing(began)
        }) {
            Text(label)
        }
        .labelsHidden()
        .frame(width: 190)
        .onDisappear {
            if isEditing { editing(false) }
        }
    }
}

public extension EnvironmentValues {
    @Entry var settingsEditing: (Bool) -> Void = { _ in }
}
