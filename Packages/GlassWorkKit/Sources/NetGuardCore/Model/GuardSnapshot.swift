import Foundation

public struct GuardSnapshot: Codable, Equatable, Sendable {
    /// Format of the snapshot. A snapshot without the field is version 1; a newer version than this
    /// build understands is applied fail-closed (see `init(from:)`).
    public static let currentSchema = 2

    public var schemaVersion: Int
    public var revision: Int
    public var enabled: Bool
    public var blocked: Bool
    public var reason: BlockReason?
    public var mode: BlockMode
    public var rules: [String]
    public var exemptHosts: [String]
    public var lastGoodCheckAt: Date?
    public var freshnessSeconds: Int?
    public var appAbsentPolicy: AppAbsentPolicy
    /// Addresses of the system's configured DNS resolvers; DNS (port 53) to them is exempt.
    public var dnsResolvers: [String]
    /// Some rule lines could not be used (invalid, unsupported or not available yet).
    public var rulesHaveProblems: Bool
    /// A temporary pause: until then the filter affects nothing; from then on the snapshot applies as
    /// written, without the app. Absent means not paused.
    public var pausedUntil: Date?

    public init(
        revision: Int,
        enabled: Bool,
        blocked: Bool,
        reason: BlockReason?,
        mode: BlockMode,
        rules: [String],
        exemptHosts: [String],
        lastGoodCheckAt: Date?,
        freshnessSeconds: Int?,
        appAbsentPolicy: AppAbsentPolicy,
        dnsResolvers: [String] = [],
        rulesHaveProblems: Bool = false,
        pausedUntil: Date? = nil
    ) {
        schemaVersion = Self.currentSchema
        self.revision = revision
        self.enabled = enabled
        self.blocked = blocked
        self.reason = reason
        self.mode = mode
        self.rules = rules
        self.exemptHosts = exemptHosts
        self.lastGoodCheckAt = lastGoodCheckAt
        self.freshnessSeconds = freshnessSeconds
        self.appAbsentPolicy = appAbsentPolicy
        self.dnsResolvers = dnsResolvers
        self.rulesHaveProblems = rulesHaveProblems
        self.pausedUntil = pausedUntil
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, revision, enabled, blocked, reason, mode, rules, exemptHosts, lastGoodCheckAt
        case freshnessSeconds, appAbsentPolicy, dnsResolvers, rulesHaveProblems
        case pausedUntil
    }

    /// Fields every snapshot has had since version 1 are required: without them nothing is applied (the
    /// caller fails closed). Fields added later default when missing. An enum value this build does not know,
    /// or a newer schema, cannot be interpreted safely, so the snapshot is turned into a closed one: blocked,
    /// only listed hosts, app-absent policy `block`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        revision = try container.decode(Int.self, forKey: .revision)
        enabled = try container.decode(Bool.self, forKey: .enabled)
        blocked = try container.decode(Bool.self, forKey: .blocked)
        rules = try container.decode([String].self, forKey: .rules)
        exemptHosts = try container.decode([String].self, forKey: .exemptHosts)
        lastGoodCheckAt = try container.decodeIfPresent(Date.self, forKey: .lastGoodCheckAt)
        freshnessSeconds = try container.decodeIfPresent(Int.self, forKey: .freshnessSeconds)
        dnsResolvers = try container.decodeIfPresent([String].self, forKey: .dnsResolvers) ?? []
        rulesHaveProblems = try container.decodeIfPresent(Bool.self, forKey: .rulesHaveProblems) ?? false
        pausedUntil = try container.decodeIfPresent(Date.self, forKey: .pausedUntil)

        var understood = schemaVersion <= Self.currentSchema
        let modeText = try container.decode(String.self, forKey: .mode)
        if let known = BlockMode(rawValue: modeText) {
            mode = known
        } else {
            mode = .allowOnlyListed
            understood = false
        }
        let policyText = try container.decode(String.self, forKey: .appAbsentPolicy)
        if let known = AppAbsentPolicy(rawValue: policyText) {
            appAbsentPolicy = known
        } else {
            appAbsentPolicy = .block
            understood = false
        }
        if let reasonText = try container.decodeIfPresent(String.self, forKey: .reason) {
            if let known = BlockReason(rawValue: reasonText) {
                reason = known
            } else {
                reason = .countryUnknown
                understood = false
            }
        } else {
            reason = nil
        }
        if !understood {
            closeUp()
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(revision, forKey: .revision)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(blocked, forKey: .blocked)
        try container.encodeIfPresent(reason, forKey: .reason)
        try container.encode(mode, forKey: .mode)
        try container.encode(rules, forKey: .rules)
        try container.encode(exemptHosts, forKey: .exemptHosts)
        try container.encodeIfPresent(lastGoodCheckAt, forKey: .lastGoodCheckAt)
        try container.encodeIfPresent(freshnessSeconds, forKey: .freshnessSeconds)
        try container.encode(appAbsentPolicy, forKey: .appAbsentPolicy)
        try container.encode(dnsResolvers, forKey: .dnsResolvers)
        try container.encode(rulesHaveProblems, forKey: .rulesHaveProblems)
        try container.encodeIfPresent(pausedUntil, forKey: .pausedUntil)
    }

    /// Pauses everything that is not exempt by address: the policy fields become those of `closed`, so no
    /// list, exempt host or resolver of a snapshot this build cannot interpret survives as an exception.
    /// Only the ordering fields (schema, revision) are kept.
    private mutating func closeUp() {
        let closed = Self.closed
        enabled = closed.enabled
        blocked = closed.blocked
        reason = closed.reason
        mode = closed.mode
        rules = closed.rules
        exemptHosts = closed.exemptHosts
        lastGoodCheckAt = closed.lastGoodCheckAt
        freshnessSeconds = closed.freshnessSeconds
        appAbsentPolicy = closed.appAbsentPolicy
        dnsResolvers = closed.dnsResolvers
        rulesHaveProblems = closed.rulesHaveProblems
        pausedUntil = closed.pausedUntil
    }

    /// Fail-closed stance when protection was configured but the stored snapshot cannot be read, or the
    /// app sent one this build cannot decode: every non-exempt flow is paused until a snapshot is applied.
    public static let closed = GuardSnapshot(
        revision: 0, enabled: true, blocked: true, reason: .countryUnknown, mode: .allowOnlyListed, rules: [],
        exemptHosts: [], lastGoodCheckAt: nil, freshnessSeconds: nil, appAbsentPolicy: .block
    )

    /// Stance before protection was ever configured (fresh install, before onboarding): enabled, not
    /// blocked, `blockListed` with no rules, so no flow is affected until the app pushes a snapshot.
    public static let unconfigured = GuardSnapshot(
        revision: 0, enabled: true, blocked: false, reason: nil, mode: .blockListed, rules: [],
        exemptHosts: [], lastGoodCheckAt: nil, freshnessSeconds: nil, appAbsentPolicy: .block
    )
}
