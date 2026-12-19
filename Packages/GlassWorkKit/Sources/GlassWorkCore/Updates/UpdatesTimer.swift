import Foundation

/// A single cancellable wake-up. A nil deadline owns no sleeping task.
@MainActor
public final class UpdatesTimer {
    public private(set) var nextRunDate: Date?
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (TimeInterval, TimeInterval) async throws -> Void
    private let action: @MainActor () async -> Void

    public convenience init(action: @escaping @MainActor () async -> Void) {
        self.init(now: Date.init, sleep: { delay, tolerance in
            try await Task.sleep(for: .seconds(delay), tolerance: .seconds(tolerance))
        }, action: action)
    }

    init(
        now: @escaping @Sendable () -> Date,
        sleep: @escaping @Sendable (TimeInterval, TimeInterval) async throws -> Void,
        action: @escaping @MainActor () async -> Void
    ) {
        self.now = now
        self.sleep = sleep
        self.action = action
    }

    deinit { task?.cancel() }

    public func schedule(at date: Date?) {
        guard nextRunDate != date else { return }
        task?.cancel()
        task = nil
        nextRunDate = date
        generation = UUID()
        guard let date else { return }
        let generation = generation
        let delay = max(0, date.timeIntervalSince(now()))
        let sleep = sleep
        task = Task { [weak self] in
            do { try await sleep(delay, delay * 0.1) } catch { return }
            guard !Task.isCancelled, let self, self.generation == generation else { return }
            task = nil
            nextRunDate = nil
            await action()
        }
    }
}
