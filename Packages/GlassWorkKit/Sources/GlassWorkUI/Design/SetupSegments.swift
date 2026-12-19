import SwiftUI

/// The segmented control of the setup screens: the tabs above a page and the choices inside a row.
struct SetupSegments<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    var label = ""
    let title: (Value) -> String

    var body: some View {
        Picker(label, selection: $selection) {
            ForEach(options, id: \.self) { option in
                Text(title(option)).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}
