import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct RatesStorageTests {
    private let pair = RatePair(base: "EUR", quote: "USD")
    private let date = Date(timeIntervalSince1970: 1_793_750_000)

    /// Encodes the legacy on-disk shape without the current model's uniqueness invariant.
    private struct LegacyRates: Codable {
        var quotes: [RateQuote]
        var cbrDays: [CBRDay] = []
        var updatedAt: Date
        var isStale: Bool? = false
    }

    private func quote(_ value: Double) -> RateQuote {
        RateQuote(
            pair: pair, source: .frankfurter, value: value, change: 0.1,
            history: (0 ..< 8).map { RatePoint(date: date.addingTimeInterval(Double($0)), value: value) },
            date: date
        )
    }

    private func legacyData() throws -> Data {
        let legacy = LegacyRates(quotes: [quote(1.1)] + (0 ..< 20000).map { quote(Double($0)) }, updatedAt: date)
        return try JSONEncoder().encode(legacy)
    }

    @Test func legacySnapshotDropsDuplicateHistoriesAndKeepsTheDisplayedQuote() throws {
        let data = try legacyData()
        let saved = try JSONDecoder().decode(RatesSnapshot.self, from: data)
        #expect(saved.quotes == [quote(1.1)])
        #expect(saved.updatedAt == date)
        #expect(saved.quotes.reduce(0) { $0 + $1.history.count } == 8)
    }

    @Test func widgetSnapshotsAlsoDropLegacyDuplicates() throws {
        let saved = try JSONDecoder().decode(WidgetRates.self, from: legacyData())
        #expect(saved.quotes == [quote(1.1)])
        #expect(saved.updatedAt == date)
        #expect(!saved.isStale)
    }

    @Test func validSnapshotsShareHistoryStorage() {
        let original = [quote(1.1)]
        let snapshot = RatesSnapshot(quotes: original)
        let widget = WidgetRates(quotes: snapshot.quotes)
        original.withUnsafeBufferPointer { first in
            widget.quotes.withUnsafeBufferPointer { second in
                #expect(first.baseAddress == second.baseAddress)
            }
        }
    }

    @Test func launchRepairsDiskEvenWhenAllServicesAreOffline() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let disk = SnapshotStore(directory: folder)
        let original = LegacyRates(quotes: (0 ..< 100).map { quote(Double($0)) }, updatedAt: date)
        try disk.write(original, for: RatesSnapshot.key)
        let store = RatesStore(fetcher: FakeFetcher { _ in throw URLError(.notConnectedToInternet) }, store: disk)
        #expect(store.snapshot.quotes == [quote(0)])
        #expect(disk.read(LegacyRates.self, for: RatesSnapshot.key)?.quotes.count == 1)
        await store.refresh(at: date)
        #expect(store.isStale)
        #expect(store.snapshot.quotes == [quote(0)])
        #expect(store.snapshot.updatedAt == date)
    }

    @Test func oneUpdateKeepsTheFirstDuplicateAndReplacesTheSavedQuote() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let disk = SnapshotStore(directory: folder)
        try disk.write(RatesSnapshot(quotes: [quote(1.0)], updatedAt: date), for: RatesSnapshot.key)
        let store = RatesStore(store: disk)
        let first = quote(1.2)
        var duplicate = quote(1.3)
        duplicate.history = []
        store.apply(
            [.frankfurter: .success(RateUpdate(quotes: [first, duplicate]))], pairs: [pair], at: date
        )
        #expect(store.snapshot.quotes == [first])
        #expect(disk.read(RatesSnapshot.self, for: RatesSnapshot.key)?.quotes == [first])
    }

    @Test func removedPairsAreReleasedWithoutWaitingForTheNetwork() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let disk = SnapshotStore(directory: folder)
        try disk.write(RatesSnapshot(quotes: [quote(1.1)], updatedAt: date), for: RatesSnapshot.key)
        let store = RatesStore(fetcher: FakeFetcher { _ in throw URLError(.notConnectedToInternet) }, store: disk)
        var settings = RatesSettings()
        settings.pairs = []
        store.apply(settings)
        #expect(store.snapshot.quotes.isEmpty)
    }
}
