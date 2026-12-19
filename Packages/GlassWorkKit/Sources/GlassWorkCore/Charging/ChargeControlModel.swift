import Foundation
import Observation

/// The app's end of the helper connection, for charging.
public protocol ChargeHelperClient: AnyObject, Sendable {
    /// True when the helper did it. False covers a refused request and a lost connection alike.
    func setCharging(_ output: ChargeOutput) async -> Bool
    func disconnect()
}

/// Something the user should be told about charging.
public enum ChargeProblem: Sendable, Equatable {
    /// The helper did not carry out a request, so charging is back to normal.
    case helperFailed
}

/// Runs the charge engine while the limit is on, and tells the UI what is happening.
@MainActor
@Observable
public final class ChargeControlModel {
    /// Well inside the helper's 10 s watchdog, which this resets while charging is held.
    public static let holdingTick = 2.0
    /// Enough to catch the limit within a percent, which takes minutes to charge.
    public static let watchingTick = 10.0

    public private(set) var activity = ChargeActivity.idle
    public private(set) var capabilities: ChargeCapabilities
    public private(set) var helperState = FanHelperState.notInstalled
    public private(set) var problem: ChargeProblem?
    public private(set) var isToppingUp = false
    public private(set) var isDischarging = false

    public typealias SessionState = GlassWorkCore.SessionState.Charging
    @ObservationIgnored public var onSessionChange: (() -> Void)?
    public var sessionState: SessionState { SessionState(isToppingUp: engine.isToppingUp) }

    public func restore(_ state: SessionState) {
        if state.isToppingUp { startTopUp() } else { stopTopUp() }
    }

    @ObservationIgnored private var engine = ChargeEngine()
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let installer: FanHelperInstalling?
    @ObservationIgnored private let probe: () -> ChargeCapabilities
    @ObservationIgnored private let readBattery: @Sendable () async -> BatterySample?
    @ObservationIgnored private let connect: (@escaping @Sendable () -> Void) -> ChargeHelperClient?
    @ObservationIgnored private var client: ChargeHelperClient?
    /// What the helper last confirmed. Normal until the first request.
    @ObservationIgnored private var applied = ChargeOutput.normal
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var loopTick: Double?
    @ObservationIgnored private var lastPass: Task<Void, Never>?
    @ObservationIgnored private var isAsleep = false
    /// The settings the last pass was asked for, so unrelated changes to the file cost nothing.
    @ObservationIgnored private var seenSettings: ChargingSettings?
    @ObservationIgnored private var activityToken: NSObjectProtocol?
    /// Tells a lost connection from one this model already replaced.
    @ObservationIgnored private var connectionCount = 0

    public init(
        store: SettingsStore,
        installer: FanHelperInstalling?,
        probe: @escaping () -> ChargeCapabilities,
        readBattery: @escaping @Sendable () async -> BatterySample?,
        connect: @escaping (@escaping @Sendable () -> Void) -> ChargeHelperClient?
    ) {
        self.store = store
        self.installer = installer
        self.probe = probe
        self.readBattery = readBattery
        self.connect = connect
        capabilities = probe()
        helperState = installer?.state ?? .notInstalled
    }

    public var settings: ChargingSettings {
        store.settings.charging
    }

    /// Control needs the helper and a Mac whose firmware has a switch.
    public var canControl: Bool {
        helperState == .installed && capabilities.canLimit
    }

    public var isRunning: Bool {
        loop != nil
    }

    public func updateSettings(_ change: (inout ChargingSettings) -> Void) {
        store.update { change(&$0.charging) }
        settingsChanged()
    }

    /// For changes made anywhere else, including a hand edit of the settings file. Does nothing when the
    /// charging settings are the ones already seen.
    public func settingsChanged() {
        guard seenSettings != settings else { return }
        seenSettings = settings
        if !settings.isTopUpEnabled {
            engine.stopTopUp()
        }
        if !settings.isDischargeEnabled {
            engine.stopDischarge()
        }
        publish()
        Task { await step() }
    }

    public func refreshHelperState() {
        helperState = installer?.state ?? .notInstalled
        capabilities = probe()
    }

    public func install() {
        do {
            try installer?.install()
            helperState = installer?.state ?? .notInstalled
        } catch {
            // macOS reports a registration waiting for approval as an error.
            helperState = installer?.state ?? .notInstalled
            if helperState != .needsApproval {
                helperState = .failed(error.localizedDescription)
            }
        }
    }

    public func openApproval() {
        installer?.openApproval()
    }

    public func startTopUp() {
        guard settings.isTopUpEnabled else { return }
        engine.startTopUp()
        publish()
        Task { await step() }
    }

    public func stopTopUp() {
        engine.stopTopUp()
        publish()
        Task { await step() }
    }

    public func startDischarge() {
        guard settings.isDischargeEnabled, capabilities.canDischarge else { return }
        engine.startDischarge()
        publish()
        Task { await step() }
    }

    public func stopDischarge() {
        engine.stopDischarge()
        Task { await step() }
    }

    public func dismissProblem() {
        problem = nil
    }

    /// Starts watching at launch when the limit is on. Nothing is written until the battery reaches it.
    public func start() {
        refreshHelperState()
        seenSettings = settings
        Task { await step() }
    }

    /// Before sleep: discharging ends, and charging goes back to normal unless the user keeps the limit.
    public func willSleep() async {
        // Set before queueing, so a wake that comes while an older pass runs cannot be undone by this one.
        isAsleep = true
        stopLoop()
        await inOrder { [weak self] in
            guard let self else { return }
            let output = engine.willSleep(settings: settings, capabilities: capabilities)
            publish()
            await deliver(output)
        }
    }

    public func didWake() {
        isAsleep = false
        Task { await step() }
    }

    /// Closing the connection is what the helper waits for; it puts charging back on its own.
    public func prepareToQuit() {
        stopLoop()
        dropClient()
    }

    /// One pass of the engine. Public so tests can drive it without waiting for the timer.
    public func step() async {
        await inOrder { [weak self] in await self?.runStep() }
    }

    /// Passes run strictly one after another, so an older request can never land after a newer one.
    private func inOrder(_ pass: @escaping @MainActor () async -> Void) async {
        let previous = lastPass
        let next = Task { @MainActor in
            await previous?.value
            await pass()
        }
        lastPass = next
        await next.value
    }

    private func runStep() async {
        guard !isAsleep else { return }
        let battery = await readBattery()
        let output: ChargeOutput
        if canControl {
            output = engine.step(ChargeInput(
                percent: battery?.percent,
                isPluggedIn: battery.map { $0.isAdapterConnected ?? $0.isOnAC } ?? false,
                celsius: battery?.temperature,
                // macOS may call a battery charged below 100 %. A one-off top-up needs the full percentage.
                isFull: battery.map { $0.isCharged == true && $0.percent >= 100 } ?? false,
                isCharging: battery?.isCharging,
                settings: settings,
                capabilities: capabilities
            ))
        } else {
            engine.reset()
            output = .normal
        }
        publish()
        await deliver(output)
        if !output.isNormal {
            startLoop(every: Self.holdingTick)
        } else if canControl, settings.isEnabled {
            startLoop(every: Self.watchingTick)
        } else {
            stopLoop()
            dropClient()
        }
    }

    /// A held state is sent on every pass, which keeps the helper's watchdog from restoring it.
    private func deliver(_ output: ChargeOutput) async {
        guard !output.isNormal || !applied.isNormal else { return }
        let connection = connectedClient()
        if await connection?.setCharging(output) == true {
            applied = output
            problem = nil
        } else {
            helperFailed()
        }
    }

    private func connectedClient() -> ChargeHelperClient? {
        if client == nil {
            connectionCount += 1
            let number = connectionCount
            client = connect { [weak self] in
                Task { @MainActor in self?.connectionLost(number) }
            }
        }
        return client
    }

    /// The helper puts charging back when the connection ends, so the engine starts over from normal.
    private func connectionLost(_ number: Int) {
        guard number == connectionCount, client != nil else { return }
        client = nil
        applied = .normal
        if !engine.output.isNormal {
            engine.reset()
            publish()
        }
    }

    private func helperFailed() {
        problem = .helperFailed
        engine.reset()
        applied = .normal
        publish()
        dropClient()
    }

    private func dropClient() {
        client?.disconnect()
        client = nil
    }

    private func publish() {
        let changed = isToppingUp != engine.isToppingUp
        activity = engine.activity
        isToppingUp = engine.isToppingUp
        isDischarging = engine.isDischarging
        if changed { onSessionChange?() }
    }

    private func startLoop(every seconds: Double) {
        guard loop == nil || loopTick != seconds else { return }
        loop?.cancel()
        loopTick = seconds
        // App Nap could delay a held pass past the helper's watchdog while the screen is off.
        if seconds == Self.holdingTick, activityToken == nil {
            activityToken = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Charge limit"
            )
        } else if seconds != Self.holdingTick {
            endActivity()
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                await self?.step()
            }
        }
    }

    private func stopLoop() {
        loop?.cancel()
        loop = nil
        loopTick = nil
        endActivity()
    }

    private func endActivity() {
        if let activityToken {
            ProcessInfo.processInfo.endActivity(activityToken)
        }
        activityToken = nil
    }
}
