import Dispatch
import os
import Synchronization

/// Intervals for Instruments (Points of Interest / os_signpost) around the heavy startup reads.
enum PerformanceSignpost {
    static let signposter = OSSignposter(subsystem: "io.github.evgenybaulin.GlassWork", category: "performance")
}

/// One app-wide reaction to the system running low on memory: every cache that can be rebuilt registers a
/// closure here, and a warning or critical event runs them all, then asks malloc to hand freed pages back.
public enum MemoryReliefCenter {
    private static let handlers = Mutex<[@Sendable () -> Void]>([])

    @MainActor private static var source: (any DispatchSourceMemoryPressure)?

    /// `release` runs off the main thread; hop to an actor inside it if the cache needs one.
    public static func register(_ release: @escaping @Sendable () -> Void) {
        handlers.withLock { $0.append(release) }
    }

    /// Runs every registered release, then trims malloc. Safe to call from any thread.
    public static func relieve() {
        for release in handlers.withLock({ $0 }) { release() }
        MemoryRelief.trim()
    }

    /// Starts listening. Calling it again does nothing.
    @MainActor
    public static func start() {
        guard source == nil else { return }
        let created = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical], queue: .global(qos: .utility)
        )
        created.setEventHandler { relieve() }
        created.resume()
        source = created
    }
}
