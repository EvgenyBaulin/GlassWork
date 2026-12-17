import AppKit
import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The Shortcuts, Calculator, Emoji, Dictionary and Converter widgets of the Dock: tiles and cards, in both themes.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockToolsSnapshotTests {
    private let english = Locale(identifier: "en_US")
    private let names = ["Start focus", "Resize images", "Join next call", "Clean Downloads", "Toggle VPN", "Log water"]

    private func tile(_ module: ModuleID) -> some View {
        WidgetTile(module: module, size: 56, monitor: SystemMonitor(), animates: false, click: {}, hold: {})
            .padding(8)
    }

    @Test(arguments: [ModuleID.shortcuts, .calculator, .emoji, .dictionary, .converter], [true, false])
    func tiles(module: ModuleID, dark: Bool) {
        assertPanel(tile(module), width: 72, height: 72, dark: dark, name: "dock-\(module.rawValue)-tile")
    }

    // MARK: Shortcuts

    @Test(arguments: [true, false])
    func shortcutsCard(dark: Bool) {
        let card = ShortcutsCard(state: .ready(names))
        assertPanel(card, width: 320, height: 216, dark: dark, name: "dock-shortcuts-card")
    }

    @Test(arguments: [true, false])
    func shortcutsCardRunningAndMany(dark: Bool) {
        let many = names + ["Make a PDF", "Send ETA"]
        let card = ShortcutsCard(state: .ready(many), running: "Resize images")
        assertPanel(card, width: 320, height: 216, dark: dark, name: "dock-shortcuts-card-running")
    }

    @Test(arguments: [true, false])
    func shortcutsCardFailed(dark: Bool) {
        let card = ShortcutsCard(state: .ready(names), note: .failed("Toggle VPN"))
        assertPanel(card, width: 320, height: 216, dark: dark, name: "dock-shortcuts-card-failed")
    }

    @Test(arguments: [true, false])
    func shortcutsCardNone(dark: Bool) {
        assertPanel(ShortcutsCard(state: .none), width: 320, height: 216, dark: dark, name: "dock-shortcuts-card-none")
    }

    @Test(arguments: [true, false])
    func shortcutsCardUnavailable(dark: Bool) {
        let card = ShortcutsCard(state: .unavailable)
        assertPanel(card, width: 320, height: 216, dark: dark, name: "dock-shortcuts-card-unavailable")
    }

    @Test(arguments: [true, false])
    func shortcutsCardLoading(dark: Bool) {
        let card = ShortcutsCard(state: .loading)
        assertPanel(card, width: 320, height: 216, dark: dark, name: "dock-shortcuts-card-loading")
    }

    // MARK: Calculator

    private func calculator(_ typed: String, equals: Bool = false) -> CalculatorModel {
        var model = CalculatorModel()
        typed.forEach { model.press($0) }
        if equals { model.equals(locale: english) }
        return model
    }

    @Test(arguments: [true, false])
    func calculatorCard(dark: Bool) {
        let card = CalculatorCard(model: calculator("128×3"), locale: english)
        assertPanel(card, width: 320, height: 366, dark: dark, name: "dock-calculator-card")
    }

    @Test(arguments: [true, false])
    func calculatorCardEmptyAndCopied(dark: Bool) {
        let card = CalculatorCard(model: calculator("12.5×4", equals: true), copied: true, locale: english)
        assertPanel(card, width: 320, height: 366, dark: dark, name: "dock-calculator-card-copied")
        let empty = CalculatorCard(model: CalculatorModel(), locale: english)
        assertPanel(empty, width: 320, height: 366, dark: dark, name: "dock-calculator-card-empty")
    }

    @Test(arguments: [true, false])
    func calculatorCardMistake(dark: Bool) {
        let card = CalculatorCard(model: calculator("5÷0"), locale: english)
        assertPanel(card, width: 320, height: 366, dark: dark, name: "dock-calculator-card-error")
    }

    // MARK: Emoji

    @Test(arguments: [true, false])
    func emojiCard(dark: Bool) {
        let card = EmojiCard(query: .constant(""), recent: EmojiCatalog.defaultRecent, results: [])
        assertPanel(card, width: 320, height: 226, dark: dark, name: "dock-emoji-card")
    }

    @Test(arguments: [true, false])
    func emojiCardSearch(dark: Bool) {
        let results = EmojiCatalog.search("face", limit: 16)
        let card = EmojiCard(query: .constant("face"), recent: [], results: results)
        assertPanel(card, width: 320, height: 226, dark: dark, name: "dock-emoji-card-search")
    }

    @Test(arguments: [true, false])
    func emojiCardNothingFoundAndCopied(dark: Bool) {
        let none = EmojiCard(query: .constant("zzzz"), recent: [], results: [])
        assertPanel(none, width: 320, height: 226, dark: dark, name: "dock-emoji-card-none")
        let copied = EmojiCard(query: .constant(""), recent: ["🦊", "🍕"], results: [], copied: true)
        assertPanel(copied, width: 320, height: 226, dark: dark, name: "dock-emoji-card-copied")
    }

    // MARK: Dictionary

    private var serendipity: DictionaryCardResult {
        .found(DictionaryCardEntry(
            headword: "serendipity",
            pronunciation: "ˌser.ənˈdɪp.ə.ti",
            partOfSpeech: "noun",
            text: "The occurrence of events by chance in a happy or beneficial way."
        ))
    }

    @Test(arguments: [true, false])
    func dictionaryCard(dark: Bool) {
        let card = DictionaryCard(word: .constant("serendipity"), result: serendipity)
        assertPanel(card, width: 320, height: 206, dark: dark, name: "dock-dictionary-card")
    }

    @Test(arguments: [true, false])
    func dictionaryCardEmptyAndMissing(dark: Bool) {
        let empty = DictionaryCard(word: .constant(""), result: .empty)
        assertPanel(empty, width: 320, height: 206, dark: dark, name: "dock-dictionary-card-empty")
        let missing = DictionaryCard(word: .constant("qzxvw"), result: .notFound("qzxvw"))
        assertPanel(missing, width: 320, height: 206, dark: dark, name: "dock-dictionary-card-missing")
    }

    // MARK: Converter

    private func quote(_ base: String, _ quote: String, _ value: Double, _ source: RateSource) -> RateQuote {
        RateQuote(
            pair: RatePair(base: base, quote: quote),
            source: source,
            value: value,
            change: value * 0.003 / 1.003,
            history: [],
            date: Date(timeIntervalSince1970: 0)
        )
    }

    private var rates: [RateQuote] {
        [quote("USD", "RUB", 81.42, .cbr), quote("EUR", "USD", 1.09, .frankfurter)]
    }

    private func converter(
        _ selection: ConverterSelection,
        input: String,
        quotes: [RateQuote]
    ) -> ConverterCard {
        ConverterCard(
            selection: selection,
            input: .constant(input),
            quotes: quotes,
            updatedAt: Date(timeIntervalSince1970: 9 * 3600),
            locale: Locale(identifier: "en_GB"),
            timeZone: TimeZone(identifier: "UTC") ?? .gmt
        )
    }

    @Test(arguments: [true, false])
    func converterCard(dark: Bool) {
        let card = converter(ConverterSelection(), input: "12", quotes: rates)
        assertPanel(card, width: 320, height: 216, dark: dark, name: "dock-converter-card")
    }

    @Test(arguments: [true, false])
    func converterCardCurrency(dark: Bool) {
        let selection = ConverterSelection().choosing(.currency)
        let card = converter(selection, input: "100", quotes: rates)
        assertPanel(card, width: 320, height: 216, dark: dark, name: "dock-converter-card-currency")
    }

    @Test(arguments: [true, false])
    func converterCardWithoutRates(dark: Bool) {
        let length = ConverterSelection().choosing(.length)
        assertPanel(
            converter(length, input: "5", quotes: []), width: 320, height: 216, dark: dark,
            name: "dock-converter-card-length"
        )
        let currency = ConverterSelection().choosing(.currency)
        assertPanel(
            converter(currency, input: "5", quotes: []), width: 320, height: 216, dark: dark,
            name: "dock-converter-card-norates"
        )
    }
}
