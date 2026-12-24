import GlassWorkCore
import NetGuardCore
import SwiftUI

/// What the last country check and its settings show on the Network Protection page. Plain values, so tests can
/// draw any state.
struct NetGuardPanelModel: Equatable {
    var display: NetGuardDisplay
    var settings: GuardSettings
    var country: String?
    var address: String?
    var lastCheckAt: Date?
    var blockedSince: Date?
    var installError: String?
    /// Names of the site lists a bare word may refer to.
    var knownLists: Set<String> = []
    /// Some rule lines cannot be used.
    var rulesHaveProblems = false
    /// A list the rules name is not there, so a pause covers every site.
    var listMissing = false
    /// Flows whose name the filter could not determine (block-listed mode cannot match them).
    var undeterminedNames = 0
    /// Every country the sources reported in the last check, when they did not agree.
    var disagreeingCountries: [String] = []
    /// Ways of checking that could not connect to any source in the last check (nil: the proxy).
    var unreachable: [IPFamily?] = []
    var pauseEnds: Date?
}

/// Texts of network protection, shared by the panel, the menu bar and Settings.
public enum NetGuardText {
    static func symbol(_ display: NetGuardDisplay) -> String {
        switch display {
        case .allowed: "checkmark.shield"
        case .checking: "shield"
        case .blocked: "xmark.shield.fill"
        case .off: "shield.slash"
        case .unprotected: "exclamationmark.shield"
        }
    }

    static func label(_ display: NetGuardDisplay) -> String {
        switch display {
        case .allowed: loc("Protected")
        case .blocked: loc("Traffic paused")
        case .checking: loc("Checking")
        case .off: loc("Protection off")
        case .unprotected(.notInstalled): loc("Filter not installed")
        case .unprotected(.awaitingApproval): loc("Waiting for approval")
        case .unprotected(.failed): loc("Filter error")
        case .unprotected(.notResponding): loc("Filter not responding")
        case .unprotected(.filterOff): loc("Filter switched off")
        }
    }

    static func title(_ display: NetGuardDisplay, settings: GuardSettings) -> String {
        switch display {
        case .allowed: return loc("Traffic flows as usual")
        case .checking: return loc("Checking the country…")
        case .off:
            return settings.allowedCountries.isEmpty ? loc("Add allowed countries") : loc("Traffic is not checked")
        case .unprotected: return loc("Traffic is not protected")
        case let .blocked(reason):
            switch reason {
            case .countryNotAllowed: return loc("The VPN seems to be down")
            case .countryUnknown: return loc("Couldn’t find out the country")
            case .tunnelLost: return loc("The VPN tunnel is gone")
            case .proxyDown:
                guard let proxy = settings.proxyWatch else { return loc("The proxy is not responding") }
                let endpoint = proxy.displayAddress
                return loc("Proxy \(endpoint) is not responding")
            case .strictAfterNetworkChange: return loc("Network changed, checking…")
            case .settingsUnreadable: return loc("The protection settings file can’t be read")
            }
        }
    }

    static func proxyCandidate(_ endpoint: ProxyEndpoint, watched: ProxyEndpoint) -> String {
        endpoint.host == watched.host ? String(endpoint.port) : endpoint.displayAddress
    }

    static func proxyHint(watched: ProxyEndpoint, alternative: ProxyEndpoint) -> String {
        let candidate = proxyCandidate(alternative, watched: watched)
        return loc(
            "Proxy \(watched.displayAddress) is not responding, but another is listening at \(candidate) — watch it?"
        )
    }

    static func issue(_ issue: NetGuardFilterIssue) -> String {
        switch issue {
        case .notInstalled: loc("Install the network filter to pause traffic.")
        case .awaitingApproval: loc("Allow the filter in System Settings → General → Login Items & Extensions.")
        case .failed: loc("The filter could not be installed.")
        case .notResponding: loc("GlassWork can’t reach the filter.")
        case .filterOff: loc("The network filter is switched off in System Settings.")
        }
    }

    static func fixTitle(_ issue: NetGuardFilterIssue) -> String {
        switch issue {
        case .notInstalled: loc("Install…")
        case .awaitingApproval: loc("Open Settings")
        case .failed, .notResponding: loc("Try Again")
        case .filterOff: loc("Turn On")
        }
    }

    /// One source alone cannot confirm a country (see `GeoChecker.minimumSources`).
    static func hasEnoughSources(_ settings: GuardSettings) -> Bool {
        settings.sources.filter(\.enabled).count >= GeoChecker.minimumSources
    }

    /// A way of checking the country that reached no source.
    static func noConnection(_ family: IPFamily?) -> String {
        switch family {
        case .ipv4: loc("IPv4: no connection")
        case .ipv6: loc("IPv6: no connection")
        case nil: loc("Proxy: no connection")
        }
    }

    static var tooFewSources: String {
        loc("At least two country sources are needed. With fewer, the country stays unknown.")
    }

    static func checked(_ date: Date?, now: Date) -> String {
        guard let date else { return loc("Not checked yet") }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 {
            return loc("Checked \(seconds) s ago")
        }
        let relative = LocalizedFormat.relative(date, to: now)
        return loc("Checked \(relative)")
    }

    /// Regional-indicator flag for an ISO 3166-1 alpha-2 code.
    static func flag(_ code: String) -> String {
        let upper = code.uppercased()
        guard upper.count == 2, upper.allSatisfy({ $0.isASCII && $0.isLetter }) else { return "" }
        return String(String.UnicodeScalarView(upper.unicodeScalars.compactMap {
            Unicode.Scalar(0x1F1E6 + $0.value - 65)
        }))
    }

    public static func countryName(_ code: String) -> String {
        AppLocalization.locale.localizedString(forRegionCode: code.uppercased()) ?? code.uppercased()
    }
}
