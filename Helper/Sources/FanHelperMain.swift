import Foundation
import GlassWorkCore

/// LaunchDaemon that changes fan speed and charging for GlassWork. It accepts commands from the signed app
/// and gives fans and charging back to the system whenever the app is gone.
@main
enum FanHelperMain {
    /// Present while the helper holds charging, so a restart after a crash knows to undo it. Root-only directory.
    private static let chargeMarker = URL(filePath: "/private/var/db/\(FanHelperIdentity.helperIdentifier).charging")

    static func main() {
        guard let writer = SMCWriter() else { exit(EXIT_FAILURE) }
        let smc = DeadlineSMCAccess(base: writer)
        let server = FanHelperServer(
            service: FanHelperService(smc: smc),
            charging: ChargeHelperService(smc: smc, marker: FileChargeHoldMarker(url: chargeMarker)),
            queue: DispatchQueue(label: FanHelperIdentity.helperIdentifier),
            // Same team as this binary. An unsigned helper gets nil and refuses every connection.
            requirement: FanHelperIdentity.requirement(
                identifier: FanHelperIdentity.appIdentifier,
                team: FanHelperIdentity.currentTeam()
            ),
            now: FanClock.now
        )
        server.start()
        // Its own queue: the server's queue is busy with the very work the kernel waits for.
        let sleepWatcher = SleepWatcher(server: server)
        sleepWatcher.start(on: DispatchQueue(label: "\(FanHelperIdentity.helperIdentifier).sleep"))

        let listener = NSXPCListener(machServiceName: FanHelperIdentity.machService)
        listener.delegate = server
        listener.resume()

        // launchd sends SIGTERM on removal and at shutdown.
        signal(SIGTERM, SIG_IGN)
        let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termination.setEventHandler {
            exit(server.shutdown() ? EXIT_SUCCESS : EXIT_FAILURE)
        }
        termination.resume()

        withExtendedLifetime((listener, termination, sleepWatcher)) {
            dispatchMain()
        }
    }
}
