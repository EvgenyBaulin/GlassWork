import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct NetworkWidgetSnapshotTests {
    private func snapshot(
        offline: Bool = false, bits: Bool = false, apps: [AppTraffic]? = nil
    ) -> WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.network = NetworkSample(
            download: offline ? 0 : 4_200_000,
            upload: offline ? 0 : 312_000,
            interfaces: offline ? [] : [NetworkSample.Interface(name: "en0", download: 4_200_000, upload: 312_000)],
            sessionReceived: 0,
            sessionSent: 0
        )
        var details = WidgetNetwork(
            interface: "en0", link: .wifi, localIP: "192.0.2.24", router: "192.0.2.1",
            today: NetworkDay(day: sampleNow, received: 3_100_000_000, sent: 420_000_000, peakDownload: 48_200_000),
            minute: WidgetRateHistory(
                download: samplePoints(count: 30, step: 2, base: 3_000_000, swing: 1_500_000),
                upload: samplePoints(count: 30, step: 2, base: 300_000, swing: 150_000, phase: 1)
            ),
            longer: WidgetRateHistory(
                download: samplePoints(count: 30, step: 10, base: 3_000_000, swing: 1_500_000),
                upload: samplePoints(count: 30, step: 10, base: 300_000, swing: 150_000, phase: 1)
            )
        )
        details.usesBits = bits ? true : nil
        details.apps = apps
        snapshot.networkDetails = details
        return snapshot
    }

    @Test(arguments: WidgetSize.allCases, [true, false])
    func connected(size: WidgetSize, dark: Bool) {
        widgetSnapshot(
            WidgetFace(kind: .network, size: size, snapshot: snapshot(), now: sampleNow),
            size: size,
            dark: dark,
            named: "network-\(size.rawValue)-\(dark ? "dark" : "light")"
        )
    }

    @Test(arguments: WidgetSize.allCases, [true, false])
    func offline(size: WidgetSize, dark: Bool) {
        widgetSnapshot(
            WidgetFace(kind: .network, size: size, snapshot: snapshot(offline: true), now: sampleNow),
            size: size,
            dark: dark,
            named: "network-offline-\(size.rawValue)-\(dark ? "dark" : "light")"
        )
    }

    /// The design's three apps: Safari, Music and Slack at 2.8 MB/s, 1.1 MB/s and 240 KB/s of 4.2 MB/s.
    private static let designApps = [
        AppTraffic(name: "Safari", rate: 2_800_000, share: 2.8 / 4.2),
        AppTraffic(name: "Music", rate: 1_100_000, share: 1.1 / 4.2),
        AppTraffic(name: "Slack", rate: 240_000, share: 0.24 / 4.2),
    ]

    @Test(arguments: [true, false])
    func appsUsingTheNetwork(dark: Bool) {
        widgetSnapshot(
            WidgetFace(
                kind: .network, size: .extraLarge, snapshot: snapshot(apps: Self.designApps), now: sampleNow
            ),
            size: .extraLarge,
            dark: dark,
            named: "network-apps-extraLarge-\(dark ? "dark" : "light")"
        )
    }

    @Test
    func nothingUsesTheNetwork() {
        widgetSnapshot(
            WidgetFace(kind: .network, size: .extraLarge, snapshot: snapshot(apps: []), now: sampleNow),
            size: .extraLarge,
            dark: true,
            named: "network-apps-none-extraLarge-dark"
        )
    }

    @Test(arguments: [true, false])
    func graphHover(dark: Bool) {
        widgetSnapshot(
            NetworkWidget(size: .large, snapshot: snapshot(), chartHover: sampleNow.addingTimeInterval(-120))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading),
            size: .large,
            dark: dark,
            named: "network-hover-\(dark ? "dark" : "light")"
        )
    }

    @Test
    func bitsFollowSettings() {
        widgetSnapshot(
            WidgetFace(kind: .network, size: .medium, snapshot: snapshot(bits: true), now: sampleNow),
            size: .medium,
            dark: true,
            named: "network-bits-medium-dark"
        )
    }
}

@MainActor
struct NetworkWidgetBucketTests {
    private func points(_ values: [Double]) -> [History<Double>.Point] {
        values.enumerated().map { History<Double>.Point(
            date: Date(timeIntervalSince1970: Double($0.offset)),
            value: $0.element
        ) }
    }

    @Test
    func fewPointsStayAsTheyAre() {
        let few = points([1, 2, 3])
        #expect(NetworkWidget.bucketed(few, count: 5).map(\.value) == [1, 2, 3])
    }

    @Test
    func manyPointsAreAveragedIntoTheRequestedBars() {
        let bars = NetworkWidget.bucketed(points([1, 3, 5, 7, 9, 11]), count: 3)
        #expect(bars.map(\.value) == [2, 6, 10])
        #expect(bars.map(\.date.timeIntervalSince1970) == [0, 2.5, 5])
    }
}
