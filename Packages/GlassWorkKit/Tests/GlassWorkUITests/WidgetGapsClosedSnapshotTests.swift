import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// Accessory batteries, passed countdowns, world clock cities, clock progress and stale data.
/// Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct WidgetGapsClosedSnapshotTests {
    private func render(
        _ kind: WidgetKind, _ snapshot: WidgetSnapshot, name: String, sizes: [WidgetSize],
        stale: Bool = false, testName: String = #function
    ) {
        for size in sizes {
            for dark in [true, false] {
                let face = WidgetFace(kind: kind, size: size, snapshot: snapshot, now: sampleNow.addingTimeInterval(32))
                let written = stale ? sampleNow.addingTimeInterval(-7200) : sampleNow
                let view = face.staleSnapshot(from: written, at: sampleNow, size: size)
                widgetSnapshot(
                    view, size: size, dark: dark,
                    named: "\(name)-\(size.rawValue)-\(dark ? "dark" : "light")", testName: testName
                )
            }
        }
    }

    private var cities: WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.everyday.cities = [
            WorldCity(name: "New York", timeZone: "America/New_York"),
            WorldCity(name: "London", timeZone: "Europe/London"),
            WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
            WorldCity(name: "Berlin", timeZone: "Europe/Berlin"),
            WorldCity(name: "Dubai", timeZone: "Asia/Dubai"),
            WorldCity(name: "Sydney", timeZone: "Australia/Sydney"),
        ]
        return snapshot
    }

    @Test func accessoriesOnADesktopMac() {
        render(.battery, DataSamples.devices, name: "battery-desktop", sizes: WidgetSize.allCases)
    }

    @Test func countdownAfterTheDate() {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.everyday.dates = [ImportantDate(title: "Halloween", date: sampleNow.addingTimeInterval(-2 * 86400))]
        render(.countdown, snapshot, name: "countdown-passed", sizes: [.small])
    }

    @Test func digitalClockWithCities() {
        render(.digitalClock, cities, name: "digital-cities", sizes: WidgetSize.allCases)
    }

    @Test func modularClockWithEveryPeriod() {
        render(.modularClock, WidgetSnapshot(date: sampleNow), name: "modular", sizes: [.large, .extraLarge])
    }

    @Test func placeholderBars() {
        for size in WidgetSize.allCases {
            for dark in [true, false] {
                widgetSnapshot(
                    WidgetPlaceholder(size: size).redacted(reason: .placeholder),
                    size: size, dark: dark, named: "placeholder-\(size.rawValue)-\(dark ? "dark" : "light")"
                )
            }
        }
    }

    @Test func passedCountdownOnLargerSizes() {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.everyday.dates = [ImportantDate(title: "Halloween", date: sampleNow.addingTimeInterval(-2 * 86400))]
        render(.countdown, snapshot, name: "countdown-passed", sizes: [.medium])
    }

    @Test func staleData() {
        render(.endpoints, WidgetSnapshot(date: sampleNow), name: "stale", sizes: [.small, .medium], stale: true)
    }
}
