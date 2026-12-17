import Foundation
import GlassWorkCore
import GlassWorkUI

struct CommandOutputFiles {
    private let directory = SettingsFile.defaultURL.deletingLastPathComponent().appending(path: "CommandOutput")

    func url(for id: UUID) -> URL {
        directory.appending(path: "\(id.uuidString).txt")
    }

    func save(_ output: String, for id: UUID) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let text = CommandOutput.capped(output, marker: loc("[Earlier output truncated]"))
            try text.write(to: url(for: id), atomically: true, encoding: .utf8)
        } catch {
            // A failed replacement must not leave the previous run available as the latest output.
            try? FileManager.default.removeItem(at: url(for: id))
        }
    }

    func read(_ id: UUID) -> String? {
        try? String(contentsOf: url(for: id), encoding: .utf8)
    }

    func keepOnly(_ ids: Set<UUID>) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        for file in files {
            guard file.pathExtension == "txt",
                  let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                  !ids.contains(id) else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
}
