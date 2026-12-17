import Foundation
@testable import GlassWorkCore
import Testing

struct SimulatorParserEdgeTests {
    @Test func runtimeNamesHandleMissingAndUnknownVersions() {
        let prefix = "com.apple.CoreSimulator.SimRuntime."
        #expect(SimulatorParser.runtimeName("") == "")
        #expect(SimulatorParser.runtimeName("future-runtime") == "future-runtime")
        #expect(SimulatorParser.runtimeName(prefix) == "")
        #expect(SimulatorParser.runtimeName(prefix + "visionOS") == "visionOS")
        #expect(SimulatorParser.runtimeName(prefix + "visionOS-26-1-2") == "visionOS 26.1.2")
    }

    @Test(arguments: ["", "null", "[]", "{}", #"{"devices":[]}"#, #"{"devices":{"runtime":[{}]}}"#])
    func malformedDeviceListsAreEmpty(text: String) {
        #expect(SimulatorParser.devices(Data(text.utf8)).isEmpty)
    }

    @Test func equalNamesUseIDsAndUnavailableDevicesAreExcluded() {
        let text = """
        {"devices":{"future-runtime":[
          {"udid":"b","name":"Synthetic Device","state":"Shutdown","lastBootedAt":"invalid"},
          {"udid":"a","name":"Synthetic Device","state":"Shutdown"},
          {"udid":"hidden","name":"Hidden Device","state":"Booted","isAvailable":false},
          {"udid":"booted","name":"Z Device","state":"Booted","isAvailable":true}]}}
        """
        let devices = SimulatorParser.devices(Data(text.utf8))
        #expect(devices.map(\.id) == ["booted", "a", "b"])
        #expect(devices.allSatisfy { $0.runtime == "future-runtime" && $0.lastBooted == nil })
    }

    @Test func emptyFailureOutputUsesExitStatusAndWhitespaceIsTrimmed() {
        #expect(SimulatorStore.state(for: ProcessOutput(status: 7, stdout: "", stderr: "")) == .failed("exit 7"))
        #expect(SimulatorStore.state(for: ProcessOutput(status: 1, stdout: "  synthetic failure  \nmore", stderr: ""))
            == .failed("synthetic failure"))
        #expect(SimulatorStore.state(for: ProcessOutput(status: 0, stdout: "invalid", stderr: "ignored"))
            == .devices([]))
    }
}
