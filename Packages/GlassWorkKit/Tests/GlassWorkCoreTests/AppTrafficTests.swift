import Foundation
@testable import GlassWorkCore
import Testing

struct ProcessTrafficParserTests {
    @Test
    func readsEveryProcessAndSkipsTheHeader() throws {
        let traffic = try ProcessTrafficParser.parse(textFixture("nettop-processes.csv"))
        #expect(traffic.count == 8)
        #expect(traffic.first == ProcessTraffic(pid: 1, name: "launchd", received: 0, sent: 0))
        #expect(traffic.contains(ProcessTraffic(pid: 812, name: "Safari", received: 120_000_000, sent: 3_000_000)))
    }

    @Test
    func theProcessIDIsAfterTheLastDot() throws {
        let traffic = try ProcessTrafficParser.parse(textFixture("nettop-processes.csv"))
        #expect(traffic.contains(ProcessTraffic(pid: 4180, name: "2.1.331", received: 15000, sent: 9000)))
        #expect(traffic.contains(ProcessTraffic(
            pid: 903,
            name: "com.apple.WebKi",
            received: 52_000_000,
            sent: 800_000
        )))
        #expect(traffic.contains(ProcessTraffic(pid: 1910, name: "Code Helper", received: 0, sent: 0)))
    }

    @Test
    func aNameWithACommaKeepsItsNumbers() {
        #expect(ProcessTrafficParser.parse("Foo, Inc.123,500,40,") == [
            ProcessTraffic(pid: 123, name: "Foo, Inc", received: 500, sent: 40),
        ])
    }

    @Test(arguments: [
        "", ",bytes_in,bytes_out,", "Safari,1,2,", "Safari.x,1,2,", "Safari.12,a,2,", "Safari.12,1,", "Safari.0,1,2,",
        "Safari.-4,1,2,",
    ])
    func leavesOutLinesItCannotRead(line: String) {
        #expect(ProcessTrafficParser.parse(line).isEmpty)
    }
}

struct ProcessTrafficMeterTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func process(
        _ pid: Int32,
        _ name: String = "Safari",
        in received: UInt64,
        out sent: UInt64
    ) -> ProcessTraffic {
        ProcessTraffic(pid: pid, name: name, received: received, sent: sent)
    }

    @Test
    func theFirstReadOnlySetsTheTotals() {
        var meter = ProcessTrafficMeter()
        let measured = meter.measure([process(1, in: 100, out: 10)], at: start)
        #expect(measured == nil)
    }

    @Test
    func speedIsWhatMovedDividedByTheTimeBetweenReads() throws {
        var meter = ProcessTrafficMeter()
        _ = meter.measure([process(1, in: 1000, out: 100)], at: start)
        let measured = meter.measure([process(1, in: 31000, out: 3100)], at: start.addingTimeInterval(30))
        let rates = try #require(measured)
        #expect(rates == [ProcessRate(pid: 1, name: "Safari", received: 1000, sent: 100)])
        #expect(rates.first?.total == 1100)
    }

    @Test
    func aNewProcessAndAReusedProcessIDAreLeftOutOnce() throws {
        var meter = ProcessTrafficMeter()
        _ = meter.measure([process(1, in: 5000, out: 500), process(2, "Mail", in: 10, out: 10)], at: start)
        let measured = meter.measure([
            process(1, in: 10, out: 1),
            process(2, "Music", in: 900, out: 90),
            process(3, "Slack", in: 400, out: 40),
        ], at: start.addingTimeInterval(10))
        let second = try #require(measured)
        #expect(second.isEmpty)
        let later = meter.measure([process(3, "Slack", in: 800, out: 80)], at: start.addingTimeInterval(20))
        let third = try #require(later)
        #expect(third == [ProcessRate(pid: 3, name: "Slack", received: 40, sent: 4)])
    }

    @Test(arguments: [0.0, -5, ProcessTrafficMeter.longestGap + 1])
    func aGapOrAClockGoingBackMeasuresNothing(seconds: TimeInterval) {
        var meter = ProcessTrafficMeter()
        _ = meter.measure([process(1, in: 0, out: 0)], at: start)
        let measured = meter.measure([process(1, in: 100, out: 0)], at: start.addingTimeInterval(seconds))
        #expect(measured == nil)
    }
}

struct AppTrafficTests {
    private func rate(_ pid: Int32, _ name: String, _ received: Double, _ sent: Double = 0) -> ProcessRate {
        ProcessRate(pid: pid, name: name, received: received, sent: sent)
    }

    @Test
    func processesOfOneAppAddUpAndTheBusiestComeFirst() {
        let owners: [Int32: String] = [1: "Safari", 2: "Safari", 3: "Music", 4: "Slack", 5: "Mail"]
        let top = AppTraffic.top([
            rate(1, "Safari", 2_000_000), rate(2, "com.apple.WebKi", 600_000, 200_000), rate(3, "Music", 1_100_000),
            rate(4, "Slack", 200_000, 40000), rate(5, "Mail", 60000),
        ]) { owners[$0.pid] ?? $0.name }
        #expect(top.map(\.name) == ["Safari", "Music", "Slack"])
        #expect(top.map(\.rate) == [2_800_000, 1_100_000, 240_000])
        #expect(abs(top[0].share - 2.8 / 4.2) < 0.0001)
    }

    @Test
    func aProcessWithoutAnAppGoesByItsOwnName() {
        let top = AppTraffic.top([rate(1, "mDNSResponder", 500)]) { $0.name }
        #expect(top == [AppTraffic(name: "mDNSResponder", rate: 500, share: 1)])
    }

    @Test
    func nothingMovingIsAnEmptyList() {
        #expect(AppTraffic.top([rate(1, "Safari", 0)]) { $0.name }.isEmpty)
        #expect(AppTraffic.top([]) { $0.name }.isEmpty)
    }

    @Test
    func equalSpeedsAreInNameOrder() {
        let top = AppTraffic.top([rate(1, "b", 10), rate(2, "a", 10)], limit: 1) { $0.name }
        #expect(top.map(\.name) == ["a"])
    }
}

struct ProcessTrafficOwnersTests {
    /// Safari at 812, its network service at 903 (Safari is responsible for it), a daemon at 757 and a process at
    /// 4180 whose parent is a terminal app.
    private struct Table: ProcessTable {
        func pids() -> [Int32] { [] }
        func counters(of _: Int32) -> ProcessCounters? { nil }
        func facts(of pid: Int32) -> ProcessFacts {
            switch pid {
            case 812: ProcessFacts(
                    pid: 812,
                    parent: 1,
                    responsible: 812,
                    path: "/Applications/Safari.app/Contents/MacOS/Safari"
                )
            case 903: ProcessFacts(
                    pid: 903, parent: 1, responsible: 812,
                    path: "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.Networking.xpc"
                )
            case 757: ProcessFacts(pid: 757, parent: 1, responsible: 757, path: "/usr/sbin/mDNSResponder")
            case 4180: ProcessFacts(pid: 4180, parent: 600, responsible: 4180, path: "/usr/local/bin/tool")
            case 50: ProcessFacts(pid: 50, parent: 40, responsible: 40, path: "/usr/libexec/helper")
            case 40: ProcessFacts(pid: 40, parent: 30, responsible: 40, path: "/usr/libexec/agent")
            case 30: ProcessFacts(pid: 30, parent: 600, responsible: 30, path: "/usr/bin/login")
            case 600: ProcessFacts(
                    pid: 600, parent: 1, responsible: 600, path: "/Applications/Terminal.app/Contents/MacOS/Terminal"
                )
            default: ProcessFacts(pid: pid, parent: 0, responsible: pid, path: nil)
            }
        }
    }

    private let apps = [
        RunningAppInfo(
            pid: 812, name: "Safari", bundleID: "com.apple.Safari", path: "/Applications/Safari.app", role: .regular
        ),
        RunningAppInfo(
            pid: 600, name: "Terminal", bundleID: "com.apple.Terminal", path: "/Applications/Terminal.app",
            role: .regular
        ),
    ]

    @Test
    func helpersCountAsTheirAppAndDaemonsKeepTheirFullName() {
        let names = ProcessTrafficOwners.names(for: [812, 903, 757, 4180, 99], apps: apps, table: Table())
        #expect(names[812] == "Safari")
        #expect(names[903] == "Safari")
        #expect(names[757] == "mDNSResponder")
        #expect(names[4180] == "Terminal")
        #expect(names[99] == nil)
    }

    /// The helper's responsible process is seen first through the helper, and its own parents still lead to the app.
    @Test
    func aResponsibleProcessIsFollowedUpItsParents() {
        let names = ProcessTrafficOwners.names(for: [50], apps: apps, table: Table())
        #expect(names[50] == "Terminal")
    }
}

@MainActor
struct NetworkAppsMonitorTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Table: ProcessTable {
        func pids() -> [Int32] { [] }
        func counters(of _: Int32) -> ProcessCounters? { nil }
        func facts(of pid: Int32) -> ProcessFacts { ProcessFacts(pid: pid, parent: 0, responsible: pid, path: nil) }
    }

    @Test
    func theWidgetGetsTheAppsOnlyWhileTheReadIsFresh() {
        let monitor = SystemMonitor()
        let traffic = { (bytes: UInt64) in [ProcessTraffic(pid: 7, name: "Music", received: bytes, sent: 0)] }
        monitor.recordTraffic(traffic(0), at: start, table: Table())
        #expect(monitor.widgetNetwork(at: start).apps == nil)

        monitor.recordTraffic(traffic(3000), at: start.addingTimeInterval(30), table: Table())
        let fresh = monitor.widgetNetwork(at: start.addingTimeInterval(40)).apps
        #expect(fresh == [AppTraffic(name: "Music", rate: 100, share: 1)])

        let stale = start.addingTimeInterval(30 + SystemMonitor.networkAppsLifetime + 1)
        #expect(monitor.widgetNetwork(at: stale).apps == nil)
    }

    @Test
    func aNetworkWidgetAsksForTheApps() {
        #expect(MonitorDemand(widgets: [.network]).networkApps)
        #expect(!MonitorDemand(widgets: [.clock]).networkApps)
        #expect(MonitorDemand(widgets: [.clock]).adding(MonitorDemand(widgets: [.network])).networkApps)
    }
}
