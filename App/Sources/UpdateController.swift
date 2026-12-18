import Foundation
import Observation
import Sparkle

/// Keeps Sparkle's state and preferences shared by the menus and Settings.
@MainActor @Observable
final class UpdateController {
    let localBuild = LocalBuildUpdates()
    private(set) var canCheck = false
    private(set) var isAvailable = false
    private(set) var lastCheckDate: Date?
    let usesLocalBuild: Bool

    var automaticallyChecks = false {
        didSet {
            guard let updater = controller?.updater,
                  updater.automaticallyChecksForUpdates != automaticallyChecks
            else { return }
            updater.automaticallyChecksForUpdates = automaticallyChecks
        }
    }

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private let hasPublicKey: Bool

    init(bundle: Bundle = .main) {
        let netGuard = bundle.object(forInfoDictionaryKey: "GWNetGuard")
        usesLocalBuild = (netGuard as? String)?.uppercased() == "YES" || (netGuard as? Bool) == true
        let key = (bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        hasPublicKey = !key.isEmpty && !key.hasPrefix("$(")
    }

    /// Called after launch. Unconfigured and network-filter builds never instantiate Sparkle.
    func start() {
        guard !usesLocalBuild, hasPublicKey, controller == nil else { return }
        let created = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil
        )
        // Starting the updater directly lets a configuration failure stay unavailable without an alert.
        do {
            try created.updater.start()
        } catch {
            return
        }
        controller = created
        isAvailable = true
        let updater = created.updater
        observations = [
            updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            },
            updater.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            },
            updater.observe(\.lastUpdateCheckDate) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            },
        ]
        refresh()
    }

    func checkNow() {
        guard canCheck else { return }
        controller?.checkForUpdates(nil)
        refresh()
    }

    private func refresh() {
        guard let updater = controller?.updater else { return }
        canCheck = updater.canCheckForUpdates
        automaticallyChecks = updater.automaticallyChecksForUpdates
        lastCheckDate = updater.lastUpdateCheckDate
    }
}
