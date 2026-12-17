import Foundation

public enum CalculatorError: Error, Equatable, Sendable {
    case invalid, divisionByZero, overflow
}

/// A value, and whether it is a bare percentage, which in a sum is a share of the other side.
private typealias Operand = (value: Double, isPercent: Bool)

/// Evaluates what the Calculator widget is typed: numbers, + − × ÷, parentheses and percent. A small parser of its
/// own, so nothing a person types is ever handed to a general expression engine.
public enum Calculator {
    public static let maxLength = 200
    /// Results beyond this are an overflow: past it a double no longer keeps the digits of a calculation.
    public static let limit = 1e15
    private static let maxDepth = 48

    public static func evaluate(_ text: String) -> Result<Double, CalculatorError> {
        guard text.count <= maxLength else { return .failure(.invalid) }
        var parser = Parser(Array(text))
        do {
            let value = try parser.parseAll()
            return .success(value)
        } catch let error as CalculatorError {
            return .failure(error)
        } catch {
            return .failure(.invalid)
        }
    }

    /// Up to ten decimals, no grouping, in the separator of the locale.
    public static func format(_ value: Double, locale: Locale = .current) -> String {
        let rounded = (value * 1e10).rounded() / 1e10
        let shown = rounded == 0 ? 0 : rounded
        return shown.formatted(.number.precision(.fractionLength(0 ... 10)).grouping(.never).locale(locale))
    }

    /// An expression as it is shown: the point becomes the separator of the locale.
    public static func display(_ expression: String, locale: Locale = .current) -> String {
        guard let separator = locale.decimalSeparator, separator != "." else { return expression }
        return expression.replacingOccurrences(of: ".", with: separator)
    }

    static func isPoint(_ character: Character) -> Bool {
        character == "." || character == ","
    }

    public static let operators: Set<Character> = ["+", "−", "×", "÷"]

    private struct Parser {
        let chars: [Character]
        var index = 0
        var depth = 0

        init(_ chars: [Character]) {
            self.chars = chars
        }

        mutating func parseAll() throws -> Double {
            let value = try expression().value
            skipSpaces()
            guard index == chars.count else { throw CalculatorError.invalid }
            return value
        }

        mutating func skipSpaces() {
            while index < chars.count, chars[index] == " " {
                index += 1
            }
        }

        mutating func peek() -> Character? {
            skipSpaces()
            return index < chars.count ? chars[index] : nil
        }

        func check(_ value: Double) throws {
            guard value.isFinite, abs(value) <= Calculator.limit else { throw CalculatorError.overflow }
        }

        mutating func expression() throws -> Operand {
            var result = try term()
            while let symbol = peek(), "+−-".contains(symbol) {
                index += 1
                let right = try term()
                let amount = right.isPercent ? result.value * right.value : right.value
                let next = symbol == "+" ? result.value + amount : result.value - amount
                try check(next)
                result = (next, false)
            }
            return result
        }

        mutating func term() throws -> Operand {
            var result = try unary()
            while let symbol = peek(), "×*÷/".contains(symbol) {
                index += 1
                let right = try unary()
                if "×*".contains(symbol) {
                    result = (result.value * right.value, false)
                } else {
                    guard right.value != 0 else { throw CalculatorError.divisionByZero }
                    result = (result.value / right.value, false)
                }
                try check(result.value)
            }
            return result
        }

        mutating func unary() throws -> Operand {
            depth += 1
            defer { depth -= 1 }
            guard depth <= Calculator.maxDepth else { throw CalculatorError.invalid }
            if let symbol = peek(), "+−-".contains(symbol) {
                index += 1
                let inner = try unary()
                return symbol == "+" ? inner : (-inner.value, inner.isPercent)
            }
            var operand = try primary()
            while peek() == "%" {
                index += 1
                operand = (operand.value / 100, true)
            }
            return operand
        }

        mutating func primary() throws -> Operand {
            guard let first = peek() else { throw CalculatorError.invalid }
            if first == "(" {
                index += 1
                depth += 1
                defer { depth -= 1 }
                guard depth <= Calculator.maxDepth else { throw CalculatorError.invalid }
                let inner = try expression()
                guard peek() == ")" else { throw CalculatorError.invalid }
                index += 1
                return (inner.value, false)
            }
            return try (number(), false)
        }

        mutating func number() throws -> Double {
            var text = ""
            var hasPoint = false
            var digits = 0
            while index < chars.count {
                let character = chars[index]
                if character.isASCII, character.isNumber {
                    text.append(character)
                    digits += 1
                } else if Calculator.isPoint(character), !hasPoint {
                    hasPoint = true
                    text.append(".")
                } else {
                    break
                }
                index += 1
            }
            guard digits > 0, let value = Double(text) else { throw CalculatorError.invalid }
            try check(value)
            return value
        }
    }
}

/// The calculator's keys and what they do to an expression. The expression keeps a plain point and the signs
/// + − × ÷, whatever was typed.
public struct CalculatorModel: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let expression: String
        public let result: String
    }

    public static let historyLimit = 20

    public private(set) var expression = ""
    /// Newest first.
    public private(set) var history: [Entry] = []
    /// Right after "=": a digit starts a new calculation, an operator carries on with the result.
    private var isFresh = false

    public init(expression: String = "", history: [Entry] = []) {
        self.expression = expression
        self.history = history
    }

    public enum Preview: Equatable, Sendable {
        case empty
        case value(String)
        case error(CalculatorError)
    }

    /// The result so far: a trailing operator is left out, and an open parenthesis is closed.
    public func preview(locale: Locale = .current) -> Preview {
        var text = expression
        while let last = text.last, Calculator.operators.contains(last) || last == "(" {
            text.removeLast()
        }
        guard !text.isEmpty else { return .empty }
        let open = text.filter { $0 == "(" }.count - text.filter { $0 == ")" }.count
        text += String(repeating: ")", count: max(open, 0))
        switch Calculator.evaluate(text) {
        case let .success(value): return .value(Calculator.format(value, locale: locale))
        case let .failure(error): return .error(error)
        }
    }

    public mutating func clear() {
        expression = ""
        isFresh = false
    }

    public mutating func deleteLast() {
        guard !expression.isEmpty else { return }
        expression.removeLast()
        isFresh = false
    }

    /// Takes one typed character; what a calculator has no key for is ignored.
    public mutating func press(_ character: Character) {
        switch character {
        case "0" ... "9": pressDigit(character)
        case ".", ",": pressPoint()
        case "+", "-", "−", "*", "×", "/", "÷": pressOperator(Self.canonical(character))
        case "%": pressPercent()
        case "(": pressOpen()
        case ")": pressClose()
        default: break
        }
    }

    private static func canonical(_ character: Character) -> Character {
        switch character {
        case "-": "−"
        case "*": "×"
        case "/": "÷"
        default: character
        }
    }

    private var last: Character? {
        expression.last
    }

    private var endsWithOperator: Bool {
        last.map(Calculator.operators.contains) ?? false
    }

    private var endsWithValue: Bool {
        guard let last else { return false }
        return last.isNumber || last == ")" || last == "%"
    }

    private mutating func pressDigit(_ digit: Character) {
        if isFresh {
            expression = ""
        }
        isFresh = false
        guard last != ")", last != "%", expression.count < Calculator.maxLength else { return }
        expression.append(digit)
    }

    private mutating func pressPoint() {
        if isFresh {
            expression = ""
        }
        isFresh = false
        guard last != ")", last != "%", expression.count < Calculator.maxLength - 1 else { return }
        let trailing = expression.reversed().prefix { $0.isNumber || Calculator.isPoint($0) }
        guard !trailing.contains(where: Calculator.isPoint) else { return }
        expression.append(trailing.isEmpty ? "0." : ".")
    }

    private mutating func pressOperator(_ symbol: Character) {
        isFresh = false
        guard expression.count < Calculator.maxLength else { return }
        if expression.isEmpty || last == "(" {
            if symbol == "−" {
                expression.append(symbol)
            }
            return
        }
        guard endsWithOperator else {
            expression.append(symbol)
            return
        }
        let before = expression.dropLast().last
        let hasSignAfterOperator = last == "−" && before.map(Calculator.operators.contains) == true
        if hasSignAfterOperator {
            expression.removeLast(2)
            expression.append(symbol)
        } else if symbol == "−", last == "×" || last == "÷" {
            expression.append(symbol)
        } else {
            expression.removeLast()
            if expression.isEmpty || expression.last == "(" {
                if symbol == "−" { expression.append(symbol) }
            } else {
                expression.append(symbol)
            }
        }
    }

    private mutating func pressPercent() {
        isFresh = false
        guard endsWithValue, expression.count < Calculator.maxLength else { return }
        expression.append("%")
    }

    private mutating func pressOpen() {
        if isFresh {
            expression = ""
        }
        isFresh = false
        guard expression.isEmpty || endsWithOperator || last == "(", expression.count < Calculator.maxLength else {
            return
        }
        expression.append("(")
    }

    private mutating func pressClose() {
        isFresh = false
        let open = expression.filter { $0 == "(" }.count - expression.filter { $0 == ")" }.count
        guard open > 0, endsWithValue, expression.count < Calculator.maxLength else { return }
        expression.append(")")
    }

    /// Turns the number at the end into its opposite, in whatever sum it stands.
    public mutating func negate() {
        isFresh = false
        let chars = Array(expression)
        var start = chars.count
        while start > 0, chars[start - 1].isNumber || Calculator.isPoint(chars[start - 1]) {
            start -= 1
        }
        guard start < chars.count else { return }
        guard start > 0 else {
            expression = "−" + expression
            return
        }
        let previous = chars[start - 1]
        let isSign = previous == "−" && (start == 1 || Calculator.operators.contains(chars[start - 2]) ||
            chars[start - 2] == "(")
        var changed = chars
        switch previous {
        case "−" where isSign: changed.remove(at: start - 1)
        case "−": changed[start - 1] = "+"
        case "+": changed[start - 1] = "−"
        default: changed.insert("−", at: start)
        }
        expression = String(changed)
    }

    /// Settles the sum. Returns the result as shown, for the pasteboard, or nil when there is none.
    @discardableResult
    public mutating func equals(locale: Locale = .current) -> String? {
        guard case let .value(shown) = preview(locale: locale),
              case let .success(value) = Calculator.evaluate(closed(expression))
        else { return nil }
        history.insert(Entry(expression: expression, result: shown), at: 0)
        history = Array(history.prefix(Self.historyLimit))
        let plain = Calculator.format(value, locale: Locale(identifier: "en_US_POSIX"))
        expression = plain.replacingOccurrences(of: "-", with: "−")
        isFresh = true
        return shown
    }

    private func closed(_ text: String) -> String {
        var text = text
        while let last = text.last, Calculator.operators.contains(last) || last == "(" {
            text.removeLast()
        }
        let open = text.filter { $0 == "(" }.count - text.filter { $0 == ")" }.count
        return text + String(repeating: ")", count: max(open, 0))
    }
}
