import Foundation

public enum BlockMode: String, Codable, Sendable { case blockListed, allowOnlyListed }

public enum BlockReason: String, Codable, Sendable {
    case countryNotAllowed, countryUnknown, tunnelLost, proxyDown, strictAfterNetworkChange
    /// `netguard.json` exists but cannot be read: everything stays paused until it is fixed or replaced.
    case settingsUnreadable
}

public enum AppAbsentPolicy: String, Codable, Sendable { case block, keepLast }

public struct ProxyEndpoint: Codable, Equatable, Sendable {
    public var host: String
    public var port: Int

    public init(host: String, port: Int) {
        self.host = host
        self.port = port
    }
}

public struct IPSource: Codable, Equatable, Sendable {
    public enum Parser: Codable, Equatable, Sendable {
        case plainText
        case jsonField(String)
        case cloudflareTrace

        /// The names the cases have in the stored file.
        public static let storedNames: Set<String> = ["plainText", "jsonField", "cloudflareTrace"]
    }

    public var url: URL
    public var parser: Parser
    public var enabled: Bool

    public init(url: URL, parser: Parser, enabled: Bool = true) {
        self.url = url
        self.parser = parser
        self.enabled = enabled
    }

    public static let defaults: [IPSource] = [
        IPSource(
            url: URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!,
            parser: .cloudflareTrace,
            enabled: true
        ),
        IPSource(url: URL(string: "https://ipinfo.io/country")!, parser: .plainText, enabled: true),
        IPSource(url: URL(string: "https://api.country.is/")!, parser: .jsonField("country"), enabled: true),
    ]
}
