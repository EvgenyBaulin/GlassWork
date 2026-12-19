import GlassWorkCore
import SwiftUI

/// Language, clock, first day of the week and temperature.
public struct RegionalSection: View {
    @Binding private var settings: RegionalSettings
    @Binding private var temperature: TemperatureUnit
    /// The language the app started in. Its own text switches at once, but menus and dialogs drawn by macOS only
    /// after a restart, so the note shows while the choice differs.
    private let runningLanguage: AppLanguage
    @Environment(\.locale) private var locale

    public init(
        settings: Binding<RegionalSettings>,
        temperature: Binding<TemperatureUnit>,
        runningLanguage: AppLanguage
    ) {
        _settings = settings
        _temperature = temperature
        self.runningLanguage = runningLanguage
    }

    public var body: some View {
        SettingsGroup(loc("Language and formats")) {
            SettingsRow(loc("Language")) {
                SettingsSegmented([
                    (AppLanguage.system, loc("regional.system")),
                    (AppLanguage.english, "English"),
                    (AppLanguage.russian, "Русский"),
                ], selection: $settings.language)
            }
            if settings.language != runningLanguage {
                SettingsRow(loc("System menus and dialogs switch after GlassWork restarts."), height: 24)
                    .font(.system(size: 11))
                    .foregroundStyle(PageStyle.caption)
            }
            SettingsDivider()
            SettingsRow(loc("Time format")) {
                SettingsSegmented([
                    (TimeFormat.system, loc("regional.system")),
                    (TimeFormat.twelveHour, loc("12-hour")),
                    (TimeFormat.twentyFourHour, loc("24-hour")),
                ], selection: $settings.timeFormat)
            }
            SettingsDivider()
            SettingsRow(loc("First day of week")) {
                SettingsPopUp([
                    (FirstWeekday.system, loc("regional.systemWeekday \(systemWeekday)")),
                    (FirstWeekday.monday, loc("Monday")),
                    (FirstWeekday.sunday, loc("Sunday")),
                ], selection: $settings.firstWeekday)
            }
            SettingsDivider()
            SettingsRow(loc("Temperature"), height: 32) {
                SettingsSegmented([
                    (TemperatureUnit.system, loc("regional.system")),
                    (TemperatureUnit.celsius, "°C"),
                    (TemperatureUnit.fahrenheit, "°F"),
                ], selection: $temperature)
            }
        }
    }

    /// The weekday the system starts the week on, in words.
    private var systemWeekday: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let first = locale.firstDayOfWeek
        let index = switch first {
        case .sunday: 0
        case .monday: 1
        case .tuesday: 2
        case .wednesday: 3
        case .thursday: 4
        case .friday: 5
        case .saturday: 6
        @unknown default: 1
        }
        return calendar.weekdaySymbols[index]
    }
}

/// The background rebuild: whether it is on, when it last built and when it checks next. The switch and
/// "Rebuild now" work when the app knows its source checkout; without one they only show the state.
public struct AutoUpdateSection<SoftwareUpdates: View>: View {
    private let status: AutoUpdateStatus
    private let hasLog: Bool
    private let usesLocalBuild: Bool
    private let checkoutPath: String?
    private let control: AutoUpdateControlState
    private let setEnabled: (Bool) -> Void
    private let rebuild: () -> Void
    private let viewLog: () -> Void
    private let softwareUpdates: SoftwareUpdates
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    public init(
        status: AutoUpdateStatus,
        hasLog: Bool,
        usesLocalBuild: Bool,
        checkoutPath: String? = nil,
        control: AutoUpdateControlState = AutoUpdateControlState(),
        setEnabled: @escaping (Bool) -> Void = { _ in },
        rebuild: @escaping () -> Void = {},
        viewLog: @escaping () -> Void,
        @ViewBuilder softwareUpdates: () -> SoftwareUpdates
    ) {
        self.status = status
        self.hasLog = hasLog
        self.usesLocalBuild = usesLocalBuild
        self.checkoutPath = checkoutPath
        self.control = control
        self.setEnabled = setEnabled
        self.rebuild = rebuild
        self.viewLog = viewLog
        self.softwareUpdates = softwareUpdates()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsGroup(loc("Updates")) {
                softwareUpdates
                SettingsToggleRow(
                    loc("Update automatically"),
                    caption: checkoutPath != nil || status.isInstalled
                        ? loc("Builds the latest version from main every \(AutoUpdate.intervalDays) days")
                        : loc("Turn it on in Terminal: make auto-update-on"),
                    isOn: Binding(get: { status.isInstalled }, set: setEnabled)
                )
                .disabled(checkoutPath == nil || control.isBusy)
                if let checkoutPath {
                    SettingsDivider()
                    SettingsRow(loc("Source checkout")) {
                        Text(checkoutPath).font(.system(size: 11)).foregroundStyle(PageStyle.caption)
                            .lineLimit(1).truncationMode(.middle).help(checkoutPath)
                    }
                }
                SettingsDivider()
                SettingsRow(loc("Last build")) {
                    Text(status.lastBuild.map { text($0, time: true) } ?? loc("Never"))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(PageStyle.value)
                }
                if status.isInstalled {
                    SettingsDivider()
                    SettingsRow(loc("Next check")) {
                        Text(text(status.nextCheck, time: false)).font(.system(size: 12))
                            .foregroundStyle(PageStyle.value)
                    }
                }
                SettingsDivider()
                SettingsButtonRow {
                    SettingsButton(control.isBuilding ? loc("Building…") : loc("Rebuild now"), action: rebuild)
                        .disabled(checkoutPath == nil || control.isBusy)
                    SettingsButton(loc("Show log"), action: viewLog).disabled(!hasLog)
                    Spacer(minLength: 0)
                    Text(status.isInstalled ? loc("Status: on") : loc("Status: off"))
                        .font(.system(size: 11))
                        .foregroundStyle(status.isInstalled ? PageStyle.green : PageStyle.caption)
                }
            }
            if control.isBusy || control.result != nil {
                Text(resultText)
                    .font(.system(size: 11))
                    .foregroundStyle(
                        control.result == .failed || control.result == .timedOut ? PageStyle.red : PageStyle.caption
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }
            Text(footer)
                .font(.system(size: 11))
                .foregroundStyle(PageStyle.caption)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
        }
    }

    private var resultText: String {
        if control.isBuilding { return loc("Building…") }
        if control.isBusy { return loc("Updating…") }
        switch control.result {
        case .succeeded: return loc("Completed")
        case .failed: return loc("Update failed. Show log for details.")
        case .timedOut: return loc("Update timed out. Show log for details.")
        case nil: return status.isInstalled ? loc("Status: on") : loc("Status: off")
        }
    }

    private var footer: String {
        let explanation = checkoutPath == nil
            ? loc("Read-only status. Manage in Terminal: make auto-update-on / make auto-update-off.")
            : loc("Builds from the source checkout above and installs over this app.")
        return usesLocalBuild
            ? loc("Updates are installed by the local build") + ". " + explanation
            : explanation
    }

    /// "Sat 31 Oct, 03:12" or "Thu 5 Nov", in the user's clock.
    private func text(_ date: Date, time: Bool) -> String {
        var style = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated)
        if time {
            style = style.hour().minute()
        }
        style.timeZone = timeZone
        return date.formatted(style.regional(RegionalFormat.settings, base: locale))
    }
}

/// What happens to temporary choices when the app launches again.
public struct SessionRestoreSection: View {
    @Binding private var behavior: SessionRestoreBehavior

    public init(behavior: Binding<SessionRestoreBehavior>) { _behavior = behavior }

    public var body: some View {
        SettingsGroup(loc("Session")) {
            SettingsRow(loc("After GlassWork restarts")) {
                SettingsPopUp([
                    (SessionRestoreBehavior.withUndo, loc("Restore with undo (10 s)")),
                    (SessionRestoreBehavior.silently, loc("Restore silently")),
                    (SessionRestoreBehavior.never, loc("Don’t restore")),
                ], selection: $behavior)
            }
        }
    }
}
