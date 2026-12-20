import Foundation

public enum UpdateSourceID: String, Sendable, Codable, CaseIterable {
    case macOS, appStore, homebrew, sparkle, npm, pipx, rustup, gems, codingTools

    var priority: Int {
        switch self {
        case .macOS: 0
        case .appStore: 1
        case .homebrew: 2
        case .codingTools: 3
        case .npm: 4
        case .pipx: 5
        case .rustup: 6
        case .gems: 7
        case .sparkle: 8
        }
    }
}

/// A description for a future action handler. Checking never executes an update.
public enum UpdateAction: Sendable, Equatable, Codable {
    /// argv includes the executable; pass arguments directly without a shell.
    case command(argv: [String], needsTerminal: Bool)
    case openURL(URL)
    case openApp(URL)
}

public struct AvailableUpdate: Identifiable, Sendable, Equatable, Codable {
    public let id: String
    public let source: UpdateSourceID
    public let name: String
    public let installedVersion: String
    public let latestVersion: String
    public let detail: String?
    public let action: UpdateAction
    /// Shared identities across registries or installation methods, independent of display names.
    public let deduplicationKeys: Set<String>

    public init(
        id: String,
        source: UpdateSourceID,
        name: String,
        installedVersion: String,
        latestVersion: String,
        detail: String? = nil,
        action: UpdateAction,
        deduplicationKeys: Set<String> = []
    ) {
        self.id = id
        self.source = source
        self.name = name
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
        self.detail = detail
        self.action = action
        self.deduplicationKeys = deduplicationKeys.union([id])
    }

    public static func deduplicated(_ updates: [AvailableUpdate]) -> [AvailableUpdate] {
        let sorted = updates.sorted {
            if $0.source.priority != $1.source.priority { return $0.source.priority < $1.source.priority }
            return $0.id < $1.id
        }
        // Union all aliases before selecting winners, including aliases carried by a discarded row.
        var groups: [(keys: Set<String>, update: AvailableUpdate)] = []
        for update in sorted {
            var keys = update.deduplicationKeys
            var winner = update
            var retained: [(keys: Set<String>, update: AvailableUpdate)] = []
            for group in groups {
                if group.keys.isDisjoint(with: keys) {
                    retained.append(group)
                } else {
                    keys.formUnion(group.keys)
                    if group.update.source.priority <= winner.source.priority { winner = group.update }
                }
            }
            // An alias added above can connect an earlier group as well.
            while let index = retained.firstIndex(where: { !$0.keys.isDisjoint(with: keys) }) {
                let group = retained.remove(at: index)
                keys.formUnion(group.keys)
                if group.update.source.priority <= winner.source.priority { winner = group.update }
            }
            retained.append((keys, winner))
            groups = retained
        }
        return groups.map(\.update).sorted { $0.id < $1.id }
    }
}

public protocol UpdateSource: Sendable {
    var id: UpdateSourceID { get }
    var timeout: TimeInterval { get }
    func check() async throws -> [AvailableUpdate]
    func check(context: UpdateCheckContext) async throws -> [AvailableUpdate]
}

public extension UpdateSource {
    func check(context _: UpdateCheckContext) async throws -> [AvailableUpdate] { try await check() }
}

public enum UpdateError: Error, Sendable, Equatable {
    case commandFailed(String, Int32)
    case invalidOutput(String)
    case insecureURL
    case httpStatus(Int)
    case responseTooLarge
    case timedOut
}

/// A batch can report failures while preserving the rows it successfully read.
public struct UpdateSourceFailure: Error, Sendable {
    public let updates: [AvailableUpdate]
    public let messages: [String]

    public init(updates: [AvailableUpdate], messages: [String]) {
        self.updates = updates
        self.messages = messages
    }
}
