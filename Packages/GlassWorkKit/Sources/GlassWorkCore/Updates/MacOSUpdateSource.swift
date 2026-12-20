import Foundation

public struct MacOSUpdateSource: UpdateSource {
    public let id = UpdateSourceID.macOS
    public let timeout: TimeInterval = 30
    public let commands: UpdateCommandReader

    public init(commands: UpdateCommandReader = UpdateCommandReader()) { self.commands = commands }

    public func check() async throws -> [AvailableUpdate] {
        guard let output = try await commands.read("/usr/sbin/softwareupdate", ["--list", "--no-scan"])
        else { return [] }
        return autoreleasepool { Self.parse(output) }
    }

    public static func parse(_ output: String) -> [AvailableUpdate] {
        var label: String?
        var updates: [AvailableUpdate] = []
        for line in output.components(separatedBy: .newlines) {
            if let range = line.range(of: "* Label: ") {
                label = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
            guard let label, let titleStart = line.range(of: "Title: "),
                  let versionStart = line.range(of: ", Version: "),
                  let versionEnd = line.range(of: ", Size:", range: versionStart.upperBound ..< line.endIndex)
            else { continue }
            let title = String(line[titleStart.upperBound ..< versionStart.lowerBound])
            let version = String(line[versionStart.upperBound ..< versionEnd.lowerBound])
            let restart = line.localizedCaseInsensitiveContains("restart")
            updates.append(AvailableUpdate(
                id: "macOS:\(label)", source: .macOS, name: title, installedVersion: "", latestVersion: version,
                detail: restart ? "Restart required" : nil,
                action: .command(argv: ["/usr/sbin/softwareupdate", "--install", label], needsTerminal: true)
            ))
        }
        return updates
    }
}
