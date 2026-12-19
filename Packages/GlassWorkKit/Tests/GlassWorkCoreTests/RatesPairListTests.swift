@testable import GlassWorkCore
import Testing

struct RatesPairListTests {
    private let usdEur = RatePair(base: "USD", quote: "EUR")

    @Test func addingPutsThePairLast() {
        var settings = RatesSettings()
        let added = settings.add(usdEur)
        #expect(added)
        #expect(settings.pairs.last == usdEur)
    }

    @Test func aPairOnTheListIsNotAddedTwice() {
        var settings = RatesSettings()
        let added = settings.add(RatesSettings.defaultPairs[0])
        #expect(!added)
        #expect(settings.pairs.count == RatesSettings.defaultPairs.count)
    }

    @Test func aPairNoServiceKnowsIsRefused() {
        var settings = RatesSettings()
        let jpy = settings.add(RatePair(base: "BTC", quote: "JPY"))
        #expect(!jpy)
        let same = settings.add(RatePair(base: "USD", quote: "USD"))
        #expect(!same)
        #expect(settings.pairs == RatesSettings.defaultPairs)
    }

    @Test func removingTheBarPairFallsBackToTheFirst() {
        var settings = RatesSettings()
        let second = settings.pairs[1]
        settings.barPair = second
        settings.remove(second)
        #expect(settings.barPair == nil)
        #expect(settings.shownPair == settings.pairs.first)
        #expect(!settings.pairs.contains(second))
    }

    @Test func movingSwapsNeighboursAndStopsAtTheEnds() {
        var settings = RatesSettings()
        let first = settings.pairs[0]
        let last = settings.pairs[settings.pairs.count - 1]
        settings.move(first, by: -1)
        settings.move(last, by: 1)
        #expect(settings.pairs == RatesSettings.defaultPairs)
        settings.move(first, by: 1)
        #expect(settings.pairs[1] == first)
        #expect(settings.pairs[0] == RatesSettings.defaultPairs[1])
    }

    @Test func everyCurrencyOnOfferWorksInSomePair() {
        for currency in RateSource.currencies {
            let hasPair = RateSource.currencies.contains {
                RateSource.route(RatePair(base: currency, quote: $0)) != nil
                    || RateSource.route(RatePair(base: $0, quote: currency)) != nil
            }
            #expect(hasPair, "\(currency)")
        }
    }

    @Test func eachSourceHasItsRefreshInterval() {
        #expect(RateSource.cbr.refreshInterval == 3600)
        #expect(RateSource.coinGecko.refreshInterval == 900)
        #expect(RateSource.frankfurter.refreshInterval > 0)
    }
}
