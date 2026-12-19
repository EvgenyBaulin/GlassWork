import GlassWorkCore
import NetGuardCore
import SwiftUI

/// What the network protection part of the VPN panel shows. Plain values, so tests can draw any state.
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
    /// Flows whose name the filter could not determine (block-listed mode cannot match them).
    var undeterminedNames = 0
    /// Every country the sources reported in the last check, when they did not agree.
    var disagreeingCountries: [String] = []
    /// Ways of checking that could not connect to any source in the last check (nil: the proxy).
    var unreachable: [IPFamily?] = []
    var pauseEnds: Date?
}

struct NetGuardPanelActions {
    var checkNow: () -> Void = {}
    var setProtection: (Bool) -> Void = { _ in }
    var fixFilter: () -> Void = {}
    var addRule: (String) -> Void = { _ in }
    var pauseProtection: (TimeInterval?) -> Void = { _ in }
}

/// Network protection inside the VPN panel: is traffic allowed, paused or unprotected, and why.
struct NetGuardSection: View {
    let model: NetGuardPanelModel
    var actions = NetGuardPanelActions()
    var now = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: NetGuardText.symbol(model.display))
                    .font(.system(size: 22))
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(NetGuardText.label(model.display))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(NetGuardText.title(model.display, settings: model.settings))
                        .font(.system(size: 13, weight: .semibold))
                }
                Spacer()
                Toggle(loc("Network Protection"), isOn: Binding(
                    get: { model.settings.protectionEnabled },
                    set: { actions.setProtection($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            if let end = model.pauseEnds {
                HStack {
                    Text(loc("Network Protection paused until \(end.timeText)"))
                        .font(.caption)
                    Spacer()
                    Button(loc("Resume protection")) { actions.pauseProtection(nil) }
                }
            } else if model.settings.protectionEnabled {
                Menu(loc("Pause protection")) {
                    Button(loc("Pause for 5 minutes")) { actions.pauseProtection(300) }
                    Button(loc("Pause for 15 minutes")) { actions.pauseProtection(900) }
                    Button(loc("Pause for 1 hour")) { actions.pauseProtection(3600) }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            if case let .unprotected(issue) = model.display {
                issueRow(issue)
            }
            if model.rulesHaveProblems, model.display != .off {
                warningRow(loc("Some rules can’t be used. Check the list in Settings."))
            }
            if model.display != .off, !NetGuardText.hasEnoughSources(model.settings) {
                warningRow(NetGuardText.tooFewSources)
            }
            details
            QuickAddRow(
                knownLists: model.knownLists,
                existingRules: model.settings.rulesText,
                compact: true,
                add: actions.addRule
            )
        }
    }

    private var tint: Color {
        switch model.display {
        case .allowed: Palette.green
        case .blocked: Palette.red
        case .unprotected: Palette.orange
        case .checking, .off: .secondary
        }
    }

    @ViewBuilder
    private var details: some View {
        if let country = model.country {
            let name = NetGuardText.countryName(country)
            let shown = model.settings.hideIP ? nil : model.address
            InfoRow(
                title: loc("Country"),
                value: [NetGuardText.flag(country) + " " + name, shown].compactMap(\.self).joined(separator: " · ")
            )
        }
        if !model.settings.allowedCountries.isEmpty {
            InfoRow(
                title: loc("Allowed"),
                value: model.settings.allowedCountries.map(NetGuardText.flag).joined(separator: " ")
            )
        }
        if model.disagreeingCountries.count > 1, model.display != .off {
            InfoRow(
                title: loc("Sources disagree"),
                value: model.disagreeingCountries.map { NetGuardText.flag($0) + " " + $0 }.joined(separator: ", ")
            )
        }
        if !model.unreachable.isEmpty, model.display != .off {
            Text(model.unreachable.map(NetGuardText.noConnection).joined(separator: " · "))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if model.display == .blocked(.countryUnknown) {
                Text(loc("Traffic stays paused until every connection (IPv4, IPv6, proxy) confirms the country."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
        }
        if let blockedSince = model.blockedSince, model.display.isBlocked {
            InfoRow(title: loc("Paused for"), value: CompactDuration.format(now.timeIntervalSince(blockedSince)))
        }
        if model.undeterminedNames > 0, model.settings.mode == .blockListed, model.display != .off {
            InfoRow(title: loc("Connections without a name"), value: "\(model.undeterminedNames)")
            Text(loc("They can’t be matched to the list. “Everything except the listed sites” pauses them too."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack {
            Text(NetGuardText.checked(model.lastCheckAt, now: now))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Button(loc("Check Now"), action: actions.checkNow)
                .controlSize(.small)
                .disabled(!model.settings.protectionEnabled || model.settings.allowedCountries.isEmpty)
        }
    }

    private func warningRow(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(Palette.orange)
            Text(text).font(.system(size: 12))
        }
    }

    private func issueRow(_ issue: NetGuardFilterIssue) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(NetGuardText.issue(issue)).font(.system(size: 12))
                if let error = model.installError {
                    Text(error).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            Button(NetGuardText.fixTitle(issue), action: actions.fixFilter)
                .controlSize(.small)
        }
    }
}

/// Binds `NetGuardSection` to the live controller.
struct LiveNetGuardSection: View {
    let controller: NetGuardController

    var body: some View {
        let coordinator = controller.coordinator
        TimelineView(.periodic(from: .now, by: 1)) { context in
            NetGuardSection(
                model: NetGuardPanelModel(
                    display: controller.display,
                    settings: controller.settings,
                    country: coordinator.lastResult?.country,
                    address: coordinator.lastResult?.address,
                    lastCheckAt: coordinator.lastCheckAt,
                    blockedSince: coordinator.blockedSince,
                    installError: controller.installError,
                    knownLists: Set(controller.siteLists.availableNames),
                    rulesHaveProblems: controller.rulesHaveProblems,
                    undeterminedNames: controller.undeterminedNames,
                    disagreeingCountries: coordinator.lastResult.map { $0.country == nil ? $0.reportedCountries : [] }
                        ?? [],
                    unreachable: coordinator.lastResult?.unreachable ?? [],
                    pauseEnds: controller.pauseEnds
                ),
                actions: NetGuardPanelActions(
                    checkNow: { Task { await controller.checkNow() } },
                    setProtection: { controller.setProtectionEnabled($0) },
                    fixFilter: { controller.fixFilter() },
                    addRule: { controller.addRule($0) },
                    pauseProtection: { interval in
                        controller.pauseProtection(until: interval.map { Date().addingTimeInterval($0) })
                    }
                ),
                now: context.date
            )
        }
    }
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
                let endpoint = "\(proxy.host):\(proxy.port)"
                return loc("Proxy \(endpoint) is not responding")
            case .strictAfterNetworkChange: return loc("Network changed, checking…")
            case .settingsUnreadable: return loc("The protection settings file can’t be read")
            }
        }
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
        let relative = RelativeDateTimeFormatter().localizedString(for: date, relativeTo: now)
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
        Locale.current.localizedString(forRegionCode: code.uppercased()) ?? code.uppercased()
    }
}
