import Foundation
import Synchronization

/// A lazy snapshot shared only by the sources participating in one check.
public final class UpdateCheckContext: Sendable {
    private let snapshot = Mutex<[InstalledUpdateApp]?>(nil)

    public init() {}

    public func apps(using catalog: any UpdateAppReading) -> [InstalledUpdateApp] {
        snapshot.withLock { apps in
            if let apps { return apps }
            let loaded = catalog.apps()
            apps = loaded
            return loaded
        }
    }
}

/// Permits stay with the actual worker, even if its deadline returns before it stops.
actor UpdateSourceSlots {
    private var running = 0
    private var waiting: [(UUID, CheckedContinuation<Void, any Error>)] = []

    func acquire() async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { continuation in
                if running < 2 {
                    running += 1
                    continuation.resume()
                } else {
                    waiting.append((id, continuation))
                }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    func release() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().1.resume()
        }
    }

    private func cancel(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.0 == id }) else { return }
        waiting.remove(at: index).1.resume(throwing: CancellationError())
    }
}
