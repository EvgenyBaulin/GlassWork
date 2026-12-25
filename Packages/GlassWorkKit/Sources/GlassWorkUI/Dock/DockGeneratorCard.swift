import GlassWorkCore
import SwiftUI

/// The Generator card of the Dock: a password, its length and kinds of characters, and how strong it is.
/// The password lives only here: it is never saved, and it is copied marked as concealed.
struct GeneratorPanel: View {
    @Environment(\.panelActions) private var actions
    @State private var password = ""
    @State private var flash = CopiedFlash()

    private var options: PasswordOptions {
        PasswordOptions(options: actions.moduleOptions(.generator))
    }

    var body: some View {
        GeneratorCard(
            password: password,
            options: options,
            copied: flash.isShowing,
            onChange: { new in
                actions.updateState { $0.updateGenerator { $0 = new } }
                password = PasswordGenerator.generate(new)
            },
            onCopy: {
                DockPasteboard.copyConcealed(password)
                flash.show()
            },
            onRegenerate: { password = PasswordGenerator.generate(options) }
        )
        .onAppear {
            if password.isEmpty {
                password = PasswordGenerator.generate(options)
            }
        }
    }
}

struct GeneratorCard: View {
    let password: String
    let options: PasswordOptions
    var copied = false
    var onChange: (PasswordOptions) -> Void = { _ in }
    var onCopy: () -> Void = {}
    var onRegenerate: () -> Void = {}

    private static let sliderWidth = 214.0
    private static let strengthWidth = 234.0

    var body: some View {
        let strength = PasswordGenerator.strength(options)
        DockUtilityCard(module: .generator, height: 226) {
            Text(password)
                .font(.system(size: 14, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 12)
                .frame(width: 288, height: 40, alignment: .leading)
                .background(DockUtilityInk.field, in: .rect(cornerRadius: 10))
                .placed(15, 51)
            Text(loc("Length \(options.length)"))
                .font(.system(size: 12))
                .foregroundStyle(DockUtilityInk.secondary)
                .monospacedDigit()
                .placed(15, 103)
            slider.placed(89, 109)
            Text(loc("Symbols")).font(.system(size: 13)).placed(15, 127)
            DockUtilitySwitch(isOn: binding(\.symbols), label: loc("Symbols")).placed(89, 125)
            Text(loc("Numbers")).font(.system(size: 13)).placed(169, 127)
            DockUtilitySwitch(isOn: binding(\.numbers), label: loc("Numbers")).placed(249, 125)
            Text(Self.title(strength))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Self.tint(strength).asText)
                .placed(15, 161)
            DockUtilityBar(
                fraction: PasswordGenerator.strengthFraction(options),
                tint: Self.tint(strength),
                width: Self.strengthWidth
            )
            .placed(69, 167)
            DockUtilityButton(title: copied ? loc("Copied") : loc("Copy"), width: 140, isPrimary: true, action: onCopy)
                .placed(15, 187)
            DockUtilityButton(title: loc("Regenerate"), width: 140, action: onRegenerate).placed(163, 187)
        }
    }

    private func binding(_ keyPath: WritableKeyPath<PasswordOptions, Bool>) -> Binding<Bool> {
        Binding(
            get: { options[keyPath: keyPath] },
            set: { value in
                var new = options
                new[keyPath: keyPath] = value
                onChange(new)
            }
        )
    }

    /// The length bar is a slider: a press or drag anywhere along it picks a length.
    private var slider: some View {
        DockUtilityBar(fraction: options.lengthFraction, tint: Palette.green, width: Self.sliderWidth)
            .frame(height: 20)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let range = PasswordOptions.lengthRange
                let fraction = min(max(drag.location.x / Self.sliderWidth, 0), 1)
                let length = range.lowerBound + Int((fraction * Double(range.count - 1)).rounded())
                if length != options.length {
                    var new = options
                    new.length = length
                    onChange(new)
                }
            })
            .accessibilityElement()
            .accessibilityLabel(loc("Length"))
            .accessibilityValue(String(options.length))
            .accessibilityAdjustableAction { direction in
                var new = options
                new.length = PasswordOptions.clamp(options.length + (direction == .increment ? 1 : -1))
                onChange(new)
            }
    }

    static func title(_ strength: PasswordStrength) -> String {
        switch strength {
        case .weak: loc("Weak")
        case .fair: loc("Fair")
        case .good: loc("Good")
        case .strong: loc("Strong")
        }
    }

    static func tint(_ strength: PasswordStrength) -> Color {
        switch strength {
        case .weak: Palette.red
        case .fair: Palette.orange
        case .good: Palette.yellow
        case .strong: Palette.green
        }
    }
}

/// The design's switch with a name for VoiceOver.
struct DockUtilitySwitch: View {
    @Binding var isOn: Bool
    let label: String

    var body: some View {
        SetupSwitch(isOn: $isOn).controlSize(.mini).accessibilityLabel(label)
    }
}
