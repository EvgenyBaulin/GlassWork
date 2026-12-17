import Foundation

/// The choices of the Generator widget, kept in the options of its module.
public struct PasswordOptions: Sendable, Equatable {
    public static let lengthKey = "generator.length"
    public static let symbolsKey = "generator.symbols"
    public static let numbersKey = "generator.numbers"
    public static let lengthRange = 8 ... 32
    public static let defaultLength = 20

    public var length = defaultLength
    public var symbols = true
    public var numbers = true

    public init() {}

    public init(options: [String: String]) {
        length = Self.clamp(options.number(Self.lengthKey, default: Self.defaultLength))
        symbols = options.flag(Self.symbolsKey, default: true)
        numbers = options.flag(Self.numbersKey, default: true)
    }

    /// Defaults are not stored, so an untouched card leaves the options empty.
    public func write(to options: inout [String: String]) {
        options[Self.lengthKey] = length == Self.defaultLength ? nil : String(length)
        options[Self.symbolsKey] = symbols ? nil : "false"
        options[Self.numbersKey] = numbers ? nil : "false"
    }

    public static func clamp(_ length: Int) -> Int {
        min(max(length, lengthRange.lowerBound), lengthRange.upperBound)
    }

    /// Where the length stands in its range, 0 to 1: the slider's fill.
    public var lengthFraction: Double {
        let range = Self.lengthRange
        return Double(Self.clamp(length) - range.lowerBound) / Double(range.upperBound - range.lowerBound)
    }
}

public extension AppSettings {
    mutating func updateGenerator(_ change: (inout PasswordOptions) -> Void) {
        update(.generator) { module in
            var state = PasswordOptions(options: module.options)
            change(&state)
            state.write(to: &module.options)
        }
    }
}

public enum PasswordStrength: Sendable, Equatable {
    case weak, fair, good, strong
}

/// Random passwords. The characters come from the system's secure random source.
public enum PasswordGenerator {
    public static let lowercase = Array("abcdefghijklmnopqrstuvwxyz")
    public static let uppercase = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    public static let digits = Array("0123456789")
    public static let symbols = Array("!@#$%^&*-_=+?")
    /// The entropy at which the strength bar is full.
    public static let fullBits = 136.0

    /// The sets a password draws from. Letters are always in; a password has at least one of each set.
    public static func sets(for options: PasswordOptions) -> [[Character]] {
        var sets = [lowercase, uppercase]
        if options.numbers {
            sets.append(digits)
        }
        if options.symbols {
            sets.append(symbols)
        }
        return sets
    }

    public static func generate(_ options: PasswordOptions) -> String {
        var random = SystemRandomNumberGenerator()
        return generate(options, using: &random)
    }

    public static func generate(_ options: PasswordOptions, using random: inout some RandomNumberGenerator) -> String {
        let sets = sets(for: options)
        let pool = sets.flatMap(\.self)
        let length = max(PasswordOptions.clamp(options.length), sets.count)
        var characters = sets.compactMap { $0.randomElement(using: &random) }
        while characters.count < length {
            characters.append(pool.randomElement(using: &random) ?? "a")
        }
        characters.shuffle(using: &random)
        return String(characters)
    }

    /// Bits of entropy of a password drawn evenly from the sets.
    public static func entropyBits(_ options: PasswordOptions) -> Double {
        let poolSize = sets(for: options).reduce(0) { $0 + $1.count }
        return Double(PasswordOptions.clamp(options.length)) * log2(Double(poolSize))
    }

    public static func strength(_ options: PasswordOptions) -> PasswordStrength {
        switch entropyBits(options) {
        case ..<50: .weak
        case ..<70: .fair
        case ..<90: .good
        default: .strong
        }
    }

    /// The strength bar's fill, 0 to 1.
    public static func strengthFraction(_ options: PasswordOptions) -> Double {
        min(entropyBits(options) / fullBits, 1)
    }
}
