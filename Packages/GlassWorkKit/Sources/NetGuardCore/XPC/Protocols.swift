import Foundation

/// Exported by the filter extension; called by the app.
@objc public protocol FilterControl {
    /// `snapshot` is a `GuardSnapshot` encoded with a plain `JSONEncoder`. Replies false if it does not decode.
    func apply(snapshot: Data, reply: @escaping (Bool) -> Void)
    func ping(reply: @escaping (String) -> Void)
    /// (allowedCount, droppedCount)
    func stats(reply: @escaping (Int, Int) -> Void)
    func heartbeat()
    /// The app is quitting: its absence applies at once. Replies once recorded.
    func appLeaving(reply: @escaping () -> Void)
    /// Flows in block-listed mode whose host name could not be determined (they cannot match a rule).
    func undeterminedNames(reply: @escaping (Int) -> Void)
}

/// Exported by the app; called by the filter extension.
@objc public protocol AppControl {
    func checkNow(reply: @escaping (Bool) -> Void)
}

/// Shared names and peer requirements, derived from the signed bundle's build settings.
public struct XPCNames: Sendable {
    /// Info.plist keys that both the app and the filter extension receive from build settings.
    public enum InfoKey {
        public static let team = "GWTeamIdentifier"
        public static let teamPrefix = "GWTeamIdentifierPrefix"
        public static let app = "GWAppIdentifier"
        public static let appGroup = "GWAppGroupID"
    }

    /// Never falls back to another developer's identity or accepts unsigned peers:
    /// nil means network protection is unavailable in this build.
    public static let current: XPCNames? = {
        let info = Bundle.main
        guard let team = info.object(forInfoDictionaryKey: InfoKey.team) as? String,
              let prefix = info.object(forInfoDictionaryKey: InfoKey.teamPrefix) as? String,
              let app = info.object(forInfoDictionaryKey: InfoKey.app) as? String,
              let group = info.object(forInfoDictionaryKey: InfoKey.appGroup) as? String
        else { return nil }
        return XPCNames(teamIdentifier: team, teamPrefix: prefix, appIdentifier: app, appGroup: group)
    }()

    public let teamIdentifier: String
    public let teamPrefix: String
    public let appIdentifier: String
    public let appGroup: String

    /// Restrict values before embedding them into a code-signing requirement.
    /// App ID prefixes can differ from the Team ID for older developer accounts.
    public init?(teamIdentifier: String, teamPrefix: String, appIdentifier: String, appGroup: String) {
        let teamCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".utf8)
        func validTeam(_ value: String) -> Bool {
            value.utf8.count == 10 && value.utf8.allSatisfy { teamCharacters.contains($0) }
        }
        let identifierCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-".utf8)
        func validIdentifier(_ value: some StringProtocol) -> Bool {
            let components = value.split(separator: ".", omittingEmptySubsequences: false)
            return components.count >= 2
                && components.allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy { identifierCharacters.contains($0) } }
        }
        guard validTeam(teamIdentifier), teamPrefix.hasSuffix("."),
              validTeam(String(teamPrefix.dropLast())), validIdentifier(appIdentifier),
              appGroup.hasPrefix(teamPrefix), validIdentifier(appGroup.dropFirst(teamPrefix.count))
        else { return nil }
        self.teamIdentifier = teamIdentifier
        self.teamPrefix = teamPrefix
        self.appIdentifier = appIdentifier
        self.appGroup = appGroup
    }

    public var filterIdentifier: String {
        "\(appIdentifier).filter"
    }

    /// A system extension's Mach service must start with one of its App Groups.
    public var machService: String {
        "\(appGroup).netguard"
    }

    /// Requirement the extension places on incoming app connections.
    public var appRequirement: String {
        requirement(identifier: appIdentifier)
    }

    /// Requirement the app places on its connection to the extension.
    public var filterRequirement: String {
        requirement(identifier: filterIdentifier)
    }

    private func requirement(identifier: String) -> String {
        #"anchor apple generic and certificate leaf[subject.OU] = "\#(teamIdentifier)" and identifier "\#(identifier)""#
    }
}
