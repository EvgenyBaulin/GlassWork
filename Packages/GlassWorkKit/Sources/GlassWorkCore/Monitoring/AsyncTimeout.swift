import Foundation

/// Gives a slow read a deadline.
public enum AsyncTimeout {
    /// The result of `work`, or nil when `seconds` passed first. The caller is released at the deadline even if
    /// `work` ignores cancellation; the late result is dropped.
    public static func run<T: Sendable>(
        after seconds: TimeInterval,
        _ work: @escaping @Sendable () async -> T
    ) async -> T? {
        await withCheckedContinuation { continuation in
            let once = Once(continuation)
            let job = Task { await once.finish(work()) }
            // The deadline runs on a dispatch queue, not the cooperative pool: blocking reads can occupy
            // every pool thread, and then a sleeping task would wake long after its deadline.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) {
                once.finish(nil)
                job.cancel()
            }
        }
    }

    private final class Once<T: Sendable>: @unchecked Sendable {
        // @unchecked: `continuation` is taken under `lock`, so exactly one caller resumes it.
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T?, Never>?

        init(_ continuation: CheckedContinuation<T?, Never>) {
            self.continuation = continuation
        }

        func finish(_ value: T?) {
            let taken = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            taken?.resume(returning: value)
        }
    }
}
