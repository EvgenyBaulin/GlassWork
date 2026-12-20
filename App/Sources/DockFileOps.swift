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

    /// An error needs no dialog in the middle of a drag: it is logged and the system beeps.
    static func report(_ message: String, error: Error? = nil) {
        log.error("\(message, privacy: .public) \(error?.localizedDescription ?? "", privacy: .public)")
        NSSound.beep()
    }

    private static func volume(of url: URL) -> AnyHashable? {
        (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? AnyHashable
    }

    /// Moves or copies files into a folder, by the keys held at the drop.
    static func drop(_ urls: [URL], into folder: String, flags: NSEvent.ModifierFlags) {
        let target = URL(filePath: folder, directoryHint: .isDirectory)
        let manager = FileManager.default
        for url in urls {
            if url.deletingLastPathComponent().standardizedFileURL == target.standardizedFileURL { continue }
            if DockFileDrop.isInside(target.path, of: url.path) {
                report(loc("Can’t put “\(url.lastPathComponent)” into itself."))
                continue
            }
            let operation = DockFileDrop.operation(
                sameVolume: volume(of: url) == volume(of: target),
                option: flags.contains(.option),
                command: flags.contains(.command)
            )
            let name = DockFileDrop.uniqueName(url.lastPathComponent) {
                manager.fileExists(atPath: target.appending(path: $0).path)
            }
            let destination = target.appending(path: name)
            do {
                switch operation {
                case .move: try manager.moveItem(at: url, to: destination)
                case .copy: try manager.copyItem(at: url, to: destination)
                }
            } catch {
                report(loc("Couldn’t put “\(url.lastPathComponent)” into “\(target.lastPathComponent)”."), error: error)
            }
        }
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
        actions.dropFiles = { urls, folder in
            DockFileOps.drop(urls, into: folder, flags: NSEvent.modifierFlags)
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
