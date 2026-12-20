import Foundation

public struct NPMUpdateSource: UpdateSource {
    public let id = UpdateSourceID.npm
    public let timeout: TimeInterval = 30
    public let commands: UpdateCommandReader

    public init(commands: UpdateCommandReader = UpdateCommandReader()) { self.commands = commands }

    public func check() async throws -> [AvailableUpdate] {
        guard let output = try await commands.read("npm", ["outdated", "-g", "--json"], accepting: [0, 1])
        else { return [] }
        return try autoreleasepool { try Self.parse(Data(output.utf8), executable: commands.resolve("npm") ?? "npm") }
    }

    private struct Entry: Decodable {
        let current: String?
        let latest: String
    }

    public static func parse(_ data: Data, executable: String = "npm") throws -> [AvailableUpdate] {
        if data.isEmpty { return [] }
        let entries = try JSONDecoder().decode([String: Entry].self, from: data).sorted { $0.key < $1.key }
        return entries.compactMap { name, entry in
            guard let current = entry.current, UpdateVersion.isNewer(entry.latest, than: current) else { return nil }
            return AvailableUpdate(
                id: "npm:\(name)", source: .npm, name: name, installedVersion: current, latestVersion: entry.latest,
                action: .command(argv: [executable, "install", "-g", "\(name)@latest"], needsTerminal: true),
                deduplicationKeys: ["package:npm:\(name)"]
            )
        }
    }
}
