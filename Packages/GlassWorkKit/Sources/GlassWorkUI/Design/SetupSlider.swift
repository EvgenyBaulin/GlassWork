import AppKit
import SwiftUI

/// The slider of the setup rows: a 190 × 4 rail, the filled part and a 16 pt knob, then the value.
struct SetupSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String
    @State private var isEditing = false
    @Environment(\.settingsEditing) private var editing
    @Environment(\.isEnabled) private var isEnabled
    private static let length = 190.0
    private static let knob = 16.0

    private static let rail = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? .white.withAlphaComponent(0.18)
            : .black.withAlphaComponent(0.12)
    })

    private var fraction: Double {
        min(max((value - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    }

    var body: some View {
        // The knob's middle is where the fill ends, so the ends of the rail keep half a knob.
        let middle = min(max(fraction * Self.length, Self.knob / 2), Self.length - Self.knob / 2)
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(Self.rail).frame(width: Self.length, height: 4)
            RoundedRectangle(cornerRadius: 2).fill(Palette.blue).frame(width: middle, height: 4)
            Circle()
                .fill(.white)
                .frame(width: Self.knob, height: Self.knob)
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                .offset(x: middle - Self.knob / 2)
        }
        .frame(width: Self.length, height: Self.knob, alignment: .leading)
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            guard isEnabled else { return }
            if !isEditing {
                isEditing = true
                editing(true)
            }
            let share = min(max(drag.location.x / Self.length, 0), 1)
            value = (range.lowerBound + share * (range.upperBound - range.lowerBound)).rounded()
        }.onEnded { _ in
            isEditing = false
            editing(false)
        })
        .onDisappear {
            if isEditing { editing(false) }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(Text(value, format: .number))
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            let step = direction == .increment ? 1.0 : -1.0
            value = min(max(value + step, range.lowerBound), range.upperBound)
        }
    }
}

public extension EnvironmentValues {
    @Entry var settingsEditing: (Bool) -> Void = { _ in }
}
