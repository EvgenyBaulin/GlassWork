import GlassWorkCore
import NetGuardCore
import SwiftUI

/// How long the Pause menu stops protection for.
enum NetworkProtectionPause: CaseIterable {
    case quarterHour, hour, untilTomorrow

    var title: String {
        switch self {
        case .quarterHour: loc("Pause for 15 minutes")
        case .hour: loc("Pause for 1 hour")
        case .untilTomorrow: loc("Pause until tomorrow")
        }
    }

    /// Tomorrow means the start of the next day, in the user's calendar.
    func end(from now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .quarterHour: now.addingTimeInterval(15 * 60)
        case .hour: now.addingTimeInterval(60 * 60)
        case .untilTomorrow: calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        }
    }
}

/// Everything the page draws, as plain values, so tests can show any state.
struct NetworkProtectionPageModel: Equatable {
    var status: NetworkProtectionStatusModel
    /// The switch: on while protection is on or paused for a while.
    var protectionOn: Bool
    var pauseEnds: Date?
    var filterIssue: NetGuardFilterIssue?
    var installError: String?
    /// The last country check, and the settings it was made with.
    var check: NetGuardPanelModel
    var proxyAlternative: ProxyEndpoint?
    /// False until the running filter confirms it ends a pause by itself.
    var pauseAvailable = true
}

struct NetworkProtectionActions {
    var setProtection: (Bool) -> Void = { _ in }
    /// nil resumes protection.
    var pause: (Date?) -> Void = { _ in }
    var fixFilter: () -> Void = {}
    var checkNow: () -> Void = {}
    /// System Settings › General › Login Items & Extensions, where extensions are approved and switched off.
    var openSystemSettings: () -> Void = {}
    var detectProxy: () async -> ProxyEndpoint? = { nil }
    var setProxy: (ProxyEndpoint?) -> Void = { _ in }
    var useProxyAlternative: () -> Void = {}
}

/// The top of the Network Protection page: the state with its switch, the filter, the old filter's warning and
/// the last check. The settings below it are `NetGuardSettingsSection`.
struct NetworkProtectionContent: View {
    let model: NetworkProtectionPageModel
    var actions = NetworkProtectionActions()
    var now = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("Status")) { header }
            if model.status.legacyDetected {
                SettingsGroup(loc("Legacy filter")) { legacyRow }
            }
            SettingsGroup(loc("Network filter")) { filterRows }
            SettingsGroup(loc("Local proxy")) {
                ProxyWatchSettings(
                    endpoint: model.check.settings.proxyWatch, alternative: model.proxyAlternative,
                    detect: actions.detectProxy, setEndpoint: actions.setProxy,
                    useAlternative: actions.useProxyAlternative
                )
            }
            if showsCheck {
                SettingsGroup(loc("Current check")) { checkRows }
            }
        }
    }

    // MARK: Status

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: model.status.symbol)
                .font(.system(size: 28))
                .foregroundStyle(model.status.tint)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.status.title)
                    .font(.headline)
                    .foregroundStyle(model.status.tint.asText)
                if let detail = model.status.detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(PageStyle.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            pauseControl
            SetupSwitch(isOn: Binding(get: { model.protectionOn }, set: { actions.setProtection($0) }))
                .accessibilityLabel(loc("Network Protection"))
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var pauseControl: some View {
        if model.pauseEnds != nil {
            SettingsButton(loc("Resume protection")) { actions.pause(nil) }
        } else if model.protectionOn, !model.pauseAvailable {
            // Without a filter the rows below already say what is wrong.
            if model.filterIssue == nil {
                Text(loc("Pausing needs the updated filter"))
                    .font(.subheadline)
                    .foregroundStyle(PageStyle.caption)
            }
        } else if model.protectionOn {
            Menu(loc("Pause protection")) {
                ForEach(NetworkProtectionPause.allCases, id: \.self) { option in
                    Button(option.title) { actions.pause(option.end(from: Date())) }
                }
            }
            .fixedSize()
        }
    }

    // MARK: Filter

    @ViewBuilder
    private var filterRows: some View {
        if let issue = model.filterIssue {
            SettingsRow(
                NetGuardText.issue(issue),
                caption: model.installError,
                systemImage: "exclamationmark.shield", imageTint: Palette.orange
            ) {
                HStack(spacing: 8) {
                    // Installing and approving are the main button; the rest may need a look in System Settings.
                    if issue != .awaitingApproval, issue != .notInstalled {
                        SettingsButton(loc("Open System Settings"), action: actions.openSystemSettings)
                    }
                    SettingsButton(NetGuardText.fixTitle(issue), kind: .primary, action: actions.fixFilter)
                }
            }
        } else {
            SettingsRow(loc("Network filter installed"), systemImage: "checkmark.shield", imageTint: Palette.green) {
                SettingsButton(loc("Open System Settings"), action: actions.openSystemSettings)
            }
        }
    }

    // MARK: Legacy filter

    private var legacyRow: some View {
        SettingsRow(
            loc("Legacy filter detected"),
            caption: loc("""
            The filter of the old SafeNet app is still on. Two filters at once can conflict. Turn it off in \
            System Settings › General › Login Items & Extensions › Network Extensions.
            """),
            systemImage: "exclamationmark.triangle.fill", imageTint: Palette.orange
        ) {
            SettingsButton(loc("Open Network Extensions…"), action: actions.openSystemSettings)
        }
    }

    // MARK: Check

    private var showsCheck: Bool {
        model.check.display != .off && model.filterIssue == nil
    }

    @ViewBuilder
    private var checkRows: some View {
        let check = model.check
        if let country = check.country {
            let shown = check.settings.hideIP ? nil : check.address
            SettingsRow(loc("Country")) {
                Text(
                    [NetGuardText.flag(country) + " " + NetGuardText.countryName(country), shown]
                        .compactMap(\.self).joined(separator: " · ")
                )
                .foregroundStyle(PageStyle.value)
            }
        }
        if !check.settings.allowedCountries.isEmpty {
            SettingsRow(loc("Allowed")) {
                Text(check.settings.allowedCountries.map(NetGuardText.flag).joined(separator: " "))
                    .foregroundStyle(PageStyle.value)
            }
        }
        if check.listMissing {
            SettingsRow(
                loc("A site list is not downloaded"),
                caption: loc("""
                Which sites it names is unknown, so while the country is not allowed all traffic pauses. Update \
                the lists while the country is allowed, or remove the list from the rules.
                """),
                systemImage: "exclamationmark.triangle.fill", imageTint: Palette.orange
            )
        } else if check.rulesHaveProblems {
            SettingsRow(
                loc("Some rules can’t be used. Check the list in Settings."),
                systemImage: "exclamationmark.triangle.fill", imageTint: Palette.orange
            )
        }
        if !NetGuardText.hasEnoughSources(check.settings) {
            SettingsRow(
                NetGuardText.tooFewSources,
                systemImage: "exclamationmark.triangle.fill",
                imageTint: Palette.orange
            )
        }
        if let blockedSince = check.blockedSince, check.display.isBlocked {
            SettingsRow(loc("Paused for")) {
                Text(CompactDuration.localized(now.timeIntervalSince(blockedSince))).foregroundStyle(PageStyle.value)
            }
        }
        SettingsRow(NetGuardText.checked(check.lastCheckAt, now: now)) {
            SettingsButton(loc("Check Now"), action: actions.checkNow)
                .disabled(!check.settings.protectionEnabled || check.settings.allowedCountries.isEmpty)
        }
    }
}

/// The Network Protection page of the main window. In a build without the network filter it says so.
public struct NetworkProtectionPage: View {
    @Environment(\.windowIsVisible) private var isVisible
    private let controller: NetGuardController?
    private let legacy: LegacyFilterDetector
    @Environment(\.panelActions) private var panelActions

    private static let loginItems = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")

    public init(controller: NetGuardController?, legacy: LegacyFilterDetector) {
        self.controller = controller
        self.legacy = legacy
    }

    public var body: some View {
        if let controller {
            SettingsPageScroll {
                TimelineView(VisibleTimelineSchedule(isVisible: isVisible)) { context in
                    NetworkProtectionContent(
                        model: Self.model(controller, legacyDetected: legacy.isDetected),
                        actions: actions(controller),
                        now: context.date
                    )
                }
                NetGuardSettingsSection(controller: controller)
            }
            .task {
                // The old filter is switched off by hand in System Settings, so the page keeps asking while it is
                // open; the task ends with the page.
                while !Task.isCancelled {
                    await legacy.refresh()
                    try? await Task.sleep(for: .seconds(30), tolerance: .seconds(10))
                }
            }
        } else {
            SectionPlaceholder(
                .networkProtection,
                heading: loc("Network Protection"),
                note: loc("Pauses traffic when your public IP is not in a country you allowed."),
                title: loc("Not available in this version"),
                detail: loc("This version of GlassWork does not include the network filter.")
            )
        }
    }

    static func model(_ controller: NetGuardController, legacyDetected: Bool) -> NetworkProtectionPageModel {
        let coordinator = controller.coordinator
        let settings = controller.settings
        return NetworkProtectionPageModel(
            status: NetworkProtectionStatusModel(
                display: controller.display,
                settings: settings,
                pauseEnds: controller.pauseEnds,
                legacyDetected: legacyDetected
            ),
            protectionOn: settings.protectionEnabled || controller.pauseEnds != nil,
            pauseEnds: controller.pauseEnds,
            filterIssue: controller.filterIssue,
            installError: controller.installError,
            check: NetGuardPanelModel(
                display: controller.display,
                settings: settings,
                country: coordinator.lastResult?.country,
                address: coordinator.lastResult?.address,
                lastCheckAt: coordinator.lastCheckAt,
                blockedSince: coordinator.blockedSince,
                rulesHaveProblems: controller.rulesHaveProblems,
                listMissing: coordinator.holdsAllForMissingList
            ),
            proxyAlternative: controller.proxyAlternative,
            pauseAvailable: controller.filterSupportsPause
        )
    }

    private func actions(_ controller: NetGuardController) -> NetworkProtectionActions {
        NetworkProtectionActions(
            setProtection: { controller.setProtectionEnabled($0) },
            pause: { controller.pauseProtection(until: $0) },
            fixFilter: { controller.fixFilter() },
            checkNow: { Task { await controller.checkNow() } },
            openSystemSettings: { Self.loginItems.map(panelActions.openURL) },
            detectProxy: { await controller.detectLocalProxy() },
            setProxy: { endpoint in controller.updateSettings { $0.proxyWatch = endpoint } },
            useProxyAlternative: { controller.useProxyAlternative() }
        )
    }
}

/// The one line the VPN panel and the VPN settings keep: the state, and a way to the page.
struct NetworkProtectionRow: View {
    let status: NetworkProtectionStatusModel
    var watched: ProxyEndpoint?
    var alternative: ProxyEndpoint?
    var useAlternative: () -> Void = {}
    var open: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            statusRow
            if let watched, let alternative {
                ProxyAlternativeHint(watched: watched, alternative: alternative, use: useAlternative)
            }
        }
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            Image(systemName: status.symbol)
                .foregroundStyle(status.tint.asText)
                .accessibilityHidden(true)
            Text(loc("Network Protection: \(status.title)"))
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer(minLength: 8)
            Button(loc("Open settings…"), action: open)
                .buttonStyle(.link)
                .font(.system(size: 12))
        }
    }
}

/// Binds `NetworkProtectionRow` to the live controller.
public struct LiveNetworkProtectionRow: View {
    private let controller: NetGuardController
    private let legacy: LegacyFilterDetector?
    @Environment(\.panelActions) private var actions

    public init(controller: NetGuardController, legacy: LegacyFilterDetector? = nil) {
        self.controller = controller
        self.legacy = legacy
    }

    public var body: some View {
        NetworkProtectionRow(
            status: NetworkProtectionStatusModel(
                display: controller.display,
                settings: controller.settings,
                pauseEnds: controller.pauseEnds,
                legacyDetected: legacy?.isDetected ?? false
            ),
            watched: controller.settings.proxyWatch,
            alternative: controller.proxyAlternative,
            useAlternative: { controller.useProxyAlternative() },
            open: { actions.openMainSection(.networkProtection) }
        )
    }
}
