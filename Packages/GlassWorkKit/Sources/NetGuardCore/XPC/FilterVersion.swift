import Foundation

/// The extension reports its build in the ping reply; the app compares it with its own so an outdated
/// extension (one that cannot read the app's snapshots) is replaced.
public enum FilterVersion {
    private static let marker = " version "

    /// "1.4 (37)" from a bundle's Info.plist.
    public static func of(_ bundle: Bundle) -> String {
        let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }

    /// Listed in the ping reply by an extension that ends a temporary pause by itself.
    private static let pauseFeature = " pause-deadline"

    public static func pingReply(
        revision: Int, version: String, activePauseEnd: Date? = nil, pauseRemaining: TimeInterval? = nil
    ) -> String {
        let pause = activePauseEnd.map { String($0.timeIntervalSince1970) } ?? "none"
        let left = pauseRemaining.map { " pause-left=\($0)" } ?? ""
        return "NetGuardFilter revision \(revision) pause-state=\(pause)\(left)\(pauseFeature)\(marker)\(version)"
    }

    /// Only a live pause reported by the extension may be restored by the app. Missing status (older
    /// extensions), no record and ended records all leave protection on.
    public static func activePauseEnd(inPing reply: String) -> Date? {
        guard supportsPauseDeadline(pingReply: reply),
              let token = reply.split(separator: " ").first(where: { $0.hasPrefix("pause-state=") }),
              let seconds = TimeInterval(token.dropFirst("pause-state=".count)), seconds.isFinite
        else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// Older replies cannot bound restoration after a wall-clock rollback.
    public static func pauseRemaining(inPing reply: String) -> TimeInterval? {
        guard supportsPauseDeadline(pingReply: reply),
              let token = reply.split(separator: " ").first(where: { $0.hasPrefix("pause-left=") }),
              let seconds = TimeInterval(token.dropFirst("pause-left=".count)),
              seconds.isFinite, seconds > 0
        else { return nil }
        return seconds
    }

    /// Without it the extension ignores a pause's end and keeps blocking.
    public static func supportsPauseDeadline(pingReply reply: String) -> Bool {
        guard reply.hasPrefix("NetGuardFilter revision "), let range = reply.range(of: marker) else { return false }
        return reply[..<range.lowerBound].hasSuffix(pauseFeature)
    }

    /// nil for a reply without a version (an extension older than this check).
    public static func version(inPing reply: String) -> String? {
        guard reply.hasPrefix("NetGuardFilter revision "), let range = reply.range(of: marker) else { return nil }
        let version = reply[range.upperBound...]
        return version.isEmpty ? nil : String(version)
    }

    /// True when the running extension is not the one bundled with the app. A superseded-connection reply
    /// says nothing about the version.
    public static func needsActivation(pingReply reply: String, appVersion: String) -> Bool {
        guard reply.hasPrefix("NetGuardFilter revision ") else { return false }
        return version(inPing: reply) != appVersion
    }
}
