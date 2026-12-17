import CoreImage
import Foundation
@testable import GlassWorkCore
import Testing

struct DockUtilityModuleTests {
    @Test
    func utilityWidgetsAreDockOnlyAndOffByDefault() {
        let ids: Set<ModuleID> = [.qrCode, .generator, .textTools]
        #expect(ids.isSubset(of: Set(ModuleID.allCases.filter(\.isDockOnly))))
        #expect(ids.isDisjoint(with: ModuleID.shortcutModules))
        #expect(ids.isSubset(of: Set(ModuleID.dockWidgets)))
        let settings = AppSettings()
        for id in ids {
            #expect(settings.module(id)?.mode == .off)
        }
    }

    @Test
    func clickingAUtilityTileOpensItsCard() {
        for module in [ModuleID.qrCode, .generator, .textTools] {
            #expect(DockWidgetClick.resolve(module, context: DockWidgetContext(), at: Date()) == .showCard)
        }
    }
}

struct QRCodeTests {
    private func decode(_ png: Data) -> String? {
        guard let image = CIImage(data: png),
              let detector = CIDetector(
                  ofType: CIDetectorTypeQRCode,
                  context: CIContext(options: [.useSoftwareRenderer: true]),
                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
              )
        else { return nil }
        return (detector.features(in: image).first as? CIQRCodeFeature)?.messageString
    }

    @Test
    func emptyTextMakesNoCode() {
        #expect(QRCode.matrix(for: "") == nil)
    }

    @Test
    func textBeyondTheLimitMakesNoCode() {
        #expect(QRCode.matrix(for: String(repeating: "a", count: QRCode.maxBytes + 1)) == nil)
        #expect(QRCode.matrix(for: String(repeating: "a", count: QRCode.maxBytes)) != nil)
    }

    @Test
    func matrixIsSquareWithFinderPatternsInThreeCorners() throws {
        let matrix = try #require(QRCode.matrix(for: "https://example.com"))
        // Version 1 is 21 modules, and every version adds four.
        #expect(matrix.size >= 21 && (matrix.size - 21) % 4 == 0)
        #expect(matrix.modules.count == matrix.size * matrix.size)
        let last = matrix.size - 1
        for (column, row) in [(0, 0), (last, 0), (0, last)] {
            #expect(matrix.isDark(column: column, row: row))
        }
        // The separator next to a finder pattern is light.
        #expect(!matrix.isDark(column: 7, row: 0) && !matrix.isDark(column: 0, row: 7))
        // The finder pattern's ring and its light gap.
        #expect(matrix.isDark(column: 6, row: 0))
        #expect(!matrix.isDark(column: 1, row: 1))
        #expect(matrix.isDark(column: 2, row: 2))
        #expect(!matrix.isDark(column: -1, row: 0))
    }

    @Test(arguments: ["https://example.com/a?b=c", "Hello", "Привет, мир", "日本語のテキスト 🎉", "line one\nline two"])
    func pngReadsBackAsTheSameText(text: String) throws {
        let matrix = try #require(QRCode.matrix(for: text))
        let png = try #require(QRCode.pngData(for: matrix))
        #expect(decode(png) == text)
    }

    @Test
    func pngHasTheQuietZoneAndScale() throws {
        let matrix = try #require(QRCode.matrix(for: "x"))
        let png = try #require(QRCode.pngData(for: matrix, scale: 4))
        let image = try #require(CIImage(data: png))
        #expect(Int(image.extent.width) == (matrix.size + 2 * QRCode.quietZone) * 4)
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }
}

struct PasswordGeneratorTests {
    /// A source that counts up, so a test can tell what it drew from.
    private struct Counting: RandomNumberGenerator {
        var state: UInt64 = 1
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state
        }
    }

    private func options(length: Int, symbols: Bool, numbers: Bool) -> PasswordOptions {
        var options = PasswordOptions()
        options.length = length
        options.symbols = symbols
        options.numbers = numbers
        return options
    }

    @Test(arguments: [8, 20, 32])
    func passwordHasTheLengthAndOneOfEachSet(length: Int) {
        let options = options(length: length, symbols: true, numbers: true)
        var random = Counting()
        for _ in 0 ..< 200 {
            let password = Array(PasswordGenerator.generate(options, using: &random))
            #expect(password.count == length)
            for set in PasswordGenerator.sets(for: options) {
                #expect(password.contains { set.contains($0) })
            }
        }
    }

    @Test
    func switchesLeaveSetsOut() {
        var random = Counting()
        for _ in 0 ..< 100 {
            let plain = PasswordGenerator.generate(options(length: 12, symbols: false, numbers: false), using: &random)
            #expect(plain.allSatisfy { $0.isASCII && $0.isLetter })
            let digitsOnly = PasswordGenerator.generate(
                options(length: 12, symbols: false, numbers: true),
                using: &random
            )
            #expect(digitsOnly.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) })
        }
    }

    @Test
    func lengthIsKeptInRange() {
        #expect(PasswordGenerator.generate(options(length: 1, symbols: true, numbers: true)).count == 8)
        #expect(PasswordGenerator.generate(options(length: 500, symbols: true, numbers: true)).count == 32)
    }

    @Test
    func systemSourceGivesDifferentPasswords() {
        let options = PasswordOptions()
        let passwords = Set((0 ..< 50).map { _ in PasswordGenerator.generate(options) })
        #expect(passwords.count == 50)
    }

    @Test
    func everyCharacterOfASetAppearsOverManyDraws() {
        var random = Counting()
        let options = options(length: 32, symbols: true, numbers: true)
        var seen = Set<Character>()
        for _ in 0 ..< 200 {
            seen.formUnion(PasswordGenerator.generate(options, using: &random))
        }
        let all = PasswordGenerator.sets(for: options).flatMap(\.self)
        #expect(seen == Set(all))
    }

    @Test
    func strengthFollowsLengthAndSets() {
        #expect(PasswordGenerator.strength(options(length: 8, symbols: false, numbers: false)) == .weak)
        #expect(PasswordGenerator.strength(options(length: 12, symbols: false, numbers: false)) == .fair)
        #expect(PasswordGenerator.strength(options(length: 14, symbols: true, numbers: true)) == .good)
        #expect(PasswordGenerator.strength(PasswordOptions()) == .strong)
        let fraction = PasswordGenerator.strengthFraction(PasswordOptions())
        #expect(fraction > 0.9 && fraction < 0.95)
        #expect(PasswordGenerator.strengthFraction(options(length: 32, symbols: true, numbers: true)) == 1)
    }

    @Test
    func lengthFractionIsTheSliderFill() {
        #expect(PasswordOptions().lengthFraction == 0.5)
        #expect(options(length: 8, symbols: true, numbers: true).lengthFraction == 0)
        #expect(options(length: 32, symbols: true, numbers: true).lengthFraction == 1)
    }

    @Test
    func optionsPersistOnlyWhatDiffersFromTheDefaults() {
        var settings = AppSettings()
        settings.updateGenerator { $0.length = 12 }
        settings.updateGenerator { $0.symbols = false }
        let stored = settings.module(.generator)?.options ?? [:]
        let state = PasswordOptions(options: stored)
        #expect(state.length == 12 && !state.symbols && state.numbers)
        #expect(stored[PasswordOptions.numbersKey] == nil)
        settings.updateGenerator { $0 = PasswordOptions() }
        #expect(settings.module(.generator)?.options.isEmpty == true)
    }

    @Test
    func storedLengthOutOfRangeIsClamped() {
        #expect(PasswordOptions(options: [PasswordOptions.lengthKey: "999"]).length == 32)
        #expect(PasswordOptions(options: [PasswordOptions.lengthKey: "abc"]).length == 20)
    }
}

struct TextToolsTests {
    @Test
    func theDesignsExample() {
        #expect(TextTransform.titleCase.apply(to: "glass work dock") == "Glass Work Dock")
        #expect(TextTransform.uppercase.apply(to: "glass work dock") == "GLASS WORK DOCK")
        #expect(TextTransform.camelCase.apply(to: "glass work dock") == "glassWorkDock")
        #expect(TextTransform.snakeCase.apply(to: "glass work dock") == "glass_work_dock")
        let stats = TextStats("Glass Work Dock")
        #expect(stats.characters == 15 && stats.words == 3)
    }

    @Test
    func trimRemovesOuterWhitespaceOnly() {
        #expect(TextTransform.trim.apply(to: " \n\t a  b \u{00A0}\n") == "a  b")
        #expect(TextTransform.trim.apply(to: "   ") == "")
    }

    @Test
    func caseChangesFollowUnicodeRules() {
        #expect(TextTransform.uppercase.apply(to: "straße") == "STRASSE")
        #expect(TextTransform.lowercase.apply(to: "ÀÉÎ ǅ") == "àéî ǆ")
        #expect(TextTransform.uppercase.apply(to: "привет") == "ПРИВЕТ")
        // A letter with a combining accent is one character and stays whole.
        #expect(TextTransform.uppercase.apply(to: "e\u{301}") == "E\u{301}")
        #expect(TextTransform.titleCase.apply(to: "éCOLE normale") == "École Normale")
    }

    @Test
    func titleCaseHandlesApostrophesNumbersAndSharpS() {
        #expect(TextTransform.titleCase.apply(to: "don't STOP, it's 3rd o’clock") == "Don't Stop, It's 3rd O’clock")
        #expect(TextTransform.titleCase.apply(to: "ßtraße") == "Sstraße")
        #expect(TextTransform.titleCase.apply(to: "") == "")
        #expect(TextTransform.titleCase.apply(to: "  two   spaces ") == "  Two   Spaces ")
    }

    @Test
    func wordsAreFoundBySeparatorsAndCaseChanges() {
        #expect(TextTransform.words(in: "helloWorld") == ["hello", "World"])
        #expect(TextTransform.words(in: "hello_world-foo.bar") == ["hello", "world", "foo", "bar"])
        #expect(TextTransform.words(in: "HTTPServerError") == ["HTTP", "Server", "Error"])
        #expect(TextTransform.words(in: "utf8Encoder") == ["utf8", "Encoder"])
        #expect(TextTransform.words(in: "  ...  ").isEmpty)
        #expect(TextTransform.words(in: "Привет мир") == ["Привет", "мир"])
    }

    @Test
    func camelAndSnakeConvertBetweenEachOther() {
        #expect(TextTransform.snakeCase.apply(to: "someVariableName") == "some_variable_name")
        #expect(TextTransform.camelCase.apply(to: "some_variable_name") == "someVariableName")
        #expect(TextTransform.camelCase.apply(to: "HTTP Server") == "httpServer")
        #expect(TextTransform.snakeCase.apply(to: "HTTPServer") == "http_server")
        #expect(TextTransform.camelCase.apply(to: "") == "")
        #expect(TextTransform.snakeCase.apply(to: "!!!") == "")
    }

    @Test
    func statsCountCharactersAsPeopleSeeThem() {
        #expect(TextStats("").characters == 0 && TextStats("").words == 0)
        #expect(TextStats("👨‍👩‍👧 ok").characters == 4)
        #expect(TextStats("e\u{301}").characters == 1)
        #expect(TextStats("one, two;  three\nfour").words == 4)
        #expect(TextStats("don't stop").words == 2)
        #expect(TextStats("glass_work_dock").words == 3)
    }

    @Test
    func theChosenTransformIsStoredUnlessItIsTheDefault() {
        var options: [String: String] = [:]
        TextTransform.snakeCase.write(to: &options)
        #expect(TextTransform(options: options) == .snakeCase)
        TextTransform.titleCase.write(to: &options)
        #expect(options.isEmpty)
        #expect(TextTransform(options: [TextTransform.optionKey: "nonsense"]) == .titleCase)
    }
}
