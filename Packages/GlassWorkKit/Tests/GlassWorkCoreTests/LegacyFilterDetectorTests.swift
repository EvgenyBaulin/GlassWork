import Foundation
@testable import GlassWorkCore
import Testing

private func listing(_ rows: [String]) -> String {
    let header = [
        "2 extension(s)",
        "--- com.apple.system_extension.network_extension",
        "enabled\tactive\tteamID\tbundleID (version)\tname\t[state]",
    ]
    return (header + rows).joined(separator: "\n") + "\n"
}

/// A row as `systemextensionsctl list` prints it: tab-separated, the first column marked with `*` when enabled.
private func row(_ marks: String, _ bundle: String, _ name: String, _ state: String) -> String {
    let columns = [marks, "D68YR62N4B", bundle, name, "[\(state)]"]
    return columns.joined(separator: "\t")
}

private let ours = row(
    "*\t*",
    "io.github.evgenybaulin.GlassWork.filter (1.0/1)",
    "GlassWork Filter",
    "activated enabled"
)
private let legacyOn = row("*\t*", "com.odbo.SafeNet.filter (2.1/7)", "SafeNet Filter", "activated enabled")
private let legacyOff = row("\t*", "com.odbo.SafeNet.filter (2.1/7)", "SafeNet Filter", "activated disabled")
private let legacyGone = row(
    "\t", "com.odbo.SafeNet.filter (2.1/7)", "SafeNet Filter", "terminated waiting to uninstall on reboot"
)

struct SystemExtensionsParserTests {
    @Test func readsEveryExtensionOfTheListing() {
        let entries = SystemExtensionsParser.parse(listing([ours, legacyOn]))
        #expect(entries == [
            SystemExtensionEntry(
                bundleID: "io.github.evgenybaulin.GlassWork.filter", version: "1.0/1",
                state: "activated enabled", isEnabledByUser: true
            ),
            SystemExtensionEntry(
                bundleID: "com.odbo.SafeNet.filter", version: "2.1/7",
                state: "activated enabled", isEnabledByUser: true
            ),
        ])
    }

    @Test func theOldFilterIsRunningWhenEnabled() {
        let entries = SystemExtensionsParser.parse(listing([ours, legacyOn]))
        #expect(SystemExtensionsParser.isRunning(LegacyFilterDetector.legacyBundleID, in: entries))
    }

    @Test func theOldFilterSwitchedOffIsNotRunning() {
        let entries = SystemExtensionsParser.parse(listing([ours, legacyOff]))
        #expect(entries.count == 2)
        #expect(!SystemExtensionsParser.isRunning(LegacyFilterDetector.legacyBundleID, in: entries))
        #expect(SystemExtensionsParser.isRunning("io.github.evgenybaulin.GlassWork.filter", in: entries))
    }

    @Test func anExtensionBeingRemovedIsNotRunning() {
        let entries = SystemExtensionsParser.parse(listing([legacyGone]))
        #expect(entries.first?.state == "terminated waiting to uninstall on reboot")
        #expect(!SystemExtensionsParser.isRunning(LegacyFilterDetector.legacyBundleID, in: entries))
    }

    @Test func onlyOurFilterMeansNoLegacyFilter() {
        let entries = SystemExtensionsParser.parse(listing([ours]))
        #expect(!SystemExtensionsParser.isRunning(LegacyFilterDetector.legacyBundleID, in: entries))
    }

    @Test func headersAndEmptyOutputGiveNothing() {
        #expect(SystemExtensionsParser.parse("").isEmpty)
        #expect(SystemExtensionsParser.parse("0 extension(s)\n").isEmpty)
        #expect(SystemExtensionsParser.parse(listing([])).isEmpty)
    }
}

private struct StubRunner: ProcessRunning {
    let output: ProcessOutput?

    func run(_: String, arguments _: [String], timeout _: TimeInterval) async throws -> ProcessOutput {
        guard let output else { throw ProcessRunnerError.notFound("systemextensionsctl") }
        return output
    }
}

@MainActor
struct LegacyFilterDetectorTests {
    @Test func detectsTheRunningOldFilter() async {
        let detector = LegacyFilterDetector(
            runner: StubRunner(output: ProcessOutput(status: 0, stdout: listing([ours, legacyOn]), stderr: ""))
        )
        await detector.refresh()
        #expect(detector.isDetected)
    }

    @Test func aSwitchedOffFilterClearsTheWarning() async {
        let detector = LegacyFilterDetector(
            runner: StubRunner(output: ProcessOutput(status: 0, stdout: listing([ours, legacyOff]), stderr: ""))
        )
        await detector.refresh()
        #expect(!detector.isDetected)
    }

    @Test func aFailedCommandLeavesTheAnswerAsItWas() async {
        let detector = LegacyFilterDetector(runner: StubRunner(output: nil))
        await detector.refresh()
        #expect(!detector.isDetected)
    }
}
