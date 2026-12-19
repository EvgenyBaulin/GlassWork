import SwiftUI

/// A system slider with a localized name and whole-number steps.
struct SetupSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String

    var body: some View {
        Slider(value: $value, in: range, step: 1) {
            Text(label)
        }
        .labelsHidden()
        .frame(width: 190)
    }
}
