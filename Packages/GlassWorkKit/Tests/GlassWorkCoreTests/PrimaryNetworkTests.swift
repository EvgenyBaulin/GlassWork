import Foundation
@testable import GlassWorkCore
import Testing

struct PrimaryNetworkTests {
    private let wifi = NetworkServiceInterface(name: "en0", kind: .wifi, isActive: true, hasIPv4: true)
    private let ethernet = NetworkServiceInterface(name: "en42", kind: .ethernet, isActive: true, hasIPv4: true)

    @Test func configurationCacheLoadsOnceUntilInvalidated() {
        let cache = NetworkConfigurationCache<[String]>()
        var loads = 0
        func load() -> [String] {
            loads += 1
            return ["service-\(loads)"]
        }
        let first = cache.read(load: load)
        #expect(cache.read(load: load).value == first.value)
        #expect(loads == 1)
        cache.invalidate()
        let changed = cache.read(load: load)
        #expect(changed.value == ["service-2"])
        #expect(changed.generation != first.generation)
        #expect(cache.read(load: load).value == changed.value)
        #expect(loads == 2)
    }

    @Test func ethernetCacheSurvivesCollectorsAndReloadsAfterNetworkChange() async throws {
        let text = try textFixture("ifconfig-en42.txt")
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: text, stderr: "") }
        let cache = EthernetLinkCache()
        let original = PrimaryNetworkInventory(primary: "en42", services: [ethernet])
        let changed = PrimaryNetworkInventory(primary: "en0", services: [wifi, ethernet], generation: 1)
        let first = await EthernetCollector(runner: runner, inventory: { original }, linkCache: cache).read()
        let repeated = await EthernetCollector(runner: runner, inventory: { original }, linkCache: cache).read()
        #expect(first == repeated)
        #expect(runner.calls.count == 1)
        let updated = await EthernetCollector(runner: runner, inventory: { changed }, linkCache: cache).read()
        #expect(updated?.isPrimary == false)
        #expect(runner.calls.count == 2)
    }

    @Test func wifiOnlyNeverRunsIfconfigEvenWithUnknownActivity() async {
        let runner = FakeRunner { _, _ in ProcessOutput(status: 1, stdout: "", stderr: "unexpected") }
        let wifi = NetworkServiceInterface(name: "en0", kind: .wifi, isActive: nil, hasIPv4: true)
        let inventory = PrimaryNetworkInventory(primary: "en0", services: [wifi])
        #expect(await EthernetCollector(runner: runner, inventory: { inventory }).read() == nil)
        #expect(runner.calls.isEmpty)
    }

    @Test func physicalPrimaryWinsOverServiceOrder() {
        #expect(PrimaryNetworkParser.physical(primary: "en42", services: [wifi, ethernet]) == ethernet)
        #expect(PrimaryNetworkParser.physical(primary: "en0", services: [ethernet, wifi]) == wifi)
        #expect(PrimaryNetworkParser.physical(primary: nil, services: [ethernet, wifi]) == nil)
        #expect(PrimaryNetworkParser.physical(primary: "missing", services: [ethernet, wifi]) == nil)
    }

    @Test(arguments: ["utun8", "ipsec0", "ppp0"])
    func tunnelUsesActivePhysicalServiceOrder(tunnel: String) {
        #expect(PrimaryNetworkParser.physical(primary: tunnel, services: [ethernet, wifi]) == ethernet)
        #expect(PrimaryNetworkParser.physical(primary: tunnel, services: [wifi, ethernet]) == wifi)
    }

    @Test func tunnelSkipsDisconnectedAddresslessUnknownAndVirtualServices() {
        let candidates = [
            NetworkServiceInterface(name: "utun9", kind: .ethernet, isActive: true, hasIPv4: true),
            NetworkServiceInterface(name: "en1", kind: .ethernet, isActive: false, hasIPv4: true),
            NetworkServiceInterface(name: "en2", kind: .ethernet, isActive: true, hasIPv4: false),
            NetworkServiceInterface(name: "en3", kind: .ethernet, isActive: nil, hasIPv4: true),
            NetworkServiceInterface(name: "bridge0", kind: .other, isActive: true, hasIPv4: true),
        ]
        #expect(PrimaryNetworkParser.physical(primary: "utun8", services: candidates + [wifi]) == wifi)
        #expect(PrimaryNetworkParser.physical(primary: "utun8", services: candidates) == nil)
        #expect(PrimaryNetworkParser.physical(primary: "bridge0", services: candidates)?.kind == .other)
    }

    @Test func runtimeOrderPrecedesSetupThenConfiguredOrder() {
        #expect(PrimaryNetworkParser.serviceOrder(state: ["a"], setup: ["b"], configured: ["c"]) == ["a"])
        #expect(PrimaryNetworkParser.serviceOrder(state: nil, setup: ["b"], configured: ["c"]) == ["b"])
        #expect(PrimaryNetworkParser.serviceOrder(state: [], setup: nil, configured: ["c"]) == ["c"])
        #expect(PrimaryNetworkParser.serviceOrder(state: nil, setup: nil, configured: nil).isEmpty)
    }

    @Test func hardwareTypesAreNotGuessedFromBSDNames() {
        #expect(PrimaryNetworkParser.kind("Ethernet") == .ethernet)
        #expect(PrimaryNetworkParser.kind("IEEE80211") == .wifi)
        #expect(PrimaryNetworkParser.kind("AirPort") == .wifi)
        #expect(PrimaryNetworkParser.kind("PPP") == .other)
        #expect(PrimaryNetworkParser.kind(nil) == .other)
    }

    @Test func collectorUsesIfconfigAndKeepsPrimaryIdentity() async throws {
        let text = try textFixture("ifconfig-en42.txt")
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: text, stderr: "") }
        let inventory = PrimaryNetworkInventory(primary: "utun8", services: [ethernet, wifi])
        let reading = await EthernetCollector(runner: runner, inventory: { inventory }).read()
        #expect(reading?.isPrimary == true)
        #expect(reading?.link.speed == 1_000_000_000)
        #expect(reading?.link.duplex == .full)
        #expect(runner.calls == [["/sbin/ifconfig", "en42"]])
    }

    @Test func collectorPrefersRegistrySpeedWithMediaDuplex() async throws {
        let text = try textFixture("ifconfig-en42.txt")
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: text, stderr: "") }
        let inventory = PrimaryNetworkInventory(primary: "en0", services: [wifi, ethernet])
        let collector = EthernetCollector(runner: runner, inventory: { inventory }, speed: { _ in 2_500_000_000 })
        let reading = await collector.read()
        #expect(reading?.isPrimary == false)
        #expect(reading?.link.speed == 2_500_000_000)
        #expect(reading?.link.duplex == .full)
    }

    @Test func primaryInactiveAdapterIsRetainedWithoutSpeed() async throws {
        let text = try textFixture("ifconfig-en4-inactive.txt")
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: text, stderr: "") }
        let candidate = NetworkServiceInterface(name: "en4", kind: .ethernet, isActive: true, hasIPv4: true)
        let inventory = PrimaryNetworkInventory(primary: "en4", services: [candidate])
        let reading = await EthernetCollector(runner: runner, inventory: { inventory }, speed: { _ in 1e9 }).read()
        #expect(reading?.isPrimary == true)
        #expect(reading?.link.isActive == false)
        #expect(reading?.link.speed == nil)
    }

    @Test func registryAndDynamicStoreRemainUsableWhenIfconfigFails() async {
        let runner = FakeRunner { _, _ in ProcessOutput(status: 1, stdout: "", stderr: "unavailable") }
        let inventory = PrimaryNetworkInventory(primary: "en42", services: [ethernet])
        let reading = await EthernetCollector(runner: runner, inventory: { inventory }, speed: { _ in 1e9 }).read()
        #expect(reading?.isPrimary == true)
        #expect(reading?.link.isActive == true)
        #expect(reading?.link.speed == 1_000_000_000)
        #expect(reading?.link.duplex == nil)
    }

    @Test func inactiveSecondaryAdaptersNeedNoCommand() async {
        let runner = FakeRunner { _, _ in ProcessOutput(status: 1, stdout: "", stderr: "unexpected") }
        let candidate = NetworkServiceInterface(name: "en4", kind: .ethernet, isActive: false, hasIPv4: false)
        let inventory = PrimaryNetworkInventory(primary: "en0", services: [candidate, wifi])
        #expect(await EthernetCollector(runner: runner, inventory: { inventory }).read() == nil)
        #expect(runner.calls.isEmpty)
    }

    @Test(arguments: ["-en0", "en 0", "en0;id", "en0\n", "$(id)"])
    func invalidNamesNeverReachIfconfig(name: String) async {
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: "", stderr: "") }
        let candidate = NetworkServiceInterface(name: name, kind: .ethernet, isActive: nil, hasIPv4: true)
        let inventory = PrimaryNetworkInventory(primary: name, services: [candidate])
        #expect(await EthernetCollector(runner: runner, inventory: { inventory }).read() == nil)
        #expect(runner.calls.isEmpty)
    }
}
