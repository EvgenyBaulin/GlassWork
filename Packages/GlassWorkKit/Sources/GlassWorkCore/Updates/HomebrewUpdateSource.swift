import Foundation

public struct HomebrewUpdateSource: UpdateSource {
    public let id = UpdateSourceID.homebrew
    public let timeout: TimeInterval = 45
    public let commands: UpdateCommandReader
    public let greedyCasks: Bool

    public init(commands: UpdateCommandReader = UpdateCommandReader(), greedyCasks: Bool = false) {
        self.commands = commands
        self.greedyCasks = greedyCasks
    }

    public func check() async throws -> [AvailableUpdate] {
        var arguments = ["outdated", "--json=v2"]
        if greedyCasks { arguments.append("--greedy") }
        guard let output = try await commands.read("brew", arguments) else { return [] }
        return try autoreleasepool { try Self.parse(Data(output.utf8), executable: commands.resolve("brew") ?? "brew") }
    }

    private struct Outdated: Decodable {
        let formulae: [Package]
        let casks: [Package]
    }

    private struct Package: Decodable {
        let name: String
        let installedVersions: [String]
        let currentVersion: String
        let pinned: Bool?
        let pinnedVersion: String?
    }

    public static func parse(_ data: Data, executable: String = "brew") throws -> [AvailableUpdate] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let outdated = try decoder.decode(Outdated.self, from: data)
        return outdated.formulae.map { update($0, cask: false, executable: executable) }
            + outdated.casks.map { update($0, cask: true, executable: executable) }
    }

    private static func update(_ package: Package, cask: Bool, executable: String) -> AvailableUpdate {
        let token = package.name.split(separator: "/").last.map(String.init) ?? package.name
        return AvailableUpdate(
            id: "brew:\(cask ? "cask" : "formula"):\(package.name)", source: .homebrew, name: package.name,
            installedVersion: package.installedVersions.joined(separator: ", "),
            latestVersion: package.currentVersion,
            detail: package.pinned == true ? "Pinned\(package.pinnedVersion.map { " at \($0)" } ?? "")" : nil,
            action: .command(
                argv: [executable, "upgrade", cask ? "--cask" : "--formula", package.name], needsTerminal: cask
            ),
            deduplicationKeys: ["brew:\(token)"]
        )
    }
}
