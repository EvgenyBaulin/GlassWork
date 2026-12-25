import Foundation

/// CPU time this thread spends in `body`. Unlike wall-clock or process-wide CPU time it does not grow when other
/// tests or programs keep the machine busy, so a cost bound on it holds under load.
func threadCPUTime(_ body: () throws -> Void) rethrows -> Duration {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    try body()
    return .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
}
