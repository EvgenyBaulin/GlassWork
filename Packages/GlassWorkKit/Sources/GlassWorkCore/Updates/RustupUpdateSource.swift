import Foundation

public struct RustupUpdateSource: UpdateSource {
    public let id = UpdateSourceID.rustup
    public let timeout: TimeInterval = 30
    public let commands: UpdateCommandReader

    public init(commands: UpdateCommandReader = UpdateCommandReader()) { self.commands = commands }

    public func check() async throws -> [AvailableUpdate] {
        guard let output = try await commands.read("rustup", ["check"]) else { return [] }
        return autoreleasepool { Self.parse(output, executable: commands.resolve("rustup") ?? "rustup") }
    }

    public static func parse(_ output: String, executable: String = "rustup") -> [AvailableUpdate] {
        output.components(separatedBy: .newlines).compactMap { line in
            guard let separator = line.range(of: " - Update available : ") else { return nil }
            let name = line[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
            let versions = line[separator.upperBound...].components(separatedBy: " -> ")
            guard versions.count == 2, !name.isEmpty else { return nil }
            let current = versions[0].split(separator: " ").first.map(String.init) ?? versions[0]
            let latest = versions[1].split(separator: " ").first.map(String.init) ?? versions[1]
            return AvailableUpdate(
                id: "rustup:\(name)", source: .rustup, name: name, installedVersion: current, latestVersion: latest,
                action: .command(
                    argv: name == "rustup" ? [executable, "self", "update"] : [executable, "update", name],
                    needsTerminal: false
                )
            )
        }
    }
}
