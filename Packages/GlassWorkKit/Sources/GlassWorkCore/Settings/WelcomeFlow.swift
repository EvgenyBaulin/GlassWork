import Observation

/// The four steps of the first run: where the user is, what was ticked, and what leaving them changes.
@MainActor
@Observable
public final class WelcomeFlow {
    public enum Step: Int, CaseIterable, Sendable {
        case welcome = 1
        case sets, access, done
    }

    public private(set) var step: Step = .welcome
    public var sets: Set<OnboardingSet>
    public var launchAtLogin: Bool

    private let store: SettingsStore
    private let setLaunchAtLogin: (Bool) -> Void
    /// The modules as the welcome found them, so that unticking a card after going back takes it away again.
    private let initialModules: [ModuleSettings]
    private var appliedSets: Set<OnboardingSet> = []

    /// A first run starts with "My Mac" and launch at login ticked. Shown again later, it starts from what
    /// is in effect, so that clicking through it changes nothing.
    public init(store: SettingsStore, isLaunchAtLoginOn: Bool, setLaunchAtLogin: @escaping (Bool) -> Void) {
        self.store = store
        self.setLaunchAtLogin = setLaunchAtLogin
        let isFirstRun = !store.settings.welcomeCompleted
        sets = isFirstRun ? [.mac] : []
        launchAtLogin = isFirstRun || isLaunchAtLoginOn
        initialModules = store.settings.modules
    }

    /// Whether anything that was ticked asks macOS for something. Without it the access step is left out.
    public var needsAccess: Bool {
        !permissions.isEmpty
    }

    public var permissions: Set<Permission> {
        OnboardingSet.permissions(of: sets, in: store.settings)
    }

    public func next() {
        switch step {
        case .welcome: step = .sets
        case .sets:
            apply()
            step = needsAccess ? .access : .done
        case .access: step = .done
        case .done: break
        }
    }

    public func back() {
        switch step {
        case .welcome: break
        case .sets: step = .welcome
        case .access: step = .sets
        case .done: step = needsAccess ? .access : .sets
        }
    }

    /// Leaves early. Launch at login stays as it is: the user has not seen its checkbox.
    public func skip() {
        store.update { $0.welcomeCompleted = true }
    }

    /// Leaves from the last step, where the launch at login checkbox is.
    public func finish() {
        guard step == .done else { return skip() }
        setLaunchAtLogin(launchAtLogin)
        store.update { $0.welcomeCompleted = true }
    }

    /// One change, so a single undo takes the whole choice back.
    private func apply() {
        let chosen = sets
        let removed = appliedSets.subtracting(chosen)
        let initial = initialModules
        store.update { settings in
            for id in removed.flatMap(\.modules) {
                guard let was = initial.first(where: { $0.id == id }) else { continue }
                settings.update(id) { $0.mode = was.mode }
            }
            OnboardingSet.apply(chosen, to: &settings)
        }
        appliedSets = chosen
    }
}
