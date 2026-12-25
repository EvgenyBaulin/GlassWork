import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct SettingsDebounceTests {
    @Test func aBurstKeepsTheModelLiveAndWritesOnlyTheTrailingValue() async throws {
        let file = SettingsFile(url: temporaryFolder().appending(path: "settings.json"))
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        try file.save(AppSettings())
        let original = try Data(contentsOf: file.url)
        let store = SettingsStore(file: file)
        store.saveDelay = .milliseconds(100)
        store.update { $0.dock.iconSize = 48 }
        try await Task.sleep(for: .milliseconds(60))
        store.update { $0.dock.iconSize = 64 }
        try await Task.sleep(for: .milliseconds(60))
        #expect(store.settings.dock.iconSize == 64)
        #expect(try Data(contentsOf: file.url) == original)
        await store.flush()
        #expect(try file.load()?.dock.iconSize == 64)
        #expect(store.lastError == nil)
    }

    @Test func aDragHasOneUndoStepEvenWhenItPausesLongEnoughToSave() async {
        let file = SettingsFile(url: temporaryFolder().appending(path: "settings.json"))
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        let store = SettingsStore(file: file)
        let start = store.settings
        store.setEditing(true)
        store.update { $0.dock.iconSize = 48 }
        await store.flush()
        store.update { $0.dock.iconSize = 64 }
        store.setEditing(false)
        #expect(store.undoStack == [start])
        store.undo()
        #expect(store.settings == start)
        store.redo()
        #expect(store.settings.dock.iconSize == 64)
        await store.flush()
    }

    @Test func watcherIgnoresOwnBytesAndStillReadsExternalEdits() async throws {
        let file = SettingsFile(url: temporaryFolder().appending(path: "settings.json"))
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        let backups = SettingsBackups(directory: file.url.deletingLastPathComponent().appending(path: "Backups"))
        let persistence = SettingsPersistence(file: file, backups: backups)
        try await persistence.save(AppSettings())
        #expect(try await persistence.loadExternal() == nil)
        var edited = AppSettings()
        edited.numberStyle = .precise
        try file.save(edited)
        #expect(try await persistence.loadExternal()?.settings.numberStyle == .precise)
    }
}

@MainActor
struct RefreshCoalescingTests {
    @Test func overlappingRequestsBecomeOneFollowUpWithNoParallelPasses() async throws {
        let gate = RefreshGate()
        var passes = 0
        var active = 0
        var maximum = 0
        var release: CheckedContinuation<Void, Never>?
        let first = Task {
            await gate.run {
                passes += 1
                active += 1
                maximum = max(maximum, active)
                await withCheckedContinuation { release = $0 }
                active -= 1
            }
        }
        for _ in 0 ..< 1000 where release == nil { await Task.yield() }
        let initial = try #require(release)
        for _ in 0 ..< 20 { await gate.run { Issue.record("A request started a parallel pass") } }
        #expect(passes == 1)
        release = nil
        initial.resume()
        for _ in 0 ..< 1000 where release == nil { await Task.yield() }
        #expect(passes == 2)
        let trailing = try #require(release)
        trailing.resume()
        await first.value
        #expect(maximum == 1)
        #expect(active == 0)
        await gate.run { passes += 1 }
        #expect(passes == 3)
    }

    @Test func staleMeasurementCannotReplaceANewerOne() {
        let monitor = SystemMonitor()
        var newer = Sampler.Reading()
        newer.loadAverage = [2]
        var older = Sampler.Reading()
        older.loadAverage = [1]
        monitor.apply(newer, at: Date(timeIntervalSince1970: 20))
        monitor.apply(older, at: Date(timeIntervalSince1970: 10))
        #expect(monitor.loadAverage == [2])
    }
}

@MainActor
struct IdleTimerDemandTests {
    @Test func onlyRunningVisibleCountersNeedSecondsAndPauseStopsAll() {
        var data = EverydayData()
        let shown: Set<ModuleID> = [.timers, .stopwatch, .endsIn]
        #expect(SecondTickDemand.modules(shown: shown, data: data, paused: false) == [.endsIn])
        data.stopwatch.toggle(at: Date())
        data.timers = [CountdownTimer(title: "Tea", duration: 60, start: Date())]
        #expect(SecondTickDemand.modules(shown: shown, data: data, paused: false) == shown)
        data.timers[0].togglePause(at: Date())
        #expect(SecondTickDemand.modules(shown: shown, data: data, paused: false) == [.stopwatch, .endsIn])
        #expect(SecondTickDemand.modules(shown: [], data: data, paused: false).isEmpty)
        #expect(SecondTickDemand.modules(shown: shown, data: data, paused: true).isEmpty)
    }

    @Test func pausedMonitorHasNoWakeUntilARunningTimerNeedsIt() async {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let everyday = EverydayStore(store: SnapshotStore(directory: folder))
        let monitor = SystemMonitor(everyday: everyday)
        monitor.stop()
        #expect(monitor.pausedLoop == nil)
        let start = Date()
        var timer = CountdownTimer(title: "Tea", duration: 600, start: start)
        timer.togglePause(at: start)
        everyday.update { $0.timers = [timer] }
        for _ in 0 ..< 10 { await Task.yield() }
        #expect(monitor.everydayDeadline(at: start) == nil)
        #expect(!monitor.storesNeedEveryTick)
        everyday.update { $0.timers[0].togglePause(at: start) }
        for _ in 0 ..< 1000 where monitor.pausedLoop == nil { await Task.yield() }
        #expect(monitor.pausedLoop != nil)
        #expect(monitor.everydayDeadline(at: start) == start.addingTimeInterval(600))
        everyday.update { $0.timers = [] }
        for _ in 0 ..< 1000 where monitor.pausedLoop != nil { await Task.yield() }
        #expect(monitor.pausedLoop == nil)
    }
}
