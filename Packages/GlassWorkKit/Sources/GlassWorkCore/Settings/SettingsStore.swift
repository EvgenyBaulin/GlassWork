import Foundation
import Observation

/// Live settings apply instantly; disk saves follow after editing settles.
@MainActor
@Observable
public final class SettingsStore {
    public private(set) var settings: AppSettings
    public private(set) var lastError: String?
    /// settings.json is there but cannot be read. Nothing is saved over it until it reads again or `replace`
    /// is called, which the user does on purpose (reset, import, restore).
    public private(set) var isFileUnreadable = false
    @ObservationIgnored private var replacesUnreadable = false
    public private(set) var undoStack: [AppSettings] = []
    /// What ⌘Z took back, until the next change. A new change clears it.
    public private(set) var redoStack: [AppSettings] = []

    @ObservationIgnored public let backups: SettingsBackups
    @ObservationIgnored private let file: SettingsFile
    @ObservationIgnored private let persistence: SettingsPersistence
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// A change is still waiting for its save: quitting now would lose it.
    @ObservationIgnored public private(set) var hasUnsavedChanges = false
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var revision: UInt64 = 0
    @ObservationIgnored private var isEditing = false
    @ObservationIgnored private var recordedEdit = false
    @ObservationIgnored var saveDelay = Duration.milliseconds(300)
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var fileWatcher: DispatchSourceFileSystemObject?

    private static let undoLimit = 50

    public init(file: SettingsFile = SettingsFile()) {
        self.file = file
        let backups = SettingsBackups(directory: file.url.deletingLastPathComponent().appending(path: "Backups"))
        self.backups = backups
        persistence = SettingsPersistence(file: file, backups: backups)
        do {
            settings = try file.load() ?? AppSettings()
        } catch {
            settings = AppSettings()
            lastError = error.localizedDescription
            isFileUnreadable = true
            if let data = try? Data(contentsOf: file.url) {
                backups.keepBroken(data)
            }
        }
        settings.dock.normalize()
        watch()
    }

    /// With `undoable` false the change is also applied to the undo and redo snapshots,
    /// so ⌘Z neither steps over it nor brings the old value back.
    public func update(undoable: Bool = true, _ change: (inout AppSettings) -> Void) {
        var copy = settings
        change(&copy)
        copy.dock.normalize()
        guard copy != settings else { return }
        if undoable {
            if !isEditing || !recordedEdit { pushUndo(settings) }
            recordedEdit = isEditing
            redoStack.removeAll()
        } else {
            undoStack = undoStack.map { var entry = $0; change(&entry); return entry }
            redoStack = redoStack.map { var entry = $0; change(&entry); return entry }
        }
        apply(copy)
    }

    /// A slider drag records its starting value once, even if it pauses before the next change.
    public func setEditing(_ editing: Bool) {
        isEditing = editing
        recordedEdit = false
    }

    /// Waits for the pending save, and for any that replaces it meanwhile.
    public func flush() async {
        var awaited: Task<Void, Never>?
        while let task = saveTask, task != awaited {
            awaited = task
            await task.value
        }
    }

    /// Changes apply instantly, so ⌘Z is how a mistake gets reverted. Returns what changed back.
    @discardableResult
    public func undo() -> SettingsChange? {
        guard let previous = undoStack.popLast() else { return nil }
        let change = SettingsChange(from: settings, to: previous)
        redoStack.append(settings)
        apply(previous)
        return change
    }

    /// Takes back an undo. Returns what changed back.
    @discardableResult
    public func redo() -> SettingsChange? {
        guard let next = redoStack.popLast() else { return nil }
        let change = SettingsChange(from: settings, to: next)
        pushUndo(settings)
        apply(next)
        return change
    }

    /// Replaces everything, keeping a backup of what was there unless `backup` is false.
    public func replace(with new: AppSettings, backup: Bool = true) {
        if backup {
            backups.create(from: settings)
        }
        pushUndo(settings)
        redoStack.removeAll()
        replacesUnreadable = true
        apply(new)
    }

    private func pushUndo(_ previous: AppSettings) {
        undoStack.append(previous)
        if undoStack.count > Self.undoLimit {
            undoStack.removeFirst()
        }
    }

    private func apply(_ new: AppSettings) {
        var new = new
        new.dock.normalize()
        settings = new
        revision &+= 1
        let version = revision
        saveTask?.cancel()
        hasUnsavedChanges = true
        saveTask = Task { [persistence, saveDelay, replacesUnreadable] in
            do {
                try await Task.sleep(for: saveDelay)
                try Task.checkCancellation()
                try await persistence.save(new, replacingUnreadable: replacesUnreadable)
                guard version == revision else { return }
                hasUnsavedChanges = false
                self.replacesUnreadable = false
                lastError = nil
                isFileUnreadable = false
            } catch is CancellationError {
                return
            } catch {
                guard version == revision else { return }
                hasUnsavedChanges = false
                lastError = error.localizedDescription
                if error is SettingsFileUnreadable { isFileUnreadable = true }
            }
        }
    }

    /// File events are read on the same executor as writes. Bytes the store already holds are ignored.
    public func reload() {
        reloadTask?.cancel()
        let version = revision
        reloadTask = Task { [persistence] in
            do {
                let loaded = try await persistence.loadExternal()
                guard !Task.isCancelled, version == revision else { return }
                guard let loaded else {
                    // A broken file was removed or put back as it was: what waited for it can be saved.
                    if isFileUnreadable {
                        isFileUnreadable = false
                        lastError = nil
                        apply(settings)
                    }
                    return
                }
                if loaded.settings != settings {
                    saveTask?.cancel()
                    hasUnsavedChanges = false
                    revision &+= 1
                    settings = loaded.settings
                }
                lastError = nil
                isFileUnreadable = false
                replacesUnreadable = false
                await persistence.accept(loaded.data)
            } catch {
                guard !Task.isCancelled, version == revision else { return }
                lastError = error.localizedDescription
                isFileUnreadable = true
            }
        }
    }

    /// Watches the folder, which sees the file being replaced, and the file, which sees a write in place.
    /// Neither is enough alone: a save replaces the file, and `nano` or `open(path, "w")` write inside it.
    private func watch() {
        let folder = file.url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.watchFile()
                self?.reload()
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
        watchFile()
    }

    /// A watch follows the file it was opened on, so every replacement needs a new one. The folder's event
    /// covers that, including a file that did not exist at launch. Before the first save there is nothing to open.
    private func watchFile() {
        fileWatcher?.cancel()
        fileWatcher = nil
        let descriptor = open(file.url.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .extend, .delete, .rename],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        fileWatcher = source
    }
}
