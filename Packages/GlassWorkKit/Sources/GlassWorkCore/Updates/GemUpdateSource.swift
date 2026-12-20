import Foundation

public struct GemUpdateSource: UpdateSource {
    public let id = UpdateSourceID.gems
    public let timeout: TimeInterval = 30
    public let commands: UpdateCommandReader

    public init(commands: UpdateCommandReader = UpdateCommandReader()) { self.commands = commands }

    public func check() async throws -> [AvailableUpdate] {
        guard let output = try await commands.read("gem", ["outdated"]) else { return [] }
        return autoreleasepool { Self.parse(output, executable: commands.resolve("gem") ?? "gem") }
    }

    public static func parse(_ output: String, executable: String = "gem") -> [AvailableUpdate] {
        output.components(separatedBy: .newlines).compactMap { line in
            guard let open = line.range(of: " ("), line.hasSuffix(")") else { return nil }
            let name = String(line[..<open.lowerBound])
            let versions = line[open.upperBound...].dropLast().components(separatedBy: " < ")
            guard versions.count == 2, !name.isEmpty else { return nil }
            return AvailableUpdate(
                id: "gem:\(name)", source: .gems, name: name, installedVersion: versions[0], latestVersion: versions[1],
                action: .command(argv: [executable, "update", name], needsTerminal: true)
            )
        }
    }
}
