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
            title = loc("Paused until \(pauseEnds.timeText)")
            detail = loc("Traffic is not checked until then.")
            symbol = "pause.circle.fill"
            return
        }
        switch display {
        case .off:
            kind = .off
            tone = .neutral
            title = loc("Off")
            detail = NetGuardText.title(display, settings: settings)
            symbol = NetGuardText.symbol(display)
        case .allowed, .checking:
            kind = .active
            // Two filters at once can conflict, so a working protection is not shown as plainly good.
            tone = legacyDetected ? .warning : .good
            title = loc("On")
            detail = legacyDetected ? loc("The old SafeNet app is still on.") : NetGuardText.title(
                display,
                settings: settings
            )
            symbol = NetGuardText.symbol(display)
        case let .blocked(reason):
            kind = .trafficPaused
            tone = .bad
            title = reason == .proxyDown ? loc("VPN not answering") : loc("On")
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
    }

    private static func blockedDetail(_ display: NetGuardDisplay, settings: GuardSettings) -> String {
        // The title already says the VPN app is not answering; the line under it says what that stops.
        guard display == .blocked(.proxyDown) else { return NetGuardText.title(display, settings: settings) }
        return settings.mode == .blockListed
            ? loc("Listed traffic is paused.") : loc("Traffic outside the list is paused.")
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
