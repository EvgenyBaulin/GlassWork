import Foundation

public struct GuardSnapshot: Codable, Equatable, Sendable {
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
        appAbsentPolicy: AppAbsentPolicy
    ) {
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
    }
}
