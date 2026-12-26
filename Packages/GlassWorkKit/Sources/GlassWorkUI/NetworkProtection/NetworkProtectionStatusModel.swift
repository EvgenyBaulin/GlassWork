import GlassWorkCore
import NetGuardCore
import SwiftUI

/// What the Network Protection page says about protection at the top: one state, its words and its colour.
struct NetworkProtectionStatusModel: Equatable {
    enum Kind: Equatable {
        case active, trafficPaused, paused, off
        case notInstalled, awaitingApproval, filterProblem
    }

    /// How serious the state is, which decides the colour.
    enum Tone: Equatable {
        case good, neutral, warning, bad
    }

    let kind: Kind
    let tone: Tone
    let title: String
    /// The one line of the VPN panel and settings, which has no heading to say what is on or off.
    let rowTitle: String
    let detail: String?
    let symbol: String
    /// The old SafeNet filter is still active next to this one.
    let legacyDetected: Bool

    init(
        display: NetGuardDisplay,
        settings: GuardSettings,
        pauseEnds: Date?,
        legacyDetected: Bool
    ) {
        self.legacyDetected = legacyDetected
        if let pauseEnds {
            kind = .paused
            tone = .warning
            title = loc("Protection is paused until \(pauseEnds.timeText)")
            detail = loc("The internet is not checked until then.")
            symbol = "pause.circle.fill"
            rowTitle = loc("Network protection is paused until \(pauseEnds.timeText)")
            return
        }
        switch display {
        case .off:
            kind = .off
            tone = .neutral
            title = loc("Protection is off")
            detail = NetGuardText.title(display, settings: settings)
            symbol = NetGuardText.symbol(display)
        case .allowed, .checking:
            kind = .active
            // Two filters at once can conflict, so a working protection is not shown as plainly good.
            tone = legacyDetected ? .warning : .good
            title = loc("Protection is on")
            detail = legacyDetected ? loc("The old SafeNet app is still on.") : NetGuardText.title(
                display,
                settings: settings
            )
            symbol = NetGuardText.symbol(display)
        case let .blocked(reason):
            kind = .trafficPaused
            tone = .bad
            title = reason == .proxyDown ? loc("VPN not answering") : loc("Protection is on")
            detail = Self.blockedDetail(display, settings: settings)
            symbol = NetGuardText.symbol(display)
        case let .unprotected(issue):
            switch issue {
            case .notInstalled:
                kind = .notInstalled
                title = loc("Not installed")
            case .awaitingApproval:
                kind = .awaitingApproval
                title = loc("Waiting for approval in System Settings")
            case .failed, .notResponding, .filterOff:
                kind = .filterProblem
                title = NetGuardText.label(display)
            }
            tone = .warning
            detail = NetGuardText.issue(issue)
            symbol = NetGuardText.symbol(display)
        }
        rowTitle = Self.rowTitle(kind, title: title)
    }

    /// A whole sentence for on and off; the other states name what is wrong after the feature.
    private static func rowTitle(_ kind: Kind, title: String) -> String {
        switch kind {
        case .off: loc("Network protection is off")
        case .active: loc("Network protection is on")
        case .trafficPaused where title == loc("Protection is on"): loc("Network protection is on")
        default: loc("Network Protection: \(title)")
        }
    }

    private static func blockedDetail(_ display: NetGuardDisplay, settings: GuardSettings) -> String {
        // The title already says the VPN app is not answering; the line under it says what that stops.
        guard display == .blocked(.proxyDown) else { return NetGuardText.title(display, settings: settings) }
        return settings.mode == .blockListed
            ? loc("Sites from the list are paused.") : loc("Sites not on the list are paused.")
    }

    var tint: Color {
        switch tone {
        case .good: Palette.green
        case .neutral: .secondary
        case .warning: Palette.orange
        case .bad: Palette.red
        }
    }
}
