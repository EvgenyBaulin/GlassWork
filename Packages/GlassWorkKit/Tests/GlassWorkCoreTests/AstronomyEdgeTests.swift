import Foundation
@testable import GlassWorkCore
import Testing

struct AstronomyEdgeTests {
    private let reference = Date(timeIntervalSince1970: 947_182_440)
    private let cycle = 29.530588853 * 86400

    @Test func referenceNewMoonAndHalfCycleHaveExpectedIllumination() {
        #expect(Astronomy.moonAge(at: reference) == 0)
        #expect(Astronomy.moonPhase(at: reference) == .new)
        #expect(Astronomy.moonIllumination(at: reference) == 0)
        let full = reference.addingTimeInterval(cycle / 2)
        #expect(abs(Astronomy.moonAge(at: full) - 0.5) < 1e-10)
        #expect(Astronomy.moonPhase(at: full) == .full)
        #expect(abs(Astronomy.moonIllumination(at: full) - 1) < 1e-10)
    }

    @Test func datesBeforeReferenceWrapIntoAPositiveCycle() {
        let previousQuarter = reference.addingTimeInterval(-cycle / 4)
        #expect(abs(Astronomy.moonAge(at: previousQuarter) - 0.75) < 1e-10)
        #expect(Astronomy.moonPhase(at: previousQuarter) == .lastQuarter)
        for offset in [-1e12, -1.0, 0, 1, 1e12] {
            let date = reference.addingTimeInterval(offset)
            #expect((0 ..< 1).contains(Astronomy.moonAge(at: date)))
            #expect((0 ... 1).contains(Astronomy.moonIllumination(at: date)))
        }
    }

    @Test func polarDayAndNightHaveNoEvents() throws {
        let formatter = ISO8601DateFormatter()
        for text in ["2026-06-21T12:00:00Z", "2026-12-21T12:00:00Z"] {
            let date = try #require(formatter.date(from: text))
            let times = Astronomy.sunTimes(on: date, latitude: 90, longitude: 0)
            #expect(times.sunrise == nil && times.sunset == nil && times.daylight == nil)
            for shows in SunShows.allCases {
                #expect(Astronomy.nextEvent(shows, after: date, latitude: 90, longitude: 0) == nil)
            }
        }
    }

    @Test func eventAtTheCutoffIsExcluded() throws {
        let date = try #require(ISO8601DateFormatter().date(from: "2026-03-20T12:00:00Z"))
        let times = Astronomy.sunTimes(on: date, latitude: 0, longitude: 0)
        let sunrise = try #require(times.sunrise)
        let sunset = try #require(times.sunset)
        let next = try #require(Astronomy.nextEvent(.next, after: sunrise, latitude: 0, longitude: 0))
        #expect(next.event == .sunset)
        #expect(abs(next.date.timeIntervalSince(sunset)) < 1)
        let tomorrow = try #require(Astronomy.nextEvent(.sunrise, after: sunrise, latitude: 0, longitude: 0))
        #expect(tomorrow.date > sunrise.addingTimeInterval(23 * 3600))
        #expect(SunTimes(sunrise: sunrise, sunset: nil).daylight == nil)
    }
}
