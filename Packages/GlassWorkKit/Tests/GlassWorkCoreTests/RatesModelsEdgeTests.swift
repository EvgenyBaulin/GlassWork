import Foundation
@testable import GlassWorkCore
import Testing

struct RatesModelsEdgeTests {
    private func quote(_ value: Double, pair: RatePair = RatePair(base: "EUR", quote: "USD")) -> RateQuote {
        RateQuote(
            pair: pair,
            source: .frankfurter,
            value: value,
            change: 0,
            history: [],
            date: Date(timeIntervalSince1970: 0)
        )
    }

    @Test func deduplicationKeepsFirstValuesAndOriginalOrder() {
        let first = quote(1)
        let second = quote(2, pair: RatePair(base: "GBP", quote: "USD"))
        #expect(RatesSnapshot.unique([]).isEmpty)
        #expect(RatesSnapshot.unique([first, second]) == [first, second])
        #expect(RatesSnapshot.unique([first, second, quote(99), second]) == [first, second])
    }

    @Test func duplicateIdentitySkipsMalformedPayloadButNewIdentityDoesNot() throws {
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(quote(1)))
        let duplicate: [String: Any] = ["pair": ["base": "EUR", "quote": "USD"], "value": "bad"]
        let data = try JSONSerialization.data(withJSONObject: ["quotes": [encoded, duplicate]])
        #expect(try JSONDecoder().decode(RatesSnapshot.self, from: data).quotes == [quote(1)])
        let newPair: [String: Any] = ["pair": ["base": "GBP", "quote": "USD"], "value": "bad"]
        let malformed = try JSONSerialization.data(withJSONObject: ["quotes": [encoded, newPair]])
        #expect(throws: (any Error).self) { try JSONDecoder().decode(RatesSnapshot.self, from: malformed) }
    }

    @Test func dayChangeToleranceIsInclusiveAndZeroPreviousValuesHaveNoChange() {
        var value = quote(4)
        value.history = [
            RatePoint(date: Date(timeIntervalSince1970: 82800), value: 4),
            RatePoint(date: Date(timeIntervalSince1970: 0), value: 2),
        ]
        let changes = value.dayChanges
        #expect(changes.first?.value.isNaN == true)
        #expect(changes.last?.value == 1)
        value.history[0].date = Date(timeIntervalSince1970: 82799)
        #expect(value.dayChanges.allSatisfy { $0.value.isNaN })
        value.history[0].date = Date(timeIntervalSince1970: 82800)
        value.history[1].value = 0
        #expect(value.dayChanges.allSatisfy { $0.value.isNaN })
    }

    @Test func rateDigitsAndSignsAreExplicitlyLocalized() {
        let english = Locale(identifier: "en_US")
        let german = Locale(identifier: "de_DE")
        #expect(Format.exchangeRate(9, locale: english) == "9.0000")
        #expect(Format.exchangeRate(10, locale: english) == "10.00")
        #expect(Format.exchangeRate(1000, locale: english) == "1,000")
        #expect(Format.exchangeRate(1e12, locale: english) == "1,000,000,000,000")
        #expect(Format.exchangeRateChange(-0.5, of: 12, locale: german) == "0,50")
        #expect(Format.exchangeRate(12, digits: 4, locale: german) == "12,0000")
        #expect(Format.signedPercent(-0.125, locale: german) == "−12,5%")
        #expect(Format.signedPercent(-0.0, locale: english) == "+0.0%")
    }
}
