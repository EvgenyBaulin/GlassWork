import Foundation
@testable import GlassWorkCore
import Testing

struct PasswordOptionsEdgeTests {
    @Test(arguments: [Int.min, -1, 0, 8, 32, Int.max])
    func entropyUsesTheClampedLength(length: Int) {
        var options = PasswordOptions()
        options.length = length
        options.symbols = false
        options.numbers = false
        let expected = Double(min(max(length, 8), 32)) * log2(52.0)
        #expect(abs(PasswordGenerator.entropyBits(options) - expected) < 1e-10)
        #expect((0 ... 1).contains(options.lengthFraction))
        #expect((0 ... 1).contains(PasswordGenerator.strengthFraction(options)))
    }

    @Test func entropyCountsOnlyEnabledCharacterSets() {
        var options = PasswordOptions()
        options.length = 8
        #expect(abs(PasswordGenerator.entropyBits(options) - 8 * log2(75.0)) < 1e-10)
        options.symbols = false
        #expect(abs(PasswordGenerator.entropyBits(options) - 8 * log2(62.0)) < 1e-10)
        options.numbers = false
        #expect(abs(PasswordGenerator.entropyBits(options) - 8 * log2(52.0)) < 1e-10)
    }

    @Test func malformedAndExtremeStoredLengthsPreserveForeignOptions() {
        var options = [PasswordOptions.lengthKey: String(Int.max), "future.option": "kept"]
        let decoded = PasswordOptions(options: options)
        #expect(decoded.length == 32)
        decoded.write(to: &options)
        #expect(options["future.option"] == "kept")
        PasswordOptions().write(to: &options)
        #expect(options == ["future.option": "kept"])
        for text in ["", "1.5", "999999999999999999999999"] {
            #expect(PasswordOptions(options: [PasswordOptions.lengthKey: text]).length == 20)
        }
        #expect(PasswordOptions(options: [PasswordOptions.lengthKey: String(Int.min)]).length == 8)
    }
}
