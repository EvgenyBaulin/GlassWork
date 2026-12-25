import Foundation
import GlassWorkCore
import IOKit
import IOKit.pwr_mgt

/// Holds the Mac's sleep until the helper has put the adapter back on. The app also restores charging before
/// sleep, but its notice can arrive too late; this one comes from the kernel, which waits for the answer.
final class SleepWatcher {
    // The C macros `kIOMessageCanSystemSleep` and `kIOMessageSystemWillSleep` do not reach Swift.
    private static let canSystemSleep: UInt32 = 0xE000_0270
    private static let systemWillSleep: UInt32 = 0xE000_0280
    private static let systemHasPoweredOn: UInt32 = 0xE000_0300

    private let server: FanHelperServer
    private var rootPort: io_connect_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0

    init(server: FanHelperServer) {
        self.server = server
    }

    /// Starts listening on `queue`. Without it the app's own sleep notice and the watchdog still apply.
    func start(on queue: DispatchQueue) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        rootPort = IORegisterForSystemPower(context, &notifyPort, { context, _, message, argument in
            guard let context else { return }
            Unmanaged<SleepWatcher>.fromOpaque(context).takeUnretainedValue().handle(message, argument)
        }, &notifier)
        guard rootPort != 0, let notifyPort else { return }
        IONotificationPortSetDispatchQueue(notifyPort, queue)
    }

    private func handle(_ message: UInt32, _ argument: UnsafeMutableRawPointer?) {
        switch message {
        case Self.systemWillSleep:
            guard server.systemWillSleep() else { exit(EXIT_FAILURE) }
            IOAllowPowerChange(rootPort, Int(bitPattern: argument))
        case Self.systemHasPoweredOn:
            server.systemDidWake()
        case Self.canSystemSleep:
            IOAllowPowerChange(rootPort, Int(bitPattern: argument))
        default:
            break
        }
    }
}
