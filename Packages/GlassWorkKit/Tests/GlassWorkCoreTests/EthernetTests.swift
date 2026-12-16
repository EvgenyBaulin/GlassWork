import Foundation
@testable import GlassWorkCore
import Testing

struct EthernetTests {
    private func output(_ name: String) throws -> ProcessOutput {
        try ProcessOutput(status: 0, stdout: textFixture(name), stderr: "")
    }

    @Test func capturedGigabitLink() throws {
        let link = try EthernetParser.link(output("ifconfig-en42.txt"), interface: "en42")
        #expect(link == EthernetLink(interfaceName: "en42", isActive: true, speed: 1_000_000_000, duplex: .full))
    }

    @Test func capturedInactiveLink() throws {
        let link = try EthernetParser.link(output("ifconfig-en4-inactive.txt"), interface: "en4")
        #expect(link == EthernetLink(interfaceName: "en4", isActive: false, speed: nil, duplex: nil))
    }

    @Test func capturedWiFiDoesNotInventASpeed() throws {
        let link = try EthernetParser.link(output("ifconfig-en0.txt"), interface: "en0")
        #expect(link?.isActive == true)
        #expect(link?.speed == nil)
        #expect(link?.duplex == nil)
    }

    @Test(arguments: [
        ("100baseTX-half", 100_000_000.0, EthernetDuplex.half),
        ("2500Base-T-full", 2_500_000_000.0, EthernetDuplex.full),
        ("10GbaseT-full", 10_000_000_000.0, EthernetDuplex.full),
        ("negotiated-medium", 100_000_000.0, EthernetDuplex.half),
    ])
    func syntheticMediaFormats(name: String, speed: Double, duplex: EthernetDuplex) throws {
        let link = try EthernetParser.link(output("ifconfig-\(name)-synthetic.txt"), interface: "en99")
        #expect(link?.isActive == true)
        #expect(link?.speed == speed)
        #expect(link?.duplex == duplex)
    }

    @Test func inactiveLinkDiscardsStaleMedia() throws {
        let text = try textFixture("ifconfig-en42.txt").replacingOccurrences(
            of: "status: active",
            with: "status: inactive"
        )
        let link = EthernetParser.link(ProcessOutput(status: 0, stdout: text, stderr: ""), interface: "en42")
        #expect(link?.isActive == false)
        #expect(link?.speed == nil)
        #expect(link?.duplex == nil)
    }

    @Test func wrongInterfaceFailureAndMissingStatusAreUnknown() throws {
        #expect(try EthernetParser.link(output("ifconfig-en42.txt"), interface: "en0") == nil)
        #expect(EthernetParser.link(ProcessOutput(status: 1, stdout: "", stderr: "missing"), interface: "en42") == nil)
        #expect(EthernetParser
            .link(ProcessOutput(status: 0, stdout: "en42: flags=1\n", stderr: ""), interface: "en42") == nil)
    }

    @Test func probeRingCountsOnlyTheLastNProbes() {
        var log = GatewayProbeLog(capacity: 3)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(log.latest == nil)
        #expect(log.loss == nil)
        for (index, value) in ([nil, 2, nil, 4, 5] as [Double?]).enumerated() {
            log.append(value, at: date.addingTimeInterval(Double(index) * 30))
        }
        #expect(log.count == 3)
        #expect(log.loss == 1.0 / 3)
        #expect(log.latest == 5)
        #expect(log.history.map(\.value) == [4, 5])
        #expect(log.history.map(\.date) == [date.addingTimeInterval(90), date.addingTimeInterval(120)])
        log.append(nil, at: date.addingTimeInterval(150))
        #expect(log.latest == nil)
        #expect(log.loss == 1.0 / 3)
        #expect(log.history.map(\.value) == [4, 5])
    }

    @Test func allTimeoutsHaveLossAndNoZeroLatency() {
        var log = GatewayProbeLog(capacity: 2)
        for index in 0 ..< 20 { log.append(nil, at: Date(timeIntervalSince1970: Double(index))) }
        #expect(log.count == 2)
        #expect(log.loss == 1)
        #expect(log.history.isEmpty)
    }

    @Test func olderSnapshotsDecodeWithoutEthernetKeys() throws {
        let snapshot = WidgetSnapshot(date: Date(timeIntervalSince1970: 1_800_000_000))
        let data = try JSONEncoder().encode(snapshot)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(!object.keys.contains("ethernet"))
        #expect(!object.keys.contains("ethernetHistory"))
        #expect(!object.keys.contains("ethernetPing"))
        #expect(!object.keys.contains("ethernetLoss"))
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
        #expect(decoded == snapshot)
        #expect(decoded.ethernet == nil)
    }

    @Test func wiredSnapshotsRoundTrip() throws {
        var snapshot = WidgetSnapshot(date: Date(timeIntervalSince1970: 1_800_000_000))
        snapshot.ethernet = EthernetReading(
            link: EthernetLink(interfaceName: "en42", isActive: true, speed: 1_000_000_000, duplex: .full),
            isPrimary: true
        )
        snapshot.ethernetPing = 3.2
        snapshot.ethernetLoss = 0.05
        snapshot.ethernetHistory = [.init(date: snapshot.date, value: 3.2)]
        #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot)) == snapshot)
    }
}
