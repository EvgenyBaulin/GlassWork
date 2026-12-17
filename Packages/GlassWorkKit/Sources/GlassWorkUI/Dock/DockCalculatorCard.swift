import GlassWorkCore
import SwiftUI

/// What a key of the calculator does.
enum CalculatorKey: Equatable {
    case character(Character)
    case clear, negate, delete, equals
}

/// The Calculator card of the Dock: type or click a sum, Return copies the result.
struct CalculatorPanel: View {
    @State private var model = CalculatorModel()
    @State private var flash = CopiedFlash()
    @FocusState private var isFocused: Bool

    var body: some View {
        CalculatorCard(model: model, copied: flash.isShowing, onKey: handle)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(phases: [.down, .repeat]) { press in
                guard !press.modifiers.contains(.command), !press.modifiers.contains(.control) else { return .ignored }
                switch press.key {
                case .return: handle(.equals)
                case .delete: handle(.delete)
                case .escape: handle(.clear)
                default:
                    guard press.characters.count == 1, let character = press.characters.first else { return .ignored }
                    if character == "=" {
                        handle(.equals)
                    } else if CalculatorCard.typed.contains(character) {
                        handle(.character(character))
                    } else {
                        return .ignored
                    }
                }
                return .handled
            }
            .task { isFocused = true }
    }

    private func handle(_ key: CalculatorKey) {
        switch key {
        case let .character(character): model.press(character)
        case .clear: model.clear()
        case .negate: model.negate()
        case .delete: model.deleteLast()
        case .equals:
            if let shown = model.equals() {
                DockPasteboard.copy(shown)
                flash.show()
            }
        }
    }
}

struct CalculatorCard: View {
    let model: CalculatorModel
    var copied = false
    var locale = Locale.current
    var onKey: (CalculatorKey) -> Void = { _ in }

    /// What the keyboard may type, besides Return, Delete and Escape.
    static let typed: Set<Character> = Set("0123456789.,+-−*×/÷%()")

    private static let rows: [[String]] = [
        ["C", "±", "%", "÷"], ["7", "8", "9", "×"], ["4", "5", "6", "−"], ["1", "2", "3", "+"],
        ["0", ".", "⌫", "="],
    ]
    private static let accents: Set<String> = ["÷", "×", "−", "+", "="]

    /// Operators between two values get a space on each side, as the design writes "128 × 3".
    static func spaced(_ expression: String) -> String {
        var text = ""
        var previous: Character?
        for character in expression {
            if Calculator.operators.contains(character), let previous, previous.isNumber || previous == ")" ||
                previous == "%"
            {
                text += " \(character) "
            } else {
                text.append(character)
            }
            previous = character
        }
        return text
    }

    private var result: (text: String, isError: Bool) {
        switch model.preview(locale: locale) {
        case .empty: ("0", false)
        case let .value(text): (text, false)
        case .error(.divisionByZero): (loc("Can’t divide by zero"), true)
        case .error(.overflow): (loc("Too large"), true)
        case .error(.invalid): (loc("Not a valid sum"), true)
        }
    }

    var body: some View {
        let shown = result
        DockUtilityCard(module: .calculator, height: 366) {
            Text(Self.spaced(Calculator.display(model.expression, locale: locale)))
                .font(.system(size: 13))
                .foregroundStyle(DockUtilityInk.secondary)
                .lineLimit(1)
                .truncationMode(.head)
                .frame(width: 288, alignment: .trailing)
                .placed(15, 49)
            Text(shown.text)
                .font(.system(size: shown.isError ? 14 : 30, weight: .heavy, design: .rounded))
                .foregroundStyle(shown.isError ? DockUtilityInk.secondary : DockUtilityInk.strong)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: 288, height: 36, alignment: .trailing)
                .placed(15, 65)
            ForEach(Array(Self.rows.enumerated()), id: \.offset) { row, labels in
                ForEach(Array(labels.enumerated()), id: \.offset) { column, label in
                    key(label)
                        .placed(15 + 73 * Double(column), 109 + 44 * Double(row))
                }
            }
            DockCardCaption(text: copied ? loc("Copied") : loc("Type to calculate · Return copies"))
                .placed(15, 343)
        }
    }

    private func action(_ label: String) -> CalculatorKey {
        switch label {
        case "C": .clear
        case "±": .negate
        case "⌫": .delete
        case "=": .equals
        default: .character(label.first ?? "0")
        }
    }

    private func key(_ label: String) -> some View {
        let isAccent = Self.accents.contains(label)
        let shownLabel = label == "." ? (locale.decimalSeparator ?? ".") : label
        return Button { onKey(action(label)) } label: {
            Text(shownLabel)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isAccent ? Color(red: 0.110, green: 0.102, blue: 0.165) : DockUtilityInk.strong)
                .frame(width: 67, height: 38)
                .background(isAccent ? Palette.orange : DockUtilityInk.chip, in: .rect(cornerRadius: 10))
                .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
