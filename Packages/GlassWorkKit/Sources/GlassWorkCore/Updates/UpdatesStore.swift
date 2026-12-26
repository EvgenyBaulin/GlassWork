import Foundation
import Observation
import os.signpost

@MainActor
@Observable
public final class UpdatesStore {
    public private(set) var resultsBySource: [UpdateSourceID: [AvailableUpdate]] = [:]
    public private(set) var errorsBySource: [UpdateSourceID: String] = [:]
    public private(set) var lastCheckedBySource: [UpdateSourceID: Date] = [:]
    public private(set) var lastCheckDate: Date?
    public private(set) var isChecking = false
    public var isPaused = false
    public nonisolated static let checkInterval: TimeInterval = 6 * 60 * 60

    @ObservationIgnored private var sources: [any UpdateSource]
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let slots = UpdateSourceSlots()
    private static let performance = OSLog(subsystem: "io.github.evgenybaulin.GlassWork", category: "performance")

    public private(set) var enabledSources = Set(UpdateSourceID.allCases)
    public private(set) var settings = UpdatesSettings()
    @ObservationIgnored private var greedyCasks = false

    public func apply(_ settings: UpdatesSettings) {
        self.settings = settings
        enabledSources = settings.enabledSources
        if greedyCasks != settings.greedyCasks {
            greedyCasks = settings.greedyCasks
            sources = UpdateSources.standard(greedyCasks: greedyCasks)
        }
    }

    public var updates: [AvailableUpdate] {
        settings.project(
            resultsBySource.filter { enabledSources.contains($0.key) }.values.flatMap(\.self),
            known: knownUpdates
        )
    }

    /// Every row read so far, before exclusions and deduplication: it carries all the known aliases.
    public var knownUpdates: [AvailableUpdate] {
        resultsBySource.values.flatMap(\.self)
    }

    public init(
        sources: [any UpdateSource] = UpdateSources.standard(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        var seen: Set<UpdateSourceID> = []
        self.sources = sources.filter { seen.insert($0.id).inserted }
        self.now = now
    }

    /// Manual checks remain available during a pause.
    public func checkIfDue(at date: Date = Date()) async {
        guard !isPaused,
              lastCheckDate.map({ date.timeIntervalSince($0) >= settings.checkInterval }) ?? true else { return }
        await check()
    }

    public func check(only requested: Set<UpdateSourceID>? = nil) async {
        guard !isChecking, !Task.isCancelled else { return }
        isChecking = true
        let signpost = OSSignpostID(log: Self.performance)
        os_signpost(.begin, log: Self.performance, name: "Updates check", signpostID: signpost)
        defer {
            os_signpost(.end, log: Self.performance, name: "Updates check", signpostID: signpost)
            isChecking = false
        }
        await runSources(only: requested)
        await Task.detached(priority: .utility) { MemoryRelief.trim() }.value
        if !Task.isCancelled, requested == nil { lastCheckDate = now() }
    }

    private func runSources(only requested: Set<UpdateSourceID>?) async {
        let context = UpdateCheckContext()
        let selected = sources.filter {
            enabledSources.contains($0.id) && (requested?.contains($0.id) ?? true)
        }
        var pending = selected.makeIterator()
        await withTaskGroup(of: (UpdateSourceID, Result<[AvailableUpdate], any Error>).self) { group in
            for _ in 0 ..< 2 {
                if let source = pending.next() { add(source, context: context, to: &group) }
            }
            for await (id, result) in group {
                guard !Task.isCancelled else { group.cancelAll(); continue }
                if let source = pending.next() { add(source, context: context, to: &group) }
                lastCheckedBySource[id] = now()
                switch result {
                case let .success(updates):
                    resultsBySource[id] = updates
                    errorsBySource[id] = nil
                case let .failure(failure as UpdateSourceFailure):
                    var merged = Dictionary(
                        (resultsBySource[id] ?? []).map { ($0.id, $0) },
                        uniquingKeysWith: { _, new in new }
                    )
                    for update in failure.updates { merged[update.id] = update }
                    resultsBySource[id] = merged.values.sorted { $0.id < $1.id }
                    errorsBySource[id] = failure.messages.joined(separator: "; ")
                case let .failure(error):
                    errorsBySource[id] = String(describing: error)
                }
            }
        }
    }

    private func add(
        _ source: any UpdateSource, context: UpdateCheckContext,
        to group: inout TaskGroup<(UpdateSourceID, Result<[AvailableUpdate], any Error>)>
    ) {
        let slots = slots
        let log = Self.performance
        group.addTask {
            let result = await UpdateDeadline.run(timeout: source.timeout) {
                try await slots.acquire()
                do {
                    try Task.checkCancellation()
                    let signpost = OSSignpostID(log: log)
                    os_signpost(
                        .begin, log: log, name: "Updates source", signpostID: signpost, "%{public}@", source.id.rawValue
                    )
                    defer { os_signpost(.end, log: log, name: "Updates source", signpostID: signpost) }
                    let updates = try await source.check(context: context)
                    await slots.release()
                    return updates
                } catch {
                    await slots.release()
                    throw error
                }
            }
            return (source.id, result)
        }
    }
}

public enum UpdateSources {
    public static func base(
        commands: UpdateCommandReader = UpdateCommandReader(), http: any UpdateHTTPReading = UpdateHTTPClient(),
        catalog: any UpdateAppReading = UpdateAppCatalog(), greedyCasks: Bool = false
    ) -> [any UpdateSource] {
        [
            MacOSUpdateSource(commands: commands), AppStoreUpdateSource(
                commands: commands,
                http: http,
                catalog: catalog
            ),
            HomebrewUpdateSource(commands: commands, greedyCasks: greedyCasks),
            SparkleUpdateSource(catalog: catalog, http: http), NPMUpdateSource(commands: commands),
            PipxUpdateSource(commands: commands, http: http), RustupUpdateSource(commands: commands),
            GemUpdateSource(commands: commands),
        ]
    }
}

/// An unstructured worker lets the deadline return even when a reader ignores cancellation.
/// Production command and HTTP readers also have their own bounded timeouts.
enum UpdateDeadline {
    static func run(
        timeout: TimeInterval, operation: @escaping @Sendable () async throws -> [AvailableUpdate]
    ) async -> Result<[AvailableUpdate], any Error> {
        let race = Race()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                Task { await race.start(continuation: continuation, timeout: timeout, operation: operation) }
            }
        } onCancel: {
            Task { await race.finish(.failure(CancellationError())) }
        }
    }

    private actor Race {
        var continuation: CheckedContinuation<Result<[AvailableUpdate], any Error>, Never>?
        var result: Result<[AvailableUpdate], any Error>?
        var worker: Task<Void, Never>?
        var timer: Task<Void, Never>?

        func start(
            continuation: CheckedContinuation<Result<[AvailableUpdate], any Error>, Never>, timeout: TimeInterval,
            operation: @escaping @Sendable () async throws -> [AvailableUpdate]
        ) {
            if let result { continuation.resume(returning: result); return }
            self.continuation = continuation
            worker = Task.detached(priority: .utility) {
                let result: Result<[AvailableUpdate], any Error>
                do { result = try await .success(operation()) } catch { result = .failure(error) }
                await self.finish(result)
            }
            timer = Task.detached {
                do { try await Task.sleep(for: .seconds(max(0, timeout))) } catch { return }
                await self.finish(.failure(UpdateError.timedOut))
            }
        }

        func finish(_ result: Result<[AvailableUpdate], any Error>) {
            guard self.result == nil else { return }
            self.result = result
            continuation?.resume(returning: result)
            continuation = nil
            worker?.cancel()
            timer?.cancel()
            worker = nil
            timer = nil
        }
    }
}
