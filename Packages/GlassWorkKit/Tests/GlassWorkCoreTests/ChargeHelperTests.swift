import Foundation
@testable import GlassWorkCore
import Testing

/// Keys of a Mac with both switches, as `FakeSMC` holds them.
func chargingSMC(_ keys: [String: SMCClient.Value] = newerChargeKeys) -> FakeSMC {
    let smc = FakeSMC(fans: 0, hasTestKey: false)
    for (key, value) in keys {
        smc.set(key, value)
    }
    return smc
}

struct ChargeHelperServiceTests {
    @Test func onlyTheListedValuesMayBeWritten() {
        #expect(ChargeHelperService.isAllowedWrite("CHTE", bytes: [1, 0, 0, 0]))
        #expect(ChargeHelperService.isAllowedWrite("CHIE", bytes: [8]))
        #expect(ChargeHelperService.isAllowedWrite("CH0B", bytes: [2]))
        #expect(!ChargeHelperService.isAllowedWrite("CHTE", bytes: [2, 0, 0, 0]))
        #expect(!ChargeHelperService.isAllowedWrite("CHIE", bytes: [1]))
        #expect(!ChargeHelperService.isAllowedWrite("CHLT", bytes: [80, 1, 5]))
        #expect(!ChargeHelperService.isAllowedWrite("F0Md", bytes: [1]))
    }

    @Test func pausingWritesCHTE() {
        let smc = chargingSMC()
        let marker = MemoryChargeHoldMarker()
        let service = ChargeHelperService(smc: smc, marker: marker) { _ in }
        #expect(service.apply(ChargeOutput(allowsCharging: false, adapterOn: true)))
        #expect(smc.read("CHTE")?.bytes == [1, 0, 0, 0])
        #expect(smc.writtenKeys == ["CHTE"])
        #expect(service.isHeld && marker.isSet)

        #expect(service.apply(.normal))
        #expect(smc.read("CHTE")?.bytes == [0, 0, 0, 0])
        #expect(!service.isHeld && !marker.isSet)
    }

    @Test func dischargeWritesCHIE() {
        let smc = chargingSMC(ThisMac.keys)
        let service = ChargeHelperService(smc: smc) { _ in }
        #expect(service.apply(ChargeOutput(allowsCharging: true, adapterOn: false)))
        #expect(smc.read("CHIE")?.bytes == [8])
        #expect(service.restoreNormal())
        #expect(smc.read("CHIE")?.bytes == [0])
    }

    @Test func olderKeysMoveTogether() {
        let smc = chargingSMC(olderChargeKeys)
        let service = ChargeHelperService(smc: smc) { _ in }
        #expect(service.apply(ChargeOutput(allowsCharging: false, adapterOn: true)))
        #expect(smc.read("CH0B")?.bytes == [2] && smc.read("CH0C")?.bytes == [2])
    }

    @Test func aSwitchThisMacLacksIsRefusedWithoutWriting() {
        let smc = chargingSMC(ThisMac.keys)
        let service = ChargeHelperService(smc: smc) { _ in }
        #expect(!service.apply(ChargeOutput(allowsCharging: false, adapterOn: true)))
        #expect(smc.writtenKeys.isEmpty)
    }

    @Test func restoringWhatIsNormalWritesNothing() {
        let smc = chargingSMC()
        let service = ChargeHelperService(smc: smc) { _ in }
        #expect(service.restoreNormal())
        #expect(smc.writtenKeys.isEmpty)
    }

    @Test func aWriteTheSMCIgnoresFails() {
        let smc = chargingSMC()
        smc.ignored = ["CHTE"]
        let service = ChargeHelperService(smc: smc, attempts: 3) { _ in }
        #expect(!service.apply(ChargeOutput(allowsCharging: false, adapterOn: true)))
        #expect(smc.writtenKeys.count == 3)
    }

    @Test func restoreTriesTheChargeSwitchEvenWhenTheAdapterFails() {
        let smc = chargingSMC()
        smc.set("CHTE", .init(type: "ui32", bytes: [1, 0, 0, 0]))
        smc.set("CHIE", .init(type: "hex_", bytes: [8]))
        smc.ignored = ["CHIE"]
        let service = ChargeHelperService(smc: smc, attempts: 1) { _ in }
        #expect(!service.restoreNormal())
        #expect(smc.read("CHTE")?.bytes == [0, 0, 0, 0])
    }

    @Test func noMarkMeansNoHold() {
        let smc = chargingSMC()
        let marker = MemoryChargeHoldMarker()
        marker.fails = true
        let service = ChargeHelperService(smc: smc, marker: marker) { _ in }
        #expect(!service.apply(ChargeOutput(allowsCharging: false, adapterOn: true)))
        #expect(smc.writtenKeys.isEmpty)
    }

    @Test func restoreFindsASwitchThatWasUnreadableAtLaunch() {
        let smc = chargingSMC([:])
        let service = ChargeHelperService(smc: smc) { _ in }
        #expect(service.capabilities == .none)
        smc.set("CHIE", .init(type: "hex_", bytes: [8]))
        #expect(service.restoreNormal())
        #expect(smc.read("CHIE")?.bytes == [0])
    }

    @Test func aSwitchThatVanishesIsNotCountedAsRestored() {
        let smc = chargingSMC()
        let service = ChargeHelperService(smc: smc) { _ in }
        smc.set("CHTE", nil)
        #expect(!service.restoreNormal())
    }

    @Test func theMarkerLivesInAFile() {
        let url = FileManager.default.temporaryDirectory.appending(path: "charge-marker-\(UUID().uuidString)")
        let marker = FileChargeHoldMarker(url: url)
        #expect(!marker.isSet)
        marker.set(true)
        #expect(FileChargeHoldMarker(url: url).isSet)
        marker.set(false)
        #expect(!marker.isSet)
    }
}

/// The failsafe, through the real XPC path with an in-process listener.
struct ChargeHelperXPCTests {
    private final class Clock: @unchecked Sendable {
        // @unchecked: guarded by `lock`.
        private let lock = NSLock()
        private var value: TimeInterval = 0

        var time: TimeInterval {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private final class Harness: @unchecked Sendable {
        // @unchecked: everything is set once in init.
        let smc: FakeSMC
        let server: FanHelperServer
        let listener = NSXPCListener.anonymous()
        let clock = Clock()
        let queue = DispatchQueue(label: "test.charging")

        init(keys: [String: SMCClient.Value] = newerChargeKeys, marker: ChargeHoldMarker = MemoryChargeHoldMarker()) {
            smc = chargingSMC(keys)
            let clock = clock
            server = FanHelperServer(
                service: FanHelperService(smc: smc) { _ in },
                charging: ChargeHelperService(smc: smc, marker: marker) { _ in },
                queue: queue,
                requirement: nil,
                acceptsUnsigned: true,
                now: { clock.time }
            )
            listener.delegate = server
            listener.resume()
        }

        func connect() -> FanHelperConnection {
            FanHelperConnection(connection: NSXPCConnection(listenerEndpoint: listener.endpoint)) {}
        }
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private let paused = ChargeOutput(allowsCharging: false, adapterOn: true)
    private let onBattery = ChargeOutput(allowsCharging: true, adapterOn: false)

    @Test func requestsReachTheSMC() async {
        let harness = Harness()
        let client = harness.connect()
        #expect(await client.setCharging(paused))
        #expect(harness.smc.read("CHTE")?.bytes == [1, 0, 0, 0])
        // The fan heartbeat speaks for the fans only.
        #expect(await client.heartbeat() == false)
        client.disconnect()
    }

    @Test func theClientGoingAwayRestoresCharging() async {
        let harness = Harness()
        let client = harness.connect()
        #expect(await client.setCharging(ChargeOutput(allowsCharging: false, adapterOn: false)))
        #expect(harness.smc.read("CHIE")?.bytes == [8])

        client.disconnect()

        await waitUntil { harness.smc.read("CHIE")?.bytes == [0] }
        #expect(harness.smc.read("CHIE")?.bytes == [0])
        #expect(harness.smc.read("CHTE")?.bytes == [0, 0, 0, 0])
    }

    @Test func silenceEndsRunningFromTheBatteryAfterTenSeconds() async {
        let harness = Harness()
        let client = harness.connect()
        #expect(await client.setCharging(onBattery))

        harness.clock.time = 9
        #expect(await client.setCharging(onBattery))
        harness.clock.time = 15
        harness.queue.sync { harness.server.checkWatchdog() }
        #expect(harness.smc.read("CHIE")?.bytes == [8])

        harness.clock.time = 19.5
        harness.queue.sync { harness.server.checkWatchdog() }
        #expect(harness.smc.read("CHIE")?.bytes == [0])
        client.disconnect()
    }

    @Test func aPausedChargeLastsADayOfSilence() async {
        let harness = Harness()
        let client = harness.connect()
        #expect(await client.setCharging(paused))

        harness.clock.time = 8 * 60 * 60
        harness.queue.sync { harness.server.checkWatchdog() }
        #expect(harness.smc.read("CHTE")?.bytes == [1, 0, 0, 0])

        harness.clock.time = 24 * 60 * 60 + 1
        harness.queue.sync { harness.server.checkWatchdog() }
        #expect(harness.smc.read("CHTE")?.bytes == [0, 0, 0, 0])
        client.disconnect()
    }

    @Test func fanHeartbeatsDoNotKeepTheBatteryHeld() async {
        let harness = Harness()
        let charge = harness.connect()
        let fans = harness.connect()
        #expect(await charge.setCharging(onBattery))

        harness.clock.time = 11
        #expect(await fans.heartbeat() == false)
        harness.queue.sync { harness.server.checkWatchdog() }
        #expect(harness.smc.read("CHIE")?.bytes == [0])
        charge.disconnect()
        fans.disconnect()
    }

    @Test func theHoldingConnectionLeavingRestoresChargingWhileFansStay() async {
        let harness = Harness()
        let charge = harness.connect()
        let fans = harness.connect()
        #expect(await fans.heartbeat() == false)
        #expect(await charge.setCharging(paused))

        charge.disconnect()

        await waitUntil { harness.smc.read("CHTE")?.bytes == [0, 0, 0, 0] }
        #expect(harness.smc.read("CHTE")?.bytes == [0, 0, 0, 0])
        fans.disconnect()
    }

    @Test func sleepPutsTheAdapterBackAndKeepsAPause() async {
        let harness = Harness()
        let client = harness.connect()
        #expect(await client.setCharging(ChargeOutput(allowsCharging: false, adapterOn: false)))

        harness.server.systemWillSleep()

        #expect(harness.smc.read("CHIE")?.bytes == [0])
        #expect(harness.smc.read("CHTE")?.bytes == [1, 0, 0, 0])
        // Now only a pause: the long silence limit applies.
        harness.clock.time = 60
        harness.queue.sync { harness.server.checkWatchdog() }
        #expect(harness.smc.read("CHTE")?.bytes == [1, 0, 0, 0])
        client.disconnect()
    }

    @Test func normalChargingIsNotWatched() async {
        let harness = Harness()
        let client = harness.connect()
        #expect(await client.setCharging(.normal))
        harness.smc.set("CHTE", .init(type: "ui32", bytes: [1, 0, 0, 0]))
        harness.clock.time = 30
        harness.queue.sync { harness.server.checkWatchdog() }
        // Another tool's pause is left alone once GlassWork holds nothing.
        #expect(harness.smc.read("CHTE")?.bytes == [1, 0, 0, 0])
        client.disconnect()
    }

    @Test func aRestartUndoesAHoldThisHelperLeft() {
        let marker = MemoryChargeHoldMarker(isSet: true)
        let harness = Harness(marker: marker)
        harness.smc.set("CHTE", .init(type: "ui32", bytes: [1, 0, 0, 0]))
        harness.server.start()
        harness.queue.sync {}
        #expect(harness.smc.read("CHTE")?.bytes == [0, 0, 0, 0])
        #expect(!marker.isSet)
    }

    @Test func aRestartLeavesAnotherToolsPauseAlone() {
        let harness = Harness()
        harness.smc.set("CHTE", .init(type: "ui32", bytes: [1, 0, 0, 0]))
        harness.server.start()
        harness.queue.sync {}
        #expect(harness.smc.read("CHTE")?.bytes == [1, 0, 0, 0])
    }

    @Test func anImpossibleRequestComesBackFalse() async {
        let harness = Harness(keys: ThisMac.keys)
        let client = harness.connect()
        #expect(await client.setCharging(paused) == false)
        #expect(harness.smc.writtenKeys.isEmpty)
        client.disconnect()
    }
}

private final class FakeChargeClient: ChargeHelperClient, @unchecked Sendable {
    // @unchecked: tests run on the main actor, one call at a time.
    private(set) var requests: [ChargeOutput] = []
    private(set) var disconnects = 0
    var fails = false

    func setCharging(_ output: ChargeOutput) async -> Bool {
        requests.append(output)
        return !fails
    }

    func disconnect() {
        disconnects += 1
    }
}

@MainActor
private final class StubInstaller: FanHelperInstalling {
    var state = FanHelperState.installed

    func install() throws {}
    func uninstall() async throws {}
    func openApproval() {}
    func connect(onLost _: @escaping @Sendable () -> Void) -> FanHelperClient? {
        nil
    }
}

@MainActor
struct ChargeControlModelTests {
    private final class Reading: @unchecked Sendable {
        // @unchecked: tests run on the main actor.
        var battery: BatterySample? = BatterySample(
            charge: 0.8, isCharging: false, isOnAC: true, temperature: 30, isAdapterConnected: true
        )
    }

    private func makeModel(
        reading: Reading = Reading(),
        client: FakeChargeClient = FakeChargeClient(),
        installer: StubInstaller = StubInstaller(),
        keys: [String: SMCClient.Value] = newerChargeKeys,
        isEnabled: Bool = true
    ) -> ChargeControlModel {
        let file = SettingsFile(
            url: FileManager.default.temporaryDirectory
                .appending(path: "GlassWorkCharge-\(UUID().uuidString)/settings.json")
        )
        let store = SettingsStore(file: file)
        store.update { $0.charging.isEnabled = isEnabled }
        return ChargeControlModel(
            store: store,
            installer: installer,
            probe: { chargeCapabilities(keys) },
            readBattery: { reading.battery },
            connect: { _ in client }
        )
    }

    @Test func restoredTopUpPublishesImmediatelyAndEndsAtFull() async {
        let reading = Reading()
        let model = makeModel(reading: reading)
        model.updateSettings { $0.isTopUpEnabled = true }
        var changes = 0
        model.onSessionChange = { changes += 1 }
        model.restore(.init(isToppingUp: true))
        #expect(model.sessionState.isToppingUp)
        #expect(changes == 1)
        await model.step()
        #expect(model.isToppingUp)
        reading.battery?.charge = 0.99
        reading.battery?.isCharged = true
        await model.step()
        #expect(model.isToppingUp)
        reading.battery?.charge = 1
        await model.step()
        #expect(!model.sessionState.isToppingUp)
        #expect(changes == 2)
        model.restore(.init(isToppingUp: true))
        model.restore(.init())
        #expect(!model.isToppingUp)
        model.prepareToQuit()
    }

    @Test func pausesAtTheLimit() async {
        let client = FakeChargeClient()
        let model = makeModel(client: client)
        await model.step()
        #expect(client.requests == [ChargeOutput(allowsCharging: false, adapterOn: true)])
        #expect(model.activity == .holding(limit: 80))
        #expect(model.isRunning)
        model.prepareToQuit()
    }

    @Test func belowTheLimitNothingIsSent() async {
        let reading = Reading()
        reading.battery?.charge = 0.5
        let client = FakeChargeClient()
        let model = makeModel(reading: reading, client: client)
        await model.step()
        #expect(client.requests.isEmpty)
        #expect(model.activity == .charging(limit: 80))
        model.prepareToQuit()
    }

    @Test func turningItOffRestoresNormalAndLetsGo() async {
        let client = FakeChargeClient()
        let model = makeModel(client: client)
        await model.step()
        model.updateSettings { $0.isEnabled = false }
        await model.step()
        #expect(client.requests.last == .normal)
        #expect(client.disconnects >= 1)
        #expect(!model.isRunning)
        #expect(model.activity == .idle)
    }

    @Test func withoutTheHelperNothingIsSent() async {
        let installer = StubInstaller()
        installer.state = .notInstalled
        let client = FakeChargeClient()
        let model = makeModel(client: client, installer: installer)
        await model.step()
        #expect(client.requests.isEmpty)
        #expect(!model.canControl)
    }

    @Test func aFailedRequestIsReported() async {
        let client = FakeChargeClient()
        client.fails = true
        let model = makeModel(client: client)
        await model.step()
        #expect(model.problem == .helperFailed)
        #expect(model.activity == .idle)
        model.prepareToQuit()
    }

    @Test func sleepRestoresNormalCharging() async {
        let client = FakeChargeClient()
        let model = makeModel(client: client)
        await model.step()
        await model.willSleep()
        #expect(client.requests.last == .normal)
        #expect(!model.isRunning)
        // Nothing runs until the Mac wakes.
        await model.step()
        #expect(client.requests.count == 2)
        model.didWake()
        await model.step()
        #expect(client.requests.last == ChargeOutput(allowsCharging: false, adapterOn: true))
        model.prepareToQuit()
    }

    @Test func dischargeIsOfferedOnlyWhenSwitchedOn() async {
        let reading = Reading()
        reading.battery?.charge = 0.9
        let client = FakeChargeClient()
        let model = makeModel(reading: reading, client: client)
        model.startDischarge()
        await model.step()
        #expect(!model.isDischarging)
        model.updateSettings { $0.isDischargeEnabled = true }
        model.startDischarge()
        await model.step()
        #expect(model.isDischarging)
        #expect(client.requests.last == ChargeOutput(allowsCharging: true, adapterOn: false))
        model.prepareToQuit()
    }
}
