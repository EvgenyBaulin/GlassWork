import AppKit
import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The GitHub, Endpoints, Simulators and Timestamp widgets of the Dock: their tiles and cards, in both themes.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockDeveloperSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_762_104_480)
    private let utc = TimeZone(identifier: "UTC")!

    private func tile(_ face: some View) -> some View {
        face.frame(width: 56, height: 56)
            .background(.black.opacity(0.28), in: .rect(cornerRadius: 56 / 4.5))
            .padding(8)
    }

    private func pull(_ number: Int, _ title: String, _ repository: String, hours: Double) -> PullRequestSummary {
        PullRequestSummary(
            title: title, repository: repository, number: number, url: "https://example.com/\(number)",
            updatedAt: now.addingTimeInterval(-hours * 3600)
        )
    }

    private var github: DockGitHubModel {
        let mine = PullRequestSummary(
            title: "Mine", repository: "owner/mine", number: 9, url: "https://example.com/9",
            updatedAt: now, checksPassed: 6, checksFailed: 1
        )
        let github = WidgetGitHub(
            requested: [
                pull(128, "Glass cards for widgets", "owner/pocket-api", hours: 2),
                pull(131, "Fix Dock auto-hide delay", "owner/glasswork", hours: 30),
            ],
            mine: [mine]
        )
        return DockGitHubModel(github: github, access: .ready)
    }

    private func bars(_ values: [Double?], down: Set<Int> = []) -> [EndpointStats.Bar] {
        values.enumerated().map { index, value in
            EndpointStats.Bar(milliseconds: value, isDown: down.contains(index), isSlow: false)
        }
    }

    private func endpoints(offline: Bool = false) -> DockEndpointsModel {
        let list = ["api.pocket.dev", "glasswork.app", "staging.pocket.dev"]
            .map { Endpoint(url: URL(string: "https://\($0)")!) }
        let fine = bars([100, 120, 100, 140, 120, 100, 160, 120])
        var stats: [UUID: EndpointStats] = [:]
        var checks: [UUID: [EndpointCheck]] = [:]
        for (index, endpoint) in list.enumerated() {
            var stat = EndpointStats()
            let isDown = index == 2
            stat.isUp = !isDown
            stat.since = now.addingTimeInterval(-3600)
            stat.bars = isDown ? bars([100, 120, 100, 140, 120, 100, nil, nil], down: [6, 7]) : fine
            stats[endpoint.id] = stat
            checks[endpoint.id] = [EndpointCheck(date: now, status: isDown ? 503 : 200, milliseconds: 100)]
        }
        return DockEndpointsModel(endpoints: list, stats: stats, checks: checks, isOffline: offline)
    }

    private var devices: [SimulatorDevice] {
        [
            SimulatorDevice(id: "1", name: "Phone Pro", runtime: "iOS 26.1", isBooted: true),
            SimulatorDevice(id: "2", name: "Tablet Air 13″", runtime: "iPadOS 26.1", isBooted: false),
            SimulatorDevice(id: "3", name: "Watch Series 11", runtime: "watchOS 26", isBooted: false),
        ]
    }

    @Test(arguments: [true, false])
    func tiles(dark: Bool) {
        assertPanel(
            tile(GitHubTileFace(model: github, size: 56)),
            width: 72,
            height: 72,
            dark: dark,
            name: "dock-github-tile"
        )
        assertPanel(
            tile(GitHubTileFace(model: DockGitHubModel(github: nil, access: .notInstalled), size: 56)),
            width: 72, height: 72, dark: dark, name: "dock-github-tile-error"
        )
        assertPanel(
            tile(EndpointsTileFace(model: endpoints(), size: 56)),
            width: 72,
            height: 72,
            dark: dark,
            name: "dock-endpoints-tile"
        )
        assertPanel(
            tile(EndpointsTileFace(model: endpoints(offline: true), size: 56)),
            width: 72, height: 72, dark: dark, name: "dock-endpoints-tile-offline"
        )
        assertPanel(
            tile(SimulatorsTileFace(state: .devices(devices), size: 56)),
            width: 72, height: 72, dark: dark, name: "dock-simulators-tile"
        )
        assertPanel(
            tile(SimulatorsTileFace(state: .toolsMissing, size: 56)),
            width: 72, height: 72, dark: dark, name: "dock-simulators-tile-error"
        )
        assertPanel(
            tile(TimestampTileFace(date: now, size: 56)),
            width: 72,
            height: 72,
            dark: dark,
            name: "dock-timestamp-tile"
        )
    }

    @Test(arguments: [true, false])
    func githubCards(dark: Bool) {
        assertPanel(GitHubCard(model: github, now: now), width: 320, height: 236, dark: dark, name: "dock-github-card")
        assertPanel(
            GitHubCard(model: DockGitHubModel(github: nil, access: .notInstalled)),
            width: 320, height: 190, dark: dark, name: "dock-github-card-missing"
        )
        assertPanel(
            GitHubCard(model: DockGitHubModel(github: nil, access: .notSignedIn), copied: true),
            width: 320, height: 190, dark: dark, name: "dock-github-card-signin"
        )
        assertPanel(
            GitHubCard(model: DockGitHubModel(github: WidgetGitHub(), access: .ready), now: now),
            width: 320, height: 192, dark: dark, name: "dock-github-card-empty"
        )
    }

    @Test(arguments: [true, false])
    func endpointsCards(dark: Bool) {
        assertPanel(
            EndpointsCard(model: endpoints(), now: now),
            width: 320,
            height: 236,
            dark: dark,
            name: "dock-endpoints-card"
        )
        assertPanel(
            EndpointsCard(model: endpoints(offline: true), now: now),
            width: 320, height: 200, dark: dark, name: "dock-endpoints-card-offline"
        )
        let none = DockEndpointsModel(endpoints: [], stats: [:], checks: [:], isOffline: false)
        assertPanel(EndpointsCard(model: none), width: 320, height: 160, dark: dark, name: "dock-endpoints-card-empty")
    }

    @Test(arguments: [true, false])
    func simulatorsCards(dark: Bool) {
        assertPanel(
            SimulatorsCard(state: .devices(devices)), width: 320, height: 206, dark: dark, name: "dock-simulators-card"
        )
        assertPanel(
            SimulatorsCard(state: .toolsMissing), width: 320, height: 190, dark: dark,
            name: "dock-simulators-card-missing"
        )
        assertPanel(
            SimulatorsCard(state: .devices([])),
            width: 320,
            height: 126,
            dark: dark,
            name: "dock-simulators-card-empty"
        )
        assertPanel(
            SimulatorsCard(state: .failed("CoreSimulatorService connection became invalid")),
            width: 320, height: 158, dark: dark, name: "dock-simulators-card-failed"
        )
    }

    @Test(arguments: [true, false])
    func timestampCards(dark: Bool) throws {
        let english = Locale(identifier: "en_GB")
        let moscow = try #require(TimeZone(identifier: "Europe/Moscow"))
        assertPanel(
            TimestampCard(text: .constant(""), date: now, timeZone: moscow, locale: english),
            width: 320, height: 216, dark: dark, name: "dock-timestamp-card"
        )
        assertPanel(
            TimestampCard(
                text: .constant("1762104480000"),
                date: now,
                isLive: false,
                copied: true,
                timeZone: utc,
                locale: english
            ),
            width: 320, height: 216, dark: dark, name: "dock-timestamp-card-typed"
        )
        assertPanel(
            TimestampCard(
                text: .constant("soon"),
                date: now,
                isLive: false,
                isInvalid: true,
                timeZone: utc,
                locale: english
            ),
            width: 320, height: 216, dark: dark, name: "dock-timestamp-card-invalid"
        )
    }
}
