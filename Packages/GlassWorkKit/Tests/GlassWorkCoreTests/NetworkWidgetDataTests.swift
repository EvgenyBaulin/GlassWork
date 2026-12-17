import Foundation
@testable import GlassWorkCore
import Testing

struct NetworkWidgetDataTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let morning = Date(timeIntervalSince1970: 1_793_700_000)

    private func sample(received: UInt64, sent: UInt64, download: Double = 0) -> NetworkSample {
        NetworkSample(
            download: download, upload: 0, interfaces: [], sessionReceived: received, sessionSent: sent
        )
    }

    @Test
    func dayAddsWhatIsNewSinceThePreviousReading() {
        var day = NetworkDay()
        day.record(sample(received: 1000, sent: 100, download: 500), previous: (0, 0), at: morning, calendar: calendar)
        day.record(
            sample(received: 5000, sent: 300, download: 200), previous: (1000, 100),
            at: morning.addingTimeInterval(60), calendar: calendar
        )
        #expect(day.received == 5000)
        #expect(day.sent == 300)
        #expect(day.peakDownload == 500)
    }

    @Test
    func dayStartsOverAtMidnight() {
        var day = NetworkDay()
        day.record(sample(received: 9000, sent: 900, download: 800), previous: (0, 0), at: morning, calendar: calendar)
        let next = calendar.startOfDay(for: morning).addingTimeInterval(86400 + 60)
        day.record(sample(received: 9500, sent: 950, download: 50), previous: (9000, 900), at: next, calendar: calendar)
        #expect(day.received == 500)
        #expect(day.sent == 50)
        #expect(day.peakDownload == 50)
        #expect(day.day == calendar.startOfDay(for: next))
    }

    @Test
    func aRestartedCounterAddsNothingNegative() {
        var day = NetworkDay()
        day.record(sample(received: 4000, sent: 400), previous: (0, 0), at: morning, calendar: calendar)
        day.record(
            sample(received: 10, sent: 1), previous: (4000, 400), at: morning.addingTimeInterval(2), calendar: calendar
        )
        #expect(day.received == 4000)
        #expect(day.sent == 400)
    }

    @Test
    func detailsSurviveTheSnapshotFile() throws {
        var snapshot = WidgetSnapshot(date: morning)
        snapshot.networkDetails = WidgetNetwork(
            interface: "en0", link: .wifi, localIP: "192.0.2.24", router: "192.0.2.1",
            today: NetworkDay(day: morning, received: 1, sent: 2, peakDownload: 3)
        )
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: data).networkDetails == snapshot.networkDetails)
    }

    @Test
    func anEarlierSnapshotHasNoDetails() throws {
        let data = try JSONEncoder().encode(WidgetSnapshot(date: morning))
        #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: data).networkDetails == nil)
    }

    @Test
    func speedSplitsIntoNumberAndUnit() {
        #expect(Format.rateParts(4_200_000).value == "4.2")
        #expect(Format.rateParts(4_200_000).unit == "MB/s")
        #expect(Format.rateParts(312_000).value == "312")
        #expect(Format.rateParts(312_000).unit == "KB/s")
        #expect(Format.rateParts(4_200_000, bits: true).value == "33.6")
        #expect(Format.rateParts(4_200_000, bits: true).unit == "Mbit/s")
    }

    private func temporaryLog() -> NetworkDayLog {
        NetworkDayLog(url: FileManager.default.temporaryDirectory.appending(path: "network-today-\(UUID()).json"))
    }

    @Test
    func aRestartOnTheSameDayKeepsTheCounters() {
        let log = temporaryLog()
        defer { try? FileManager.default.removeItem(at: log.url) }
        var day = NetworkDay()
        day.record(sample(received: 7000, sent: 700, download: 900), previous: (0, 0), at: morning, calendar: calendar)
        log.save(day)
        let later = morning.addingTimeInterval(3600)
        #expect(log.load(at: later, calendar: calendar) == day)
    }

    @Test
    func aRestartTheNextDayStartsEmpty() {
        let log = temporaryLog()
        defer { try? FileManager.default.removeItem(at: log.url) }
        var day = NetworkDay()
        day.record(sample(received: 7000, sent: 700), previous: (0, 0), at: morning, calendar: calendar)
        log.save(day)
        #expect(log.load(at: morning.addingTimeInterval(86400), calendar: calendar) == NetworkDay())
    }

    @Test
    func aMissingOrBrokenFileStartsEmpty() throws {
        let log = temporaryLog()
        defer { try? FileManager.default.removeItem(at: log.url) }
        #expect(log.load(at: morning, calendar: calendar) == NetworkDay())
        try Data("not json".utf8).write(to: log.url)
        #expect(log.load(at: morning, calendar: calendar) == NetworkDay())
    }

    @Test
    func aClockMovedBackKeepsCountingIntoTheDayAlreadyBegun() {
        var day = NetworkDay()
        let nextDay = calendar.startOfDay(for: morning).addingTimeInterval(86400 + 60)
        day.record(sample(received: 1000, sent: 100, download: 10), previous: (0, 0), at: nextDay, calendar: calendar)
        day.record(
            sample(received: 1500, sent: 150, download: 20),
            previous: (1000, 100),
            at: morning,
            calendar: calendar
        )
        #expect(day.received == 1500)
        #expect(day.day == calendar.startOfDay(for: nextDay))
        #expect(day.current(at: morning, calendar: calendar) == day)
    }
}
