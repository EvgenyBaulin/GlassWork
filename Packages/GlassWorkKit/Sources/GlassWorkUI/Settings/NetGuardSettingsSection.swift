import AppKit
import GlassWorkCore
import NetGuardCore
import SwiftUI
import UniformTypeIdentifiers

/// The settings of network protection, under the status on its page: allowed countries, what to pause, the rule
/// list and the watches that pause traffic before the next country check.
public struct NetGuardSettingsSection: View {
    private let controller: NetGuardController
    @State private var draft: RulesDraft
    @State private var countryToAdd = ""
    @State private var turnedOn = false
    @State private var showsLists = false
    @State private var testDomain = ""
    @State private var showsAdvanced: Bool

    public init(controller: NetGuardController) {
        self.init(controller: controller, showsAdvanced: false)
    }

    /// `showsAdvanced` opens the disclosure from the start, so a snapshot can draw what is in it.
    init(controller: NetGuardController, showsAdvanced: Bool) {
        self.controller = controller
        _draft = State(initialValue: RulesDraft(controller.settings.rulesText))
        _showsAdvanced = State(initialValue: showsAdvanced)
    }

    private var settings: GuardSettings {
        controller.settings
    }

    public var body: some View {
        // A damaged file refuses every edit, so no control is offered beside the way out.
        if settings.unreadable {
            NetGuardDamagedSettings(error: controller.store.saveError) { controller.resetSettings() }
        } else {
            controls
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("Country Check")) {
                SettingsRow(
                    loc("Allowed countries only"),
                    caption: loc("""
                    Checks which country the internet sees you in. If it is not one you allowed, for example \
                    when the VPN disconnects, the internet is paused as chosen below. Keep GlassWork running: \
                    without it the listed sites are paused after a few seconds.
                    """)
                )
                if !NetGuardText.hasEnoughSources(settings) {
                    SettingsDivider()
                    SettingsRow(
                        NetGuardText.tooFewSources,
                        systemImage: "exclamationmark.triangle.fill",
                        imageTint: Palette.orange
                    )
                }
            }
            countryGroup
            SettingsGroup(loc("What to Pause")) {
                SettingsRow(loc("If the country is not allowed")) {
                    SettingsPopUp(
                        [
                            (value: BlockMode.blockListed, title: loc("Only the listed sites")),
                            (value: BlockMode.allowOnlyListed, title: loc("Everything except the listed sites")),
                        ],
                        selection: binding(\.mode)
                    )
                }
                SettingsDivider()
                siteList
                    .padding(.vertical, 8)
            }
            SettingsGroup(loc("Pause in advance")) {
                SettingsToggleRow(
                    loc("Pause until the first check after a network change or wake"), isOn: binding(\.strictMode)
                )
                SettingsDivider()
                SettingsToggleRow(loc("Pause when the country can’t be found out"), isOn: binding(\.blockWhenUnknown))
                SettingsDivider()
                SettingsToggleRow(loc("Pause when the VPN disconnects"), isOn: binding(\.tunnelWatch))
            }
            SettingsGroup(loc("Appearance")) {
                SettingsToggleRow(
                    loc("Don’t show my IP address on screen"),
                    caption: loc("Only hides the number in GlassWork. Websites still see your address."),
                    isOn: binding(\.hideIP)
                )
            }
            DisclosureGroup(loc("Advanced"), isExpanded: $showsAdvanced) {
                advanced
            }
        }
        // Here rather than on the text editor: the site list edits the same draft with "Advanced" closed.
        // Saved after a short pause in typing: every save sends a new snapshot to the filter.
        .task(id: draft.text) {
            guard draft.isEdited else { return }
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            saveDraft()
        }
        // Another editor of the same rules (the page and a Dock sheet) saved.
        .onChange(of: controller.settings.rulesText) { _, saved in draft.sync(saved: saved) }
        // Closing Settings within the pause must not lose the last edit.
        .onDisappear { saveDraft() }
        .sheet(isPresented: $showsLists) { listPicker }
    }

    private func saveDraft() {
        draft.sync(saved: controller.settings.rulesText)
        guard draft.isEdited else { return }
        let text = draft.text
        controller.updateSettings { $0.rulesText = text }
        draft.sync(saved: controller.settings.rulesText)
    }

    // MARK: Countries

    private var countryGroup: some View {
        SettingsGroup(loc("Allowed Countries")) {
            ForEach(settings.allowedCountries, id: \.self) { code in
                SettingsRow("\(NetGuardText.flag(code)) \(NetGuardText.countryName(code))") {
                    SettingsButton(loc("Remove")) {
                        controller.removeCountry(code)
                        turnedOn = false
                    }
                }
                SettingsDivider()
            }
            SettingsRow(loc("Add Country")) {
                SettingsPopUp(
                    [(value: "", title: loc("Choose…"))] + Self.countries
                        .filter { !settings.allowedCountries.contains($0) }
                        .map { (value: $0, title: "\(NetGuardText.flag($0)) \(NetGuardText.countryName($0))") },
                    selection: $countryToAdd
                )
            }
            .onChange(of: countryToAdd) { _, code in
                guard !code.isEmpty else { return }
                if controller.addCountry(code) {
                    turnedOn = true
                }
                countryToAdd = ""
            }
            NetGuardCountryNote(hasCountries: !settings.allowedCountries.isEmpty, turnedOn: turnedOn)
        }
    }

    // MARK: Sites

    private var siteList: some View {
        VStack(alignment: .leading, spacing: 8) {
            QuickAddRow(
                knownLists: Set(controller.siteLists.availableNames),
                existingRules: draft.text,
                add: { append($0) }
            )
            NetGuardSiteRows(entries: RuleEntry.entries(in: draft.text)) { entry in
                draft.text = RuleEntry.removing(entry, from: draft.text)
            }
            if !RuleSet.parse(draft.text).issues.isEmpty || !controller.coordinator.listIssues.isEmpty {
                Text(loc("Some lines can’t be used. See them under “Advanced”."))
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.orange.asText)
            }
            Button(loc("Lists…")) { showsLists = true }
            if !RuleSet.listReferences(in: draft.text).isEmpty {
                listsFooter
            }
        }
    }

    // MARK: Advanced

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsNote(loc("You don’t normally need to change these."))
            SettingsGroup(loc("Sites as text")) {
                rulesEditor
                    .padding(.vertical, 8)
            }
            SettingsGroup(loc("Check a site")) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(loc("Site to check"), text: $testDomain, prompt: Text(verbatim: "example.com"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                    NetGuardRuleCheckView(result: controller.checkRule(host: testDomain, draft: draft.text))
                }.padding(.vertical, 8)
            }
            SettingsGroup(loc("Local proxy")) {
                ProxyWatchSettings(
                    endpoint: settings.proxyWatch, alternative: controller.proxyAlternative,
                    detect: { await controller.detectLocalProxy() },
                    setEndpoint: { endpoint in controller.updateSettings { $0.proxyWatch = endpoint } },
                    useAlternative: { controller.useProxyAlternative() }
                )
            }
            NetGuardAdvancedSettings(settings: Binding(
                get: { controller.settings },
                set: { value in controller.updateSettings { $0.applyAdvanced(from: value) } }
            ))
        }
    }

    private var rulesEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $draft.text)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 120)
            RuleIssueList(userIssues: RuleSet.parse(draft.text).issues, listIssues: controller.coordinator.listIssues)
            HStack {
                Text(loc("One rule per line: domain:, full:, keyword:, regexp:, geosite:, as in Xray."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu(loc("More")) {
                    Button(loc("Paste from Xray")) {
                        guard let text = NSPasteboard.general.string(forType: .string) else { return }
                        append(XrayImport.lines(from: text))
                    }
                    Button(loc("Add from File…")) { importRules() }
                    Button(loc("Save to File…")) { exportRules() }
                        .disabled(draft.text.isEmpty)
                }
                .fixedSize()
            }
        }
    }

    private var listsFooter: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            SiteListsFooter(
                minutes: settings.listRefreshMinutes,
                lastUpdate: controller.siteLists.lastRefreshAt,
                isRefreshing: controller.siteLists.isRefreshing,
                missing: controller.siteLists.missingReferences(in: draft.text).count,
                now: context.date,
                setMinutes: { minutes in controller.updateSettings { $0.listRefreshMinutes = minutes } },
                updateNow: { controller.updateListsNow() }
            )
        }
    }

    private var listPicker: some View {
        let lists = controller.siteLists
        let used = Set(RuleSet.listReferences(in: draft.text).filter(\.filters.isEmpty).map(\.name))
        let rows = lists.availableNames.map { name -> SiteListRowModel in
            let info = lists.info(for: name)
            return SiteListRowModel(
                name: name,
                isOn: used.contains(name),
                entryCount: info.entryCount,
                checkedAt: info.checkedAt,
                failed: info.failed
            )
        }
        return SiteListPicker(
            rows: rows,
            toggle: { name in draft.text = QuickAdd.toggling(list: name, in: draft.text) },
            done: { showsLists = false }
        )
    }

    /// Added below the current rules, so nothing typed before is lost.
    private func append(_ lines: String) {
        let trimmed = lines.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draft.text = draft.text.isEmpty ? trimmed : draft.text + "\n" + trimmed
    }

    private func importRules() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return }
        // A saved rule file is one rule per line already; quotes and commas are cleaned per line by RuleSet.
        append(text)
    }

    private func exportRules() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = loc("Network protection rules") + ".txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? (draft.text + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    static func issueText(_ issue: RuleIssue) -> String {
        let line = issue.line
        return switch issue.kind {
        case let .unknownPrefix(prefix): loc("Line \(line): unknown prefix “\(prefix)”")
        case .emptyValue: loc("Line \(line): empty value")
        case .invalidRegex: loc("Line \(line): invalid regular expression")
        case .unsafeRegex: loc("Line \(line): regular expression is too long or repeats a repeated group")
        case .nonASCIIRegex: loc("Line \(line): regular expression may use only Latin letters, digits and symbols")
        case .regexMatchesEverything: loc("Line \(line): regular expression matches every site")
        case .regexBudgetExceeded: loc("Line \(line): too many slow regular expressions, this one is not used")
        case let .unsupported(prefix): loc("Line \(line): “\(prefix)” is not supported")
        case let .invalidListName(name): loc("Line \(line): “\(name)” is not a valid list name")
        }
    }

    // MARK: Helpers

    private func binding<Value>(_ keyPath: WritableKeyPath<GuardSettings, Value>) -> Binding<Value> {
        Binding(
            get: { controller.settings[keyPath: keyPath] },
            set: { value in controller.updateSettings { $0[keyPath: keyPath] = value } }
        )
    }

    /// ISO country codes, sorted by their name in the current language.
    private static let countries: [String] = Locale.Region.isoRegions
        .map(\.identifier)
        .filter { $0.count == 2 && $0.allSatisfy(\.isLetter) }
        .sorted { NetGuardText.countryName($0) < NetGuardText.countryName($1) }
}
