import Foundation
@testable import GlassWorkCore
import Testing

struct DockToolsModuleTests {
    @Test
    func toolWidgetsAreDockOnlyAndOffByDefault() {
        let ids: [ModuleID] = [.shortcuts, .calculator, .emoji, .dictionary, .converter]
        for id in ids {
            #expect(id.isDockOnly)
            #expect(ModuleID.dockWidgets.contains(id))
            #expect(!ModuleID.shortcutModules.contains(id))
            #expect(AppSettings().module(id)?.mode == .off)
            #expect(DockWidgetClick.resolve(id, context: DockWidgetContext(), at: Date()) == .showCard)
        }
    }
}

private func shortcutsClient(_ status: Int32, _ stdout: String = "") -> (ShortcutsClient, FakeRunner) {
    let runner = FakeRunner { _, _ in ProcessOutput(status: status, stdout: stdout, stderr: "") }
    return (ShortcutsClient(runner: runner), runner)
}

struct ShortcutsClientTests {
    @Test
    func listIsOneNamePerLineWithoutBlanksCopiesOrOptions() {
        let output = "Start focus\n\n  Resize images  \nStart focus\n--help\n-x\nLog water\r\n"
        #expect(ShortcutsClient.parseList(output) == ["Start focus", "Resize images", "Log water"])
        #expect(ShortcutsClient.parseList("").isEmpty)
    }

    @Test
    func listStates() async {
        let (ready, runner) = shortcutsClient(0, "One\nTwo\n")
        #expect(await ready.list() == .ready(["One", "Two"]))
        #expect(runner.calls == [[ShortcutsClient.executable, "list"]])
        #expect(await shortcutsClient(0, "\n\n").0.list() == .none)
        #expect(await shortcutsClient(1).0.list() == .unavailable)
        let missing = ShortcutsClient(runner: FakeRunner { _, _ in throw ProcessRunnerError.notFound("x") })
        #expect(await missing.list() == .unavailable)
    }

    @Test
    func runPassesTheNameAsOneArgument() async {
        let (client, runner) = shortcutsClient(0)
        #expect(await client.run("Start focus; rm -rf") == .done)
        #expect(runner.calls == [[ShortcutsClient.executable, "run", "Start focus; rm -rf"]])
    }

    @Test
    func runResults() async {
        #expect(await shortcutsClient(1).0.run("Start focus") == .failed)
        let slow = ShortcutsClient(runner: FakeRunner { _, _ in throw ProcessRunnerError.timedOut("x") })
        #expect(await slow.run("Start focus") == .timedOut)
        let (client, runner) = shortcutsClient(0)
        #expect(await client.run("-x") == .failed)
        #expect(await client.run("") == .failed)
        #expect(runner.calls.isEmpty)
    }
}

struct CalculatorTests {
    private func value(_ text: String) -> Double? {
        if case let .success(value) = Calculator.evaluate(text) { return value }
        return nil
    }

    @Test
    func precedenceAndParentheses() {
        #expect(value("2+3×4") == 14)
        #expect(value("(2+3)×4") == 20)
        #expect(value("128 × 3") == 384)
        #expect(value("10÷4") == 2.5)
        #expect(value("2−3−4") == -5)
        #expect(value("−(2+3)") == -5)
        #expect(value("5×−3") == -15)
        #expect(value("((1+2)×(3+4))") == 21)
    }

    @Test
    func percent() {
        #expect(value("50%") == 0.5)
        #expect(value("200+10%") == 220)
        #expect(value("200−10%") == 180)
        #expect(value("200×10%") == 20)
        #expect(value("50%%") == 0.005)
    }

    @Test
    func decimalMarks() {
        #expect(value("1.5+1,5") == 3)
        #expect(value(".5+.5") == 1)
        #expect(value("1.2.3") == nil)
        #expect(value("1..2") == nil)
    }

    @Test
    func mistakes() {
        #expect(Calculator.evaluate("1÷0") == .failure(.divisionByZero))
        #expect(Calculator.evaluate("1÷(2−2)") == .failure(.divisionByZero))
        #expect(Calculator.evaluate("1e5") == .failure(.invalid))
        #expect(Calculator.evaluate("2+") == .failure(.invalid))
        #expect(Calculator.evaluate("(2") == .failure(.invalid))
        #expect(Calculator.evaluate("2)") == .failure(.invalid))
        #expect(Calculator.evaluate("") == .failure(.invalid))
        #expect(Calculator.evaluate("abs(2)") == .failure(.invalid))
        #expect(Calculator.evaluate("2(3)") == .failure(.invalid))
        #expect(Calculator.evaluate(String(repeating: "(", count: 100) + "1") == .failure(.invalid))
        #expect(Calculator.evaluate(String(repeating: "1", count: 300)) == .failure(.invalid))
    }

    @Test
    func overflow() {
        #expect(Calculator.evaluate("999999999999×999999999999") == .failure(.overflow))
        #expect(Calculator.evaluate("99999999999999999999") == .failure(.overflow))
        #expect(value("999999999999999") == 999_999_999_999_999)
    }

    @Test
    func formattingFollowsTheLocale() {
        let russian = Locale(identifier: "ru_RU")
        let english = Locale(identifier: "en_US")
        #expect(Calculator.format(0.1 + 0.2, locale: english) == "0.3")
        #expect(Calculator.format(0.1 + 0.2, locale: russian) == "0,3")
        #expect(Calculator.format(1_234_567, locale: english) == "1234567")
        #expect(Calculator.format(-0.0, locale: english) == "0")
        #expect(Calculator.format(1.0 / 3, locale: english) == "0.3333333333")
        #expect(Calculator.display("1.5×2", locale: russian) == "1,5×2")
        #expect(Calculator.display("1.5×2", locale: english) == "1.5×2")
    }
}

struct CalculatorModelTests {
    private func typed(_ text: String) -> CalculatorModel {
        var model = CalculatorModel()
        text.forEach { model.press($0) }
        return model
    }

    private let english = Locale(identifier: "en_US")

    @Test
    func typingBuildsTheExpressionAndAPreview() {
        let model = typed("128*3")
        #expect(model.expression == "128×3")
        #expect(model.preview(locale: english) == .value("384"))
        #expect(typed("").preview(locale: english) == .empty)
        #expect(typed("5×").preview(locale: english) == .value("5"))
        #expect(typed("(2+3").preview(locale: english) == .value("5"))
        #expect(typed("1/0").preview(locale: english) == .error(.divisionByZero))
    }

    @Test
    func operatorsReplaceEachOtherAndSignsAreKept() {
        #expect(typed("5+×3").expression == "5×3")
        #expect(typed("5×-3").expression == "5×−3")
        #expect(typed("5×-+3").expression == "5+3")
        #expect(typed("+5").expression == "5")
        #expect(typed("-5").expression == "−5")
        #expect(typed("(×").expression == "(")
    }

    @Test
    func numbersTakeOnePointAndNothingFollowsAPercentOrAParenthesis() {
        #expect(typed("1.2.3").expression == "1.23")
        #expect(typed(".5").expression == "0.5")
        #expect(typed("50%5").expression == "50%")
        #expect(typed("(2)3").expression == "(2)")
        #expect(typed("2)").expression == "2")
        #expect(typed("%").expression == "")
        #expect(typed("2x").expression == "2")
    }

    @Test
    func negateTurnsTheLastNumber() {
        var model = typed("5")
        model.negate()
        #expect(model.expression == "−5")
        model.negate()
        #expect(model.expression == "5")
        model = typed("5−3")
        model.negate()
        #expect(model.expression == "5+3")
        model.negate()
        #expect(model.expression == "5−3")
        model = typed("5×3")
        model.negate()
        #expect(model.expression == "5×−3")
        model.negate()
        #expect(model.expression == "5×3")
        model = typed("5+")
        model.negate()
        #expect(model.expression == "5+")
    }

    @Test
    func equalsKeepsHistoryAndCarriesOn() {
        var model = typed("128×3")
        #expect(model.equals(locale: english) == "384")
        #expect(model.expression == "384")
        #expect(model.history == [.init(expression: "128×3", result: "384")])
        model.press("+")
        model.press("1")
        #expect(model.expression == "384+1")
        #expect(model.equals(locale: english) == "385")
        model.press("7")
        #expect(model.expression == "7")
        #expect(model.history.count == 2)
        #expect(model.history.first?.result == "385")
    }

    @Test
    func equalsOnAMistakeChangesNothing() {
        var model = typed("1÷0")
        #expect(model.equals(locale: english) == nil)
        #expect(model.expression == "1÷0")
        #expect(model.history.isEmpty)
        var empty = CalculatorModel()
        #expect(empty.equals(locale: english) == nil)
    }

    @Test
    func negativeResultsStayUsable() {
        var model = typed("2−5")
        #expect(model.equals(locale: english) == "-3")
        #expect(model.expression == "−3")
        model.press("×")
        model.press("2")
        #expect(model.preview(locale: english) == .value("-6"))
    }

    @Test
    func clearAndDeleteAndTheHistoryLimit() {
        var model = typed("12")
        model.deleteLast()
        #expect(model.expression == "1")
        model.clear()
        #expect(model.expression == "")
        for number in 0 ..< CalculatorModel.historyLimit + 5 {
            model.press(Character(String(number % 10)))
            model.equals(locale: english)
        }
        #expect(model.history.count == CalculatorModel.historyLimit)
    }
}

struct EmojiTests {
    @Test
    func thePlatformListHasTheCommonEmojiWithNames() {
        let all = EmojiCatalog.all
        #expect(all.count > 800)
        #expect(all.contains(EmojiEntry(character: "😀", name: "grinning face")))
        #expect(all.contains { $0.character == "🚀" })
        #expect(all.contains { $0.character == "❤️" })
        #expect(!all.contains { $0.character == "A" || $0.character == "1" })
        #expect(!all.contains { $0.name.contains("skin tone") || $0.name.hasPrefix("regional indicator") })
    }

    @Test
    func searchMatchesEveryWordAndRanksPrefixesFirst() {
        let all = EmojiCatalog.all
        let faces = EmojiCatalog.search("grinning face", in: all, limit: 40)
        #expect(faces.first?.character == "😀")
        #expect(faces.allSatisfy { $0.name.contains("grinning") && $0.name.contains("face") })
        #expect(EmojiCatalog.search("ROCKET", in: all).contains { $0.character == "🚀" })
        #expect(EmojiCatalog.search("", in: all).isEmpty)
        #expect(EmojiCatalog.search("   ", in: all).isEmpty)
        #expect(EmojiCatalog.search("zzzzqq", in: all).isEmpty)
        #expect(EmojiCatalog.search("face", in: all, limit: 5).count == 5)
        let sample = [EmojiEntry(character: "a", name: "big smile"), EmojiEntry(character: "b", name: "smile")]
        #expect(EmojiCatalog.search("smile", in: sample).map(\.character) == ["b", "a"])
    }

    @Test
    func recentStartsWithSuggestionsThenFollowsUse() {
        #expect(EmojiCatalog.recent(options: [:]) == EmojiCatalog.defaultRecent)
        #expect(EmojiCatalog.defaultRecent.count == EmojiCatalog.recentLimit)
        var options = EmojiCatalog.pushed("🦊", options: [:])
        #expect(EmojiCatalog.recent(options: options) == ["🦊"])
        options = EmojiCatalog.pushed("🍕", options: options)
        options = EmojiCatalog.pushed("🦊", options: options)
        #expect(EmojiCatalog.recent(options: options) == ["🦊", "🍕"])
        for emoji in EmojiCatalog.all.prefix(30) {
            options = EmojiCatalog.pushed(emoji.character, options: options)
        }
        #expect(EmojiCatalog.recent(options: options).count == EmojiCatalog.recentLimit)
        #expect(EmojiCatalog.pushed("🦊", options: ["other": "x"])["other"] == "x")
    }
}

struct DictionaryCardTests {
    private let raw = "serendipity | ˌsɛr(ə)nˈdɪpɪti | noun [mass noun] the occurrence of events by chance in a " +
        "happy or beneficial way: a fortunate stroke of serendipity. ORIGIN coined by Walpole."

    @Test
    func aFoundWordGivesHeadwordPronunciationPartAndMeaning() {
        let result = DictionaryCardLookup.look(up: "  serendipity ", read: { _ in raw })
        guard case let .found(entry) = result else {
            Issue.record("expected an entry")
            return
        }
        #expect(entry.headword == "serendipity")
        #expect(entry.pronunciation == "ˌsɛr(ə)nˈdɪpɪti")
        #expect(entry.partOfSpeech == "noun")
        #expect(entry.text == "the occurrence of events by chance in a happy or beneficial way")
    }

    @Test
    func emptyAndUnknownAndTooLongWords() {
        #expect(DictionaryCardLookup.look(up: "  ", read: { _ in raw }) == .empty)
        #expect(DictionaryCardLookup.look(up: "qzxv", read: { _ in nil }) == .notFound("qzxv"))
        let long = String(repeating: "a", count: DictionaryCardLookup.maxWordLength + 1)
        #expect(DictionaryCardLookup.look(up: long, read: { _ in raw }) == .notFound(long))
        #expect(DictionaryCardLookup.look(up: "x", read: { _ in "x | y |" }) == .notFound("x"))
    }

    @Test
    func theLinkOpensTheWordInTheDictionaryApp() {
        #expect(DictionaryCardLookup.openURL(for: "serendipity")?.absoluteString == "dict://serendipity")
        #expect(DictionaryCardLookup.openURL(for: " two words/x ")?.absoluteString == "dict://two%20words%2Fx")
    }
}

struct ConverterTests {
    private func close(_ value: Double?, _ expected: Double) -> Bool {
        guard let value else { return false }
        return abs(value - expected) < 1e-6
    }

    @Test
    func unitsConvertThroughMeasurements() {
        #expect(close(UnitConverter.convert(12, from: "c", to: "f"), 53.6))
        #expect(close(UnitConverter.convert(0, from: "c", to: "k"), 273.15))
        #expect(close(UnitConverter.convert(1, from: "km", to: "mi"), 0.621371192))
        #expect(close(UnitConverter.convert(12, from: "in", to: "ft"), 1))
        #expect(abs((UnitConverter.convert(1, from: "kg", to: "lb") ?? 0) - 2.20462) < 1e-3)
        #expect(close(UnitConverter.convert(16, from: "oz", to: "lb"), 1))
        #expect(UnitConverter.convert(1, from: "kg", to: "m") == nil)
        #expect(UnitConverter.convert(1, from: "kg", to: "zz") == nil)
    }

    @Test
    func everyCategoryUnitIsKnown() {
        for category in ConverterCategory.allCases where category != .currency {
            for id in category.unitIDs {
                #expect(UnitConverter.convert(1, from: id, to: category.unitIDs[0]) != nil)
                #expect(UnitConverter.symbol(id) != "")
            }
            #expect(category.unitIDs.contains(category.defaultPair.from))
            #expect(category.unitIDs.contains(category.defaultPair.to))
        }
        #expect(UnitConverter.symbol("c") == "°C")
        #expect(UnitConverter.symbol("USD") == "USD")
    }

    @Test
    func typedNumbersAndTheirDisplay() {
        #expect(UnitConverter.parse("12") == 12)
        #expect(UnitConverter.parse("1,5") == 1.5)
        #expect(UnitConverter.parse(" 1 000 ") == 1000)
        #expect(UnitConverter.parse("-4.5") == -4.5)
        #expect(UnitConverter.parse("") == nil)
        #expect(UnitConverter.parse("abc") == nil)
        #expect(UnitConverter.parse("1e5") == nil)
        #expect(UnitConverter.parse(String(repeating: "9", count: 30)) == nil)
        #expect(UnitConverter.format(53.6, locale: Locale(identifier: "en_US")) == "53.6")
        #expect(UnitConverter.format(53.6, locale: Locale(identifier: "ru_RU")) == "53,6")
        #expect(UnitConverter.format(12, locale: Locale(identifier: "en_US")) == "12")
        #expect(UnitConverter.format(1.0 / 3, locale: Locale(identifier: "en_US")) == "0.3333")
    }

    private func quote(_ base: String, _ quote: String, _ value: Double, source: RateSource = .cbr) -> RateQuote {
        RateQuote(
            pair: RatePair(base: base, quote: quote),
            source: source,
            value: value,
            change: value * 0.003,
            history: [],
            date: Date(timeIntervalSince1970: 0)
        )
    }

    @Test
    func currenciesUseDirectInverseAndChainedRates() {
        let quotes = [quote("USD", "RUB", 80), quote("EUR", "RUB", 100), quote("BTC", "USD", 50000, source: .coinGecko)]
        #expect(CurrencyRates.rate(from: "USD", to: "RUB", quotes: quotes) == 80)
        #expect(CurrencyRates.rate(from: "RUB", to: "USD", quotes: quotes) == 0.0125)
        #expect(close(CurrencyRates.rate(from: "USD", to: "EUR", quotes: quotes), 0.8))
        #expect(close(CurrencyRates.rate(from: "BTC", to: "EUR", quotes: quotes), 40000))
        #expect(CurrencyRates.rate(from: "USD", to: "USD", quotes: []) == 1)
        #expect(CurrencyRates.rate(from: "USD", to: "JPY", quotes: quotes) == nil)
        #expect(CurrencyRates.rate(from: "USD", to: "RUB", quotes: []) == nil)
        #expect(CurrencyRates.codes(quotes) == ["USD", "RUB", "EUR", "BTC"])
        #expect(close(
            UnitConverter.convert(10, from: "USD", to: "RUB", category: .currency, quotes: quotes),
            800
        ))
        #expect(UnitConverter.convert(10, from: "c", to: "f", category: .currency, quotes: quotes) == nil)
        let zero = [quote("USD", "RUB", 0)]
        #expect(CurrencyRates.rate(from: "USD", to: "RUB", quotes: zero) == nil)
    }

    @Test
    func theFooterNamesTheQuoteAndWhoPublishedIt() {
        let quotes = [quote("USD", "RUB", 81.42), quote("EUR", "USD", 1.1, source: .frankfurter)]
        let english = Locale(identifier: "en_US")
        #expect(CurrencyRates.line(for: quotes[0], locale: english) == "USD/RUB 81.42 ▲0.3%")
        var down = quotes[0]
        down.change = -0.5
        #expect(CurrencyRates.line(for: down, locale: english).contains("▼"))
        #expect(CurrencyRates.footerQuote(from: "USD", to: "EUR", quotes: quotes)?.pair.id == "EUR/USD")
        #expect(CurrencyRates.footerQuote(from: "c", to: "f", quotes: quotes)?.pair.id == "USD/RUB")
        #expect(CurrencyRates.footerQuote(from: "c", to: "f", quotes: []) == nil)
        #expect(CurrencyRates.sources(quotes) == "CBR / ECB")
        #expect(CurrencyRates.sources([]) == "")
    }

    @Test
    func theSelectionIsKeptAsOptionsAndRepairedWhenWrong() {
        var selection = ConverterSelection()
        #expect(selection.category == .temperature)
        selection = selection.choosing(.length)
        selection.target = "m"
        var options: [String: String] = [:]
        selection.write(to: &options)
        #expect(options == ["converter.category": "length", "converter.to": "m"])
        #expect(ConverterSelection(options: options) == selection)
        #expect(ConverterSelection(options: ["converter.category": "length", "converter.from": "kg"]).from == "km")
        #expect(ConverterSelection(options: ["converter.category": "nope"]).category == .temperature)
        let currency = ConverterSelection(options: ["converter.category": "currency", "converter.to": "EUR"])
        #expect(currency.target == "EUR")
        #expect(currency.resolved(currencies: ["EUR", "GBP"]).from == "EUR")
        #expect(currency.resolved(currencies: ["GBP", "JPY"]).target == "JPY")
        #expect(currency.resolved(currencies: []) == currency)
        #expect(selection.resolved(currencies: ["GBP"]) == selection)
        let swapped = selection.swapped()
        #expect(swapped.from == "m" && swapped.target == "km")
        var reset = ConverterSelection()
        reset.write(to: &options)
        #expect(options.isEmpty)
    }
}
