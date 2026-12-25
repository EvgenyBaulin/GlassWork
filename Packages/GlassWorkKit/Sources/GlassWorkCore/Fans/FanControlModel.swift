import Foundation
import Observation

/// Seconds that keep counting through sleep, unlike uptime, so a nap cannot look like a short pause.
public enum FanClock {
    private static let origin = ContinuousClock.now

    @Sendable public static func now() -> TimeInterval {
        let elapsed = ContinuousClock.now - origin
        return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    }
}

/// The app's end of the helper connection.
public protocol FanHelperClient: AnyObject, Sendable {
    /// True when the helper did it. False covers a refused command and a lost connection alike.
    func send(_ command: FanCommand) async -> Bool
    func heartbeat() async -> Bool
    func disconnect()
}

public enum FanHelperState: Sendable, Equatable {
    case notInstalled, needsApproval, installing, installed
    case failed(String)
}

/// Reads sensors for the fan loop, which must keep running when the monitor pauses for a locked screen.
public actor FanSensorSource {
    private lazy var reader = SensorReader()

    public init() {}

    public func sample() -> SensorSample? {
        reader?.sample()
    }
}

/// Installing and removing the helper. Nothing happens unless the user presses a button.
@MainActor
public protocol FanHelperInstalling: AnyObject {
    var state: FanHelperState { get }
    func install() throws
    func uninstall() async throws
    func openApproval()
    /// Nil when this build cannot talk to the helper, for example when it is unsigned.
    func connect(onLost: @escaping @Sendable () -> Void) -> FanHelperClient?
}

/// Runs the fan engine while a mode other than Auto is on, and tells the UI what is happening.
@MainActor
@Observable
public final class FanControlModel {
    /// Well inside the helper's 10 s watchdog. Sets the rate of the failsafe check too.
    public static let tick = 2.0

    public private(set) var mode = FanMode.auto
    /// A curve is on, but the Mac is cool, so the system runs the fans.
    public private(set) var isWithSystem = false
    public private(set) var notice: FanNotice?
    public private(set) var helperState = FanHelperState.notInstalled

    /// Called once when the failsafe switches to Max, with the temperature that caused it.
    @ObservationIgnored public var onFailsafe: ((Double) -> Void)?

    public typealias SessionState = GlassWorkCore.SessionState.Fans
    @ObservationIgnored public var onSessionChange: (() -> Void)?
    @ObservationIgnored private var manualMode = FanMode.auto

    public var sessionState: SessionState { SessionState(mode: manualMode) }

    public func restore(_ state: SessionState) { select(state.mode) }

    @ObservationIgnored private var engine = FanEngine()
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let installer: FanHelperInstalling?
    @ObservationIgnored private let readSensors: @Sendable () async -> SensorSample?
    @ObservationIgnored private let isOnAC: () -> Bool
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private var client: FanHelperClient?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastPass: Task<Void, Never>?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var wasControlEnabled = false

    public init(
        store: SettingsStore,
        installer: FanHelperInstalling?,
        readSensors: @escaping @Sendable () async -> SensorSample?,
        isOnAC: @escaping () -> Bool,
        now: @escaping () -> TimeInterval = FanClock.now
    ) {
        self.store = store
        self.installer = installer
        self.readSensors = readSensors
        self.isOnAC = isOnAC
        self.now = now
        refreshHelperState()
        observeControlSetting()
    }

    /// Consent can be withdrawn by any settings change: a file edit, a restored backup, an undo.
    private func observeControlSetting() {
        let isEnabled = withObservationTracking {
            store.settings.fans.isControlEnabled
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeControlSetting() }
        }
        // Only the withdrawal: other settings changes must not dismiss a notice or create a session change.
        if wasControlEnabled, !isEnabled {
            stopLoop()
            select(.auto)
        }
        wasControlEnabled = isEnabled
    }

    /// Control needs the helper and the user's consent; everything else is read-only.
    public var canControl: Bool {
        helperState == .installed && store.settings.fans.isControlEnabled
    }

    public var isRunning: Bool {
        loop != nil
    }

    public var settings: FanSettings {
        store.settings.fans
    }

    public func updateSettings(_ change: (inout FanSettings) -> Void) {
        store.update { change(&$0.fans) }
    }

    /// Applies the saved launch mode. Auto, the default, leaves the fans alone.
    public func applyLaunchMode() {
        refreshHelperState()
        let launchMode = store.settings.fans.launchMode
        if launchMode != .auto {
            select(launchMode)
        }
    }

    public func refreshHelperState() {
        let wasWaiting = helperState == .needsApproval
        helperState = installer?.state ?? .notInstalled
        // The user asked for control before approving, so approval finishes that request.
        if wasWaiting, helperState == .installed {
            store.update { $0.fans.isControlEnabled = true }
        }
    }

    public func select(_ newMode: FanMode) {
        guard canControl || newMode == .auto else { return }
        manualMode = newMode
        engine.select(newMode)
        onSessionChange?()
        publish()
        Task { await step() }
    }

    public func toggleMax() {
        guard canControl else { return }
        engine.toggleMax()
        manualMode = engine.mode
        onSessionChange?()
        publish()
        Task { await step() }
    }

    public func dismissNotice() {
        engine.dismissNotice()
        publish()
    }

    /// Turning control off hands the fans back but keeps the helper installed.
    public func setControlEnabled(_ isEnabled: Bool) {
        store.update { $0.fans.isControlEnabled = isEnabled }
        if !isEnabled {
            select(.auto)
        }
    }

    public func install() {
        do {
            try installer?.install()
            helperState = installer?.state ?? .notInstalled
            if helperState == .installed {
                store.update { $0.fans.isControlEnabled = true }
            }
        } catch {
            // macOS reports a registration waiting for approval as an error.
            refreshHelperState()
            if helperState != .needsApproval {
                helperState = .failed(error.localizedDescription)
            }
        }
    }

    public func openApproval() {
        installer?.openApproval()
    }

    /// Stops waiting for approval. The registration made by `install()` is removed again, so no half-installed
    /// helper stays behind, and the panel goes back to the not-installed state.
    public func cancelInstall() async {
        guard helperState == .needsApproval || helperState == .installing else { return }
        // The helper never ran, so there is nothing to hand back; a failed removal only leaves it unapproved.
        try? await installer?.uninstall()
        store.update { $0.fans.isControlEnabled = false }
        helperState = installer?.state ?? .notInstalled
        if helperState == .needsApproval || helperState == .installing {
            helperState = .notInstalled
        }
    }

    public func uninstall() async {
        manualMode = .auto
        engine.select(.auto)
        onSessionChange?()
        publish()
        await step()
        do {
            try await installer?.uninstall()
            dropClient()
            store.update { $0.fans.isControlEnabled = false }
            refreshHelperState()
        } catch {
            helperState = .failed(error.localizedDescription)
        }
    }

    public func willSleep() async {
        await inOrder { [weak self] in
            guard let self else { return }
            let commands = engine.willSleep()
            publish()
            await deliver(commands)
            // A wake that came during the handback has already asked for the loop.
            if engine.resumeTime == nil {
                stopLoop()
            }
        }
    }

    public func didWake() {
        engine.didWake(at: now())
        publish()
        if engine.resumeTime != nil {
            startLoop()
        }
    }

    /// One pass of the engine. Public so tests can drive it without waiting for the timer.
    public func step() async {
        await inOrder { [weak self] in await self?.runStep() }
    }

    /// Passes run strictly one after another. Otherwise a batch of low targets still being sent
    /// could reach a fan after a newer Max, and the engine would never send Max to it again.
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
        let sample = await readSensors()
        if !store.settings.fans.isControlEnabled, engine.mode != .auto || engine.resumeTime != nil {
            engine.select(.auto)
        }
        seedCustomTarget(from: sample)
        let commands = engine.step(FanEngineInput(
            time: now(),
            sample: sample,
            isOnAC: isOnAC(),
            settings: store.settings.fans
        ))
        publish()
        await deliver(commands)
        if engine.isActive || engine.resumeTime != nil {
            startLoop()
            // Nothing outstanding means nothing to lose: the wait after a wake holds no fans.
            if client != nil, await client?.heartbeat() == false, engine.holdsFans {
                helperWentAway()
            }
        } else {
            stopLoop()
        }
    }

    /// A first visit to Custom holds today's speed. Without a target the fans would drop to minimum.
    private func seedCustomTarget(from sample: SensorSample?) {
        guard engine.mode == .custom, store.settings.fans.customRPM == 0,
              let average = sample?.averageFanRPM, average > 0
        else { return }
        store.update { $0.fans.customRPM = average.rounded() }
    }

    private func deliver(_ commands: [FanCommand]) async {
        guard !commands.isEmpty else { return }
        let connection = connectedClient()
        for command in commands {
            if command.action != .auto, !store.settings.fans.isControlEnabled { break }
            if await connection?.send(command) != true {
                helperWentAway()
                return
            }
        }
    }

    private func connectedClient() -> FanHelperClient? {
        if client == nil {
            client = installer?.connect { [weak self] in
                Task { @MainActor in self?.helperWentAway() }
            }
        }
        return client
    }

    /// The helper restores Auto on its own when the connection ends, so dropping it is enough.
    private func helperWentAway() {
        engine.helperLost()
        publish()
        dropClient()
        stopLoop()
    }

    private func dropClient() {
        client?.disconnect()
        client = nil
    }

    private func publish() {
        let oldNotice = notice
        mode = engine.mode
        if mode == .auto {
            switch engine.notice {
            case .returnedToAuto(.helperLost), .returnedToAuto(.sensorLost):
                if manualMode != .auto {
                    manualMode = .auto
                    onSessionChange?()
                }
            default: break
            }
        }
        isWithSystem = engine.isWithSystem
        notice = engine.notice
        if case let .failsafeMax(celsius, _) = notice, notice != oldNotice {
            onFailsafe?(celsius)
        }
    }

    private func startLoop() {
        guard loop == nil else { return }
        // App Nap could delay the loop past the helper's watchdog while the screen is off.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Fan control"
        )
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.tick))
                guard !Task.isCancelled else { return }
                await self?.step()
            }
        }
    }

    private func stopLoop() {
        loop?.cancel()
        loop = nil
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
        }
        activity = nil
    }
}
