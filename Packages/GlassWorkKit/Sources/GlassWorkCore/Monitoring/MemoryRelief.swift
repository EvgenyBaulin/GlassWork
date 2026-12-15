import Darwin
import Synchronization

/// Asks malloc to return freed pages after large reads, at most once per minute process-wide.
final class MemoryRelief: Sendable {
    private static let shared = MemoryRelief()
    private let lastTrim = Mutex<ContinuousClock.Instant?>(nil)

    static func trim() {
        shared.trim(at: .now) { _ = malloc_zone_pressure_relief(nil, 0) }
    }

    func trim(at now: ContinuousClock.Instant, release: () -> Void) {
        let due = lastTrim.withLock { last in
            if let last, last.duration(to: now) < .seconds(60) { return false }
            last = now
            return true
        }
        if due { release() }
    }
}
