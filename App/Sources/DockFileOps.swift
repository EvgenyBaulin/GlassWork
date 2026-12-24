import AppKit
import GlassWorkCore
import GlassWorkUI
import os

/// What dropping files on the Dock does to the disk.
@MainActor
enum DockFileOps {
    private static let log = Logger(subsystem: "io.github.evgenybaulin.glasswork", category: "dock-files")

    static func isVolumeRoot(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isVolumeKey])
        return values?.isVolume == true && url.path != "/"
    }

    static func eject(_ url: URL) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: url)
        } catch {
            report(loc("Couldn’t eject “\(url.lastPathComponent)”."), error: error)
        }
    }

    /// An error needs no dialog in the middle of a drag: the system beeps and a note passes over the screen.
    static func report(_ message: String, error: Error? = nil) {
        log.error("\(message, privacy: .public) \(error?.localizedDescription ?? "", privacy: .public)")
        NSSound.beep()
        AppToast.show([message, error?.localizedDescription].compactMap(\.self).joined(separator: "\n"))
    }

    /// Moves or copies files into a folder, by the keys held at the drop. The work runs off the main thread, and
    /// the folder's tile shows that it is going on.
    static func drop(_ urls: [URL], into folder: String, flags: NSEvent.ModifierFlags, state: DockLiveState) {
        let target = URL(filePath: folder, directoryHint: .isDirectory)
        let option = flags.contains(.option)
        let command = flags.contains(.command)
        state.beginTransfer(into: folder)
        // Not a task of the cooperative pool: a copy of many gigabytes would hold one of its threads for minutes.
        DispatchQueue.global(qos: .userInitiated).async {
            let failures = DockFileDrop.transfer(urls, into: target, option: option, command: command)
            Task { @MainActor in
                state.endTransfer(into: folder)
                report(failures, into: target.lastPathComponent)
            }
        }
    }

    /// One note for the whole drop: the first file that failed, and how many did.
    private static func report(_ failures: [DockFileDropFailure], into folder: String) {
        guard let first = failures.first else { return }
        var lines = switch first.reason {
        case .intoItself: [loc("Can’t put “\(first.name)” into itself.")]
        case let .failed(why): [loc("Couldn’t put “\(first.name)” into “\(folder)”."), why]
        }
        if failures.count > 1 {
            lines.append(loc("Files that failed in total: \(failures.count)"))
        }
        report(lines.joined(separator: "\n"))
    }

    static func appURL(_ app: DockApp) -> URL {
        URL(filePath: app.path, directoryHint: .isDirectory)
    }

    static func accepts(_ app: DockApp, _ urls: [URL]) -> Bool {
        let appURL = appURL(app)
        if app.isFinder { return true }
        return !urls.isEmpty && urls.allSatisfy { url in
            NSWorkspace.shared.urlsForApplications(toOpen: url)
                .contains { $0.standardizedFileURL == appURL.standardizedFileURL }
        }
    }

    static func open(_ urls: [URL], with app: DockApp) {
        NSWorkspace.shared
            .open(urls, withApplicationAt: appURL(app), configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error {
                    Task { @MainActor in report(loc("Couldn’t open the files with “\(app.name)”."), error: error) }
                }
            }
    }
}

extension DockController {
    func addFileActions(to actions: inout DockActions) {
        actions.dragging = { [weak self] isDragging in
            guard let self, isDraggingOut != isDragging else { return }
            isDraggingOut = isDragging
            updateReveal()
        }
        actions.dropFiles = { [state] urls, folder in
            DockFileOps.drop(urls, into: folder, flags: NSEvent.modifierFlags, state: state)
        }
        actions.acceptsFiles = { DockFileOps.accepts($0, $1) }
        actions.openFilesWith = { urls, app in DockFileOps.open(urls, with: app) }
        actions.barFrame = { [weak self] in
            guard let self, let screen else { return nil }
            // At rest the window is the bar.
            return frame(for: .rest, on: screen)
        }
    }
}
