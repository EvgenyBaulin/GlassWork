import Foundation
@testable import GlassWorkCore
import Testing

struct DockDeveloperModuleTests {
    @Test
    func developerWidgetsAreDockOnlyAndOffByDefault() {
        let ids: Set<ModuleID> = [.github, .endpoints, .simulators, .timestamp]
        #expect(ids.isSubset(of: Set(ModuleID.allCases.filter(\.isDockOnly))))
        #expect(ids.isSubset(of: Set(ModuleID.dockWidgets)))
        #expect(ids.allSatisfy { $0.group == .developer })
        let settings = AppSettings()
        for id in ids {
            #expect(settings.module(id)?.mode == .off)
        }
    }

    @Test
    func clickingATileOpensItsCard() {
        for module in [ModuleID.github, .endpoints, .simulators, .timestamp] {
            #expect(DockWidgetClick.resolve(module, context: DockWidgetContext(), at: Date()) == .showCard)
        }
    }
}

// MARK: Simulators

private let simctlJSON = """
{
  "devices": {
    "com.apple.CoreSimulator.SimRuntime.iOS-26-1": [
      {"udid": "AAAA-1", "name": "Phone Pro", "state": "Booted", "isAvailable": true,
       "lastBootedAt": "2026-12-10T08:00:00Z"},
      {"udid": "AAAA-2", "name": "Phone Mini", "state": "Shutdown", "isAvailable": true,
       "lastBootedAt": "2026-12-12T09:30:00.500Z"},
      {"udid": "AAAA-3", "name": "Phone Old", "state": "Shutdown", "isAvailable": false}
    ],
    "com.apple.CoreSimulator.SimRuntime.watchOS-26": [
      {"udid": "BBBB-1", "name": "Watch Series", "state": "Shutdown", "isAvailable": true},
      {"udid": "BBBB-0", "name": "Watch Ultra", "state": "Shutdown"}
    ],
    "com.example.Custom": [
      {"udid": "CCCC-1", "name": "Tablet", "state": "Shutting Down", "isAvailable": true,
       "lastBootedAt": "2026-12-01T00:00:00Z"}
    ]
  }
}
"""

struct SimulatorParserTests {
    private let devices = SimulatorParser.devices(Data(simctlJSON.utf8))

    @Test
    func unavailableDevicesAreLeftOut() {
        #expect(!devices.contains { $0.id == "AAAA-3" })
        #expect(devices.count == 5)
    }

    @Test
    func bootedFirstThenMostRecentlyUsedThenByName() {
        #expect(devices.map(\.id) == ["AAAA-1", "AAAA-2", "CCCC-1", "BBBB-1", "BBBB-0"])
    }

    @Test
    func runtimeNamesAreReadable() {
        let byID = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0) })
        #expect(byID["AAAA-1"]?.runtime == "iOS 26.1")
        #expect(byID["BBBB-1"]?.runtime == "watchOS 26")
        #expect(byID["CCCC-1"]?.runtime == "com.example.Custom")
    }

    @Test
    func onlyBootedCountsAsBooted() {
        #expect(devices.filter(\.isBooted).map(\.id) == ["AAAA-1"])
        // "Shutting Down" is not booted.
        #expect(devices.first { $0.id == "CCCC-1" }?.isBooted == false)
    }

    @Test
    func fractionalAndPlainDatesBothParse() {
        #expect(devices.first { $0.id == "AAAA-2" }?.lastBooted != nil)
        #expect(devices.first { $0.id == "AAAA-1" }?.lastBooted != nil)
        #expect(devices.first { $0.id == "BBBB-1" }?.lastBooted == nil)
    }

    @Test(arguments: ["", "not json", "{}", "{\"devices\": 3}"])
    func unreadableOutputGivesNoDevices(text: String) {
        #expect(SimulatorParser.devices(Data(text.utf8)).isEmpty)
    }
}

struct SimulatorFailureTests {
    @Test(arguments: [
        "xcrun: error: unable to find utility \"simctl\", not a developer tool or in PATH",
        "xcode-select: note: No developer tools were found, requesting install.",
        "xcrun: error: invalid active developer path (/Library/Developer/CommandLineTools)",
    ])
    func aMissingToolIsReportedAsMissing(message: String) {
        #expect(SimulatorStore.state(for: ProcessOutput(status: 72, stdout: "", stderr: message)) == .toolsMissing)
    }

    @Test
    func anyOtherFailureKeepsItsFirstLine() {
        let output = ProcessOutput(
            status: 1,
            stdout: "",
            stderr: "\n  CoreSimulatorService connection became invalid\nmore\n"
        )
        #expect(SimulatorStore.state(for: output) == .failed("CoreSimulatorService connection became invalid"))
        #expect(SimulatorStore.state(for: ProcessOutput(status: 3, stdout: "", stderr: "")) == .failed("exit 3"))
    }

    @Test
    func aMissingXcrunBinaryIsAMissingTool() async {
        struct Missing: ProcessRunning {
            func run(
                _ executable: String,
                arguments _: [String],
                timeout _: TimeInterval
            ) async throws -> ProcessOutput {
                throw ProcessRunnerError.notFound(executable)
            }
        }
        let store = await SimulatorStore(runner: Missing())
        await store.refresh()
        #expect(await store.state == .toolsMissing)
    }
}

@MainActor
struct SimulatorStoreTests {
    private func store(status: Int32 = 0) -> (SimulatorStore, FakeRunner) {
        let runner = FakeRunner { _, _ in ProcessOutput(
            status: status,
            stdout: status == 0 ? simctlJSON : "",
            stderr: ""
        ) }
        return (SimulatorStore(runner: runner), runner)
    }

    @Test
    func refreshListsThroughXcrun() async {
        let (store, runner) = store()
        await store.refresh()
        #expect(runner.calls == [["/usr/bin/xcrun", "simctl", "list", "devices", "--json"]])
        #expect(store.devices.count == 5)
        #expect(store.bootedCount == 1)
    }

    @Test
    func aFailedListIsReported() async {
        let (store, _) = store(status: 1)
        await store.refresh()
        #expect(store.state == .failed("exit 1"))
        #expect(store.devices.isEmpty)
    }

    @Test
    func actionsRunSimctlAndReadAgain() async throws {
        let (store, runner) = store()
        await store.refresh()
        let device = try #require(store.devices.first)
        await store.shutdown(device)
        await store.boot(device)
        await store.shutdownAll()
        await store.openSimulator()
        let calls = runner.calls.map { $0.dropFirst().joined(separator: " ") }
        #expect(calls.contains("simctl shutdown AAAA-1"))
        #expect(calls.contains("simctl boot AAAA-1"))
        #expect(calls.contains("simctl shutdown all"))
        #expect(calls.contains("-a Simulator"))
        // Every simctl action is followed by a fresh list.
        #expect(calls.count { $0 == "simctl list devices --json" } == 4)
    }

    @Test
    func tickReadsOnlyWhenWantedAndDue() async {
        let (store, runner) = store()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        store.tick(wanted: false, at: start)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(runner.calls.isEmpty)
        store.tick(wanted: true, at: start)
        // The read runs on its own task; a busy test machine can take a while to schedule it.
        for _ in 0 ..< 100 where runner.calls.isEmpty {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(runner.calls.count == 1)
        store.tick(wanted: true, at: start.addingTimeInterval(SimulatorStore.interval - 1))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(runner.calls.count == 1)
    }
}

// MARK: Timestamp

struct TimestampToolTests {
    private let utc = TimeZone(identifier: "UTC")!
    private let moscow = TimeZone(identifier: "Europe/Moscow")!
    private let english = Locale(identifier: "en_GB")

    @Test
    func secondsAndMillisecondsAreTellApart() throws {
        let seconds = try #require(TimestampTool.parse("1762104480"))
        let milliseconds = try #require(TimestampTool.parse("1762104480000"))
        #expect(seconds == milliseconds)
        #expect(TimestampTool.unixSeconds(seconds) == 1_762_104_480)
        #expect(TimestampTool.milliseconds(seconds) == 1_762_104_480_000)
    }

    @Test
    func millisecondsKeepTheirFraction() throws {
        let date = try #require(TimestampTool.parse("1762104480123"))
        #expect(TimestampTool.milliseconds(date) == 1_762_104_480_123)
        #expect(TimestampTool.unixSeconds(date) == 1_762_104_480)
    }

    @Test
    func negativeNumbersReachBeforeTheEpoch() throws {
        let date = try #require(TimestampTool.parse("-86400"))
        #expect(TimestampTool.isoString(date) == "1969-12-31T00:00:00Z")
        // Negative milliseconds round down, so the fraction never goes negative.
        let before = try #require(TimestampTool.parse("-100000000001"))
        #expect(TimestampTool.milliseconds(before) == -100_000_000_001)
    }

    @Test
    func isoStringIsUTCWholeSeconds() {
        let date = Date(timeIntervalSince1970: 1_762_104_480.9)
        #expect(TimestampTool.isoString(date) == "2025-11-02T17:28:00Z")
    }

    @Test(arguments: [
        ("2025-11-02T17:28:00Z", 1_762_104_480.0),
        ("2025-11-02T20:28:00+03:00", 1_762_104_480.0),
        ("2025-11-02T17:28:00.250Z", 1_762_104_480.25),
        ("2025-11-02", 1_762_041_600.0),
        ("2025-11-02 17:28", 1_762_104_480.0),
        ("2025-11-02T17:28:00", 1_762_104_480.0),
        ("  1762104480  ", 1_762_104_480.0),
    ])
    func readsDatesInUTCWhenAskedToUseIt(text: String, expected: Double) throws {
        let date = try #require(TimestampTool.parse(text, timeZone: utc))
        #expect(date.timeIntervalSince1970 == expected)
    }

    @Test
    func aDateWithoutAZoneIsReadOnTheLocalClock() throws {
        let date = try #require(TimestampTool.parse("2025-11-02 20:28:00", timeZone: moscow))
        #expect(TimestampTool.unixSeconds(date) == 1_762_104_480)
    }

    @Test(arguments: ["", "   ", "abc", "12ab", "2025-13-01", "2025-02-30", "1.5", "1e9", "2025-11-02T25:00:00Z"])
    func nonsenseIsRefused(text: String) {
        #expect(TimestampTool.parse(text, timeZone: utc) == nil)
    }

    @Test
    func theLimitsOfTheCalendarAreRefusedBeyond() {
        // From 12 digits a number is milliseconds, so the last second is reached as milliseconds.
        #expect(TimestampTool.parse("253402300799999") != nil)
        #expect(TimestampTool.parse("253402300800000") == nil)
        #expect(TimestampTool.parse("99999999999") != nil)
        #expect(TimestampTool.parse("-62135596800") != nil)
        #expect(TimestampTool.parse("-62135596801") == nil)
        // Beyond Int64 the text is no number and no date either.
        #expect(TimestampTool.parse("99999999999999999999999") == nil)
        #expect(TimestampTool.parse("9223372036854775807") == nil)
    }

    @Test
    func theLocalFormIsOnTheClockOfTheZone() {
        let date = Date(timeIntervalSince1970: 1_762_104_480)
        #expect(TimestampTool.localString(date, timeZone: moscow, locale: english) == "Sun 2 Nov, 20:28")
        #expect(TimestampTool.localString(date, timeZone: utc, locale: english) == "Sun 2 Nov, 17:28")
    }

    @Test
    func summerTimeChangesTheOffsetNotTheMoment() throws {
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        // 2026-03-29: clocks go from 02:00 to 03:00. 01:30 UTC is 03:30 local, 00:30 UTC is 01:30 local.
        let before = Date(timeIntervalSince1970: 1_774_744_200)
        let after = Date(timeIntervalSince1970: 1_774_747_800)
        #expect(TimestampTool.isoString(before) == "2026-03-29T00:30:00Z")
        #expect(TimestampTool.localString(before, timeZone: berlin, locale: english) == "Sun 29 Mar, 01:30")
        #expect(TimestampTool.localString(after, timeZone: berlin, locale: english) == "Sun 29 Mar, 03:30")
        // A local time that does not exist that morning is refused rather than moved.
        #expect(TimestampTool.parse("2026-03-29 02:30", timeZone: berlin) == nil)
        // The hour that happens twice in autumn is read as one of them, never refused.
        #expect(TimestampTool.parse("2026-10-25 02:30", timeZone: berlin) != nil)
    }

    @Test
    func theRowsListTheFourForms() {
        let rows = TimestampRows(Date(timeIntervalSince1970: 1_762_104_480), timeZone: moscow, locale: english)
        #expect(rows.unix == "1762104480")
        #expect(rows.milliseconds == "1762104480000")
        #expect(rows.iso == "2025-11-02T17:28:00Z")
        #expect(rows.local == "Sun 2 Nov, 20:28")
    }

    @Test
    func theTileSplitsTheDigits() {
        let lines = TimestampTool.tileLines(Date(timeIntervalSince1970: 1_762_104_480))
        #expect(lines.head == "1762" && lines.tail == "104480")
        #expect(TimestampTool.tileLines(Date(timeIntervalSince1970: 123)).tail == "")
    }
}

// MARK: GitHub and Endpoints models

struct DockGitHubModelTests {
    private func pull(_ number: Int, passed: Int = 0, failed: Int = 0, running: Int = 0) -> PullRequestSummary {
        PullRequestSummary(
            title: "Change \(number)",
            repository: "owner/project",
            number: number,
            url: "https://example.com/pull/\(number)",
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            checksPassed: passed,
            checksFailed: failed,
            checksRunning: running
        )
    }

    @Test
    func accessStatesComeFirst() {
        #expect(DockGitHubModel(github: nil, access: .notInstalled).state == .notInstalled)
        #expect(DockGitHubModel(github: nil, access: .notSignedIn).state == .notSignedIn)
        #expect(DockGitHubModel(github: nil, access: .ready).state == .loading)
        #expect(DockGitHubModel(github: WidgetGitHub(), access: .ready).state == .ready)
    }

    @Test
    func theCardKeepsTheNewestTwoButCountsAll() {
        let github = WidgetGitHub(requested: [pull(1), pull(2), pull(3)])
        let model = DockGitHubModel(github: github, access: .ready)
        #expect(model.reviewCount == 3)
        #expect(model.reviews.map(\.number) == [1, 2])
    }

    @Test
    func checksSumTheOwnPullRequests() {
        let github = WidgetGitHub(mine: [pull(1, passed: 4, failed: 1), pull(2, passed: 2, running: 1)])
        let model = DockGitHubModel(github: github, access: .ready)
        #expect(model.checks == .failing(1))
        #expect(model.dots.count == DockGitHubModel.dotCount)
        #expect(model.dots.prefix(6).allSatisfy { $0 == .passed })
        #expect(model.dots[6] == .running && model.dots[7] == .failed)
    }

    @Test
    func checksVerdicts() {
        func verdict(_ requests: [PullRequestSummary]) -> DockGitHubModel.Checks {
            DockGitHubModel(github: WidgetGitHub(mine: requests), access: .ready).checks
        }
        #expect(verdict([pull(1, passed: 3, running: 2)]) == .running(2))
        #expect(verdict([pull(1, passed: 3)]) == .passing)
        #expect(verdict([pull(1)]) == .none)
        #expect(verdict([]) == .none)
    }

    @Test
    func manyChecksShareTheDotsAndNoKindVanishes() {
        let dots = DockGitHubModel.dots(passed: 100, failed: 1, running: 1)
        #expect(dots.count == 8)
        #expect(dots.contains(.failed) && dots.contains(.running) && dots.contains(.passed))
        #expect(!dots.contains(.none))
        #expect(DockGitHubModel.dots(passed: 2, failed: 0, running: 0).filter { $0 == .none }.count == 6)
        #expect(DockGitHubModel.dots(passed: 0, failed: 0, running: 0).allSatisfy { $0 == .none })
    }
}

struct DockEndpointsModelTests {
    private func endpoint(_ host: String) -> Endpoint {
        Endpoint(url: URL(string: "https://\(host)/health")!)
    }

    private func check(_ status: Int?, _ milliseconds: Double? = 100) -> EndpointCheck {
        EndpointCheck(date: Date(timeIntervalSince1970: 1_800_000_000), status: status, milliseconds: milliseconds)
    }

    private func stats(isUp: Bool, bars: [EndpointStats.Bar] = []) -> EndpointStats {
        var stats = EndpointStats()
        stats.isUp = isUp
        stats.bars = bars
        return stats
    }

    @Test
    func countsUpAndDownAndListsWhatIsWrongFirst() {
        let list = [endpoint("a.example"), endpoint("b.example"), endpoint("c.example"), endpoint("d.example")]
        let model = DockEndpointsModel(
            endpoints: list,
            stats: [
                list[0].id: stats(isUp: true), list[1].id: stats(isUp: true),
                list[2].id: stats(isUp: true), list[3].id: stats(isUp: false),
            ],
            checks: [list[3].id: [check(503)]],
            isOffline: false
        )
        #expect(model.total == 4 && model.upCount == 3 && model.downCount == 1)
        #expect(model.rows.count == DockEndpointsModel.rowLimit)
        // The order of the list in Settings, not what is wrong first.
        #expect(model.rows.map(\.name) == ["a.example", "b.example", "c.example"])
        #expect(model.rows.first?.status == nil)
    }

    @Test
    func anEndpointNotCheckedYetIsNeitherUpNorDown() {
        let list = [endpoint("a.example")]
        let model = DockEndpointsModel(endpoints: list, stats: [:], checks: [:], isOffline: false)
        #expect(model.upCount == 0 && model.downCount == 0)
        #expect(model.rows.first?.isUp == nil)
        #expect(model.lastCheck == nil)
    }

    @Test
    func theLastResultDecidesWhenThereAreNoStatsYet() {
        let list = [endpoint("a.example")]
        let answering = DockEndpointsModel(
            endpoints: list,
            stats: [:],
            checks: [list[0].id: [check(200)]],
            isOffline: false
        )
        let down = DockEndpointsModel(
            endpoints: list,
            stats: [:],
            checks: [list[0].id: [check(nil, nil)]],
            isOffline: true
        )
        #expect(answering.rows.first?.isUp == true)
        #expect(down.rows.first?.isUp == false && down.isOffline)
        #expect(answering.lastCheck == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test
    func barsAreTheLastOnesScaledByResponseTime() {
        let source = [
            EndpointStats.Bar(milliseconds: 50, isDown: false, isSlow: false),
            EndpointStats.Bar(milliseconds: 100, isDown: false, isSlow: true),
            EndpointStats.Bar(milliseconds: nil, isDown: true, isSlow: false),
            EndpointStats.Bar(milliseconds: nil, isDown: false, isSlow: false),
        ]
        let bars = DockEndpointsModel.bars(source, count: 6)
        #expect(bars.count == 6)
        #expect(bars[0].kind == .empty && bars[1].kind == .empty)
        #expect(bars[2].kind == .ok && bars[2].fraction == 0.7)
        #expect(bars[3].kind == .slow && bars[3].fraction == 1)
        #expect(bars[4].kind == .down && bars[4].fraction == 1)
        #expect(bars[5].kind == .empty)
    }

    @Test
    func theOverallBarsMarkAnyEndpointDown() {
        let list = [endpoint("a.example"), endpoint("b.example")]
        let fine = EndpointStats.Bar(milliseconds: 80, isDown: false, isSlow: false)
        let down = EndpointStats.Bar(milliseconds: nil, isDown: true, isSlow: false)
        let model = DockEndpointsModel(
            endpoints: list,
            stats: [
                list[0].id: stats(isUp: true, bars: [fine, fine]),
                list[1].id: stats(isUp: false, bars: [fine, down]),
            ],
            checks: [:],
            isOffline: false
        )
        #expect(model.overall(last: 4).map(\.kind) == [.empty, .empty, .ok, .down])
    }
}
