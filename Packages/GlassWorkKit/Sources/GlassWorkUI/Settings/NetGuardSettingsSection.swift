import AppKit
import GlassWorkCore
import NetGuardCore
import SwiftUI
import UniformTypeIdentifiers

/// The settings of network protection, under the status on its page: allowed countries, what to pause, the rule
/// list and the watches that pause traffic before the next country check.
public struct NetGuardSettingsSection: View {
    private let controller: NetGuardController
    @State private var rulesDraft: String
    @State private var countryToAdd = ""
    @State private var showsLists = false
    @State private var testDomain = ""

    public init(controller: NetGuardController) {
        self.controller = controller
        _rulesDraft = State(initialValue: controller.settings.rulesText)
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
                    Checks the country of your public IP address and pauses traffic when it is not one you allowed, \
                    for example when the VPN drops. GlassWork must keep running: without it the filter pauses listed \
                    traffic after a few seconds.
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
            SettingsGroup(loc("Allowed Countries")) {
                ForEach(settings.allowedCountries, id: \.self) { code in
                    SettingsRow("\(NetGuardText.flag(code)) \(NetGuardText.countryName(code))") {
                        SettingsButton(loc("Remove")) {
                            controller.updateSettings { $0.allowedCountries.removeAll { $0 == code } }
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
                    controller.updateSettings { $0.allowedCountries.append(code) }
                    countryToAdd = ""
                }
            }
            SettingsGroup(loc("What to Pause")) {
                SettingsRow(loc("When the country is wrong")) {
                    SettingsPopUp(
                        [
                            (value: BlockMode.blockListed, title: loc("Only the listed sites")),
                            (value: BlockMode.allowOnlyListed, title: loc("Everything except the listed sites")),
                        ],
                        selection: binding(\.mode)
                    )
                }
                SettingsDivider()
                rulesEditor
                    .padding(.vertical, 8)
            }
            SettingsGroup(loc("Check a domain")) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(loc("Domain to check"), text: $testDomain, prompt: Text(verbatim: "example.com"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                    NetGuardRuleCheckView(result: controller.checkRule(host: testDomain, draft: rulesDraft))
                }.padding(.vertical, 8)
            }
            SettingsGroup(loc("Pause Sooner")) {
                SettingsToggleRow(
                    loc("Pause until the first check after a network change or wake"), isOn: binding(\.strictMode)
                )
                SettingsDivider()
                SettingsToggleRow(loc("Pause when the country can’t be found out"), isOn: binding(\.blockWhenUnknown))
                SettingsDivider()
                SettingsToggleRow(loc("Pause when the VPN tunnel disappears"), isOn: binding(\.tunnelWatch))
            }
            SettingsGroup(loc("Appearance")) {
                SettingsToggleRow(loc("Hide the IP address"), isOn: binding(\.hideIP))
            }
            DisclosureGroup(loc("Advanced")) {
                NetGuardAdvancedSettings(settings: Binding(
                    get: { controller.settings },
                    set: { value in controller.updateSettings { $0.applyAdvanced(from: value) } }
                ))
            }
        }
    }

    // MARK: Rules

    private var rulesEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            QuickAddRow(
                knownLists: Set(controller.siteLists.availableNames),
                existingRules: rulesDraft,
                add: { append($0) }
            )
            TextEditor(text: $rulesDraft)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 120)
                // Saved after a short pause in typing: every save sends a new snapshot to the filter.
                .task(id: rulesDraft) {
                    guard rulesDraft != controller.settings.rulesText else { return }
                    try? await Task.sleep(for: .milliseconds(700))
                    guard !Task.isCancelled else { return }
                    controller.updateSettings { $0.rulesText = rulesDraft }
                }
                .onDisappear {
                    // Closing Settings within the pause must not lose the last edit.
                    if rulesDraft != controller.settings.rulesText {
                        controller.updateSettings { $0.rulesText = rulesDraft }
                    }
                }
            RuleIssueList(userIssues: RuleSet.parse(rulesDraft).issues, listIssues: controller.coordinator.listIssues)
            HStack {
                Text(loc("One rule per line: domain:, full:, keyword:, regexp:, geosite:, as in Xray."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(loc("Lists…")) { showsLists = true }
                Menu(loc("More")) {
                    Button(loc("Paste from Xray")) {
                        guard let text = NSPasteboard.general.string(forType: .string) else { return }
                        append(XrayImport.lines(from: text))
                    }
                    Button(loc("Add from File…")) { importRules() }
                    Button(loc("Save to File…")) { exportRules() }
                        .disabled(rulesDraft.isEmpty)
                }
                .fixedSize()
            }
            listsFooter
        }
        .sheet(isPresented: $showsLists) { listPicker }
    }

    private var listsFooter: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            SiteListsFooter(
                minutes: settings.listRefreshMinutes,
                lastUpdate: controller.siteLists.lastRefreshAt,
                isRefreshing: controller.siteLists.isRefreshing,
                missing: controller.siteLists.missingReferences(in: rulesDraft).count,
                now: context.date,
                setMinutes: { minutes in controller.updateSettings { $0.listRefreshMinutes = minutes } },
                updateNow: { controller.updateListsNow() }
            )
        }
    }

    private var listPicker: some View {
        let lists = controller.siteLists
        let used = Set(RuleSet.listReferences(in: rulesDraft).filter(\.filters.isEmpty).map(\.name))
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
            toggle: { name in rulesDraft = QuickAdd.toggling(list: name, in: rulesDraft) },
            done: { showsLists = false }
        )
    }

    /// Added below the current rules, so nothing typed before is lost.
    private func append(_ lines: String) {
        let trimmed = lines.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        rulesDraft = rulesDraft.isEmpty ? trimmed : rulesDraft + "\n" + trimmed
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
        try? (rulesDraft + "\n").write(to: url, atomically: true, encoding: .utf8)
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
