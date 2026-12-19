import Foundation

/// One pass at a time; requests received during a pass become one trailing pass.
@MainActor
final class RefreshGate {
    private var running = false
    private var pending = false

    func run(_ operation: @MainActor () async -> Void) async {
        guard !running else {
            pending = true
            return
        }
        running = true
        repeat {
            pending = false
            await operation()
        } while pending && !Task.isCancelled
        running = false
    }
}
