import Foundation
import NetGuardCore
import NetworkExtension
import Observation
import os
import SystemExtensions

/// Activates the network filter system extension and enables its `NEFilterManager` configuration.
@MainActor @Observable
final class ExtensionInstaller {
    enum Status: Equatable {
        /// Not loaded yet (until the first `refreshStatus()` completes); the UI reports no problem.
        case unknown
        case notInstalled, awaitingApproval, installed
        case failed(String)
    }

    private(set) var status: Status = .unknown
    /// `NEFilterManager.isEnabled` as last loaded (the user can switch the filter off in System Settings).
    private(set) var filterEnabled = false

    @ObservationIgnored private let filterIdentifier: String
    @ObservationIgnored private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork", category: "netguard")
    @ObservationIgnored private var delegate: RequestDelegate?

    @ObservationIgnored private var changeTask: Task<Void, Never>?

    init(filterIdentifier: String) {
        self.filterIdentifier = filterIdentifier
    }

    /// Re-reads the configuration whenever it changes, e.g. when the user switches the filter off in
    /// System Settings.
    func observeChanges() {
        guard changeTask == nil else { return }
        changeTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NEFilterConfigurationDidChange) {
                guard let self else { return }
                log.info("installer: filter configuration changed")
                await refreshStatus()
            }
        }
    }

    /// Submits an activation request. A newer bundled version replaces the installed one.
    func install() {
        let request = OSSystemExtensionRequest.activationRequest(
            forExtensionWithIdentifier: filterIdentifier,
            queue: .main
        )
        let delegate = RequestDelegate { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        self.delegate = delegate
        request.delegate = delegate
        OSSystemExtensionManager.shared.submitRequest(request)
        log.info("installer: activation requested")
    }

    /// Reads the saved filter configuration to learn the state at launch.
    func refreshStatus() async {
        let manager = NEFilterManager.shared()
        do {
            try await manager.loadFromPreferences()
            filterEnabled = manager.isEnabled
            if manager.providerConfiguration != nil {
                status = .installed
            } else if status != .awaitingApproval {
                status = .notInstalled
            }
        } catch {
            log.error("installer: loading filter preferences failed")
            status = .failed(error.localizedDescription)
        }
    }

    private func handle(_ event: RequestDelegate.Event) {
        switch event {
        case .needsApproval:
            log.info("installer: awaiting user approval")
            status = .awaitingApproval
        case let .finished(result):
            log.info("installer: activation finished (\(result.rawValue, privacy: .public))")
            delegate = nil
            Task { await enableFilter() }
        case let .failed(message):
            log.error("installer: activation failed")
            delegate = nil
            status = .failed(message)
        }
    }

    /// Saves the configuration enabled (also turns a filter switched off in System Settings back on).
    func enableFilter() async {
        let manager = NEFilterManager.shared()
        do {
            try await manager.loadFromPreferences()
            let configuration = NEFilterProviderConfiguration()
            configuration.filterSockets = true
            configuration.filterPackets = false
            manager.providerConfiguration = configuration
            manager.localizedDescription = "GlassWork"
            manager.isEnabled = true
            try await manager.saveToPreferences()
            filterEnabled = manager.isEnabled
            status = .installed
            log.info("installer: filter configuration saved")
        } catch {
            log.error("installer: saving filter configuration failed")
            status = .failed(error.localizedDescription)
        }
    }
}

/// Called on the request's queue (main); kept nonisolated so the Objective-C protocol conformance
/// does not depend on actor isolation.
private final class RequestDelegate: NSObject, OSSystemExtensionRequestDelegate, Sendable {
    enum Event: Sendable {
        case needsApproval
        case finished(OSSystemExtensionRequest.Result)
        case failed(String)
    }

    private let onEvent: @Sendable (Event) -> Void

    init(onEvent: @escaping @Sendable (Event) -> Void) {
        self.onEvent = onEvent
    }

    func request(
        _: OSSystemExtensionRequest,
        actionForReplacingExtension _: OSSystemExtensionProperties,
        withExtension _: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        .replace
    }

    func requestNeedsUserApproval(_: OSSystemExtensionRequest) {
        onEvent(.needsApproval)
    }

    func request(_: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        onEvent(.finished(result))
    }

    func request(_: OSSystemExtensionRequest, didFailWithError error: any Error) {
        onEvent(.failed(error.localizedDescription))
    }
}
