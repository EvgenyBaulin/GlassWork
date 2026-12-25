import AppKit
import GlassWorkCore
import SwiftUI

/// What pasting on click needs from macOS; only the app can ask.
public struct PasteAccess: Sendable {
    var isTrusted: @MainActor @Sendable () -> Bool
    var request: @MainActor @Sendable () -> Void
    var openSettings: @MainActor @Sendable () -> Void

    public init(
        isTrusted: @escaping @MainActor @Sendable () -> Bool = { true },
        request: @escaping @MainActor @Sendable () -> Void = {},
        openSettings: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.isTrusted = isTrusted
        self.request = request
        self.openSettings = openSettings
    }
}

public extension EnvironmentValues {
    @Entry var pasteAccess = PasteAccess()
}

public struct ClipboardSettingsSection: View {
    private let store: SettingsStore
    @State private var runningApps: [KeepAwakeApp] = []
    @Environment(\.pasteAccess) private var access

    public init(store: SettingsStore) {
        self.store = store
    }

    public var body: some View {
        let excluded = store.settings.clipboard.excludedApps
        ClipboardSettingsContent(
            settings: Binding(
                get: { store.settings.clipboard },
                set: { value in store.update { $0.clipboard = value } }
            ),
            excluded: excluded.map(KeepAwakeApp.init(bundleID:)),
            addable: runningApps.filter { !excluded.contains($0.id) },
            isAccessibilityTrusted: access.isTrusted(),
            chooseApp: chooseApps,
            openAccessibility: access.openSettings,
            pasteOnClickChanged: { value in
                // macOS is asked for Accessibility only when the switch goes on.
                if value, !access.isTrusted() {
                    access.request()
                }
            }
        )
        .task { runningApps = KeepAwakeApp.running() }
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = loc("Add")
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        let chosen = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        store.update { settings in
            settings.clipboard.excludedApps += chosen.filter { !settings.clipboard.excludedApps.contains($0) }
        }
    }
}

/// What the history collects and how long it keeps it. The panel, the main window and the Dock share the history.
struct ClipboardSettingsContent: View {
    @Binding var settings: ClipboardSettings
    var excluded: [KeepAwakeApp] = []
    var addable: [KeepAwakeApp] = []
    var isAccessibilityTrusted = true
    var chooseApp: () -> Void = {}
    var openAccessibility: () -> Void = {}
    var pasteOnClickChanged: (Bool) -> Void = { _ in }
    @State var showsAdvanced = false
    @State private var newApp = ""

    private static let retentionChoices = [1, 7, 30, 90, 365]
    private static let imageLimits = [1, 2, 5, 10]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            show
            data
            appearance
            apps
            advanced
        }
    }

    private var show: some View {
        SettingsGroup(loc("What to show")) {
            ForEach(Array(ClipboardKind.allCases.enumerated()), id: \.element) { index, kind in
                if index > 0 { SettingsDivider() }
                SettingsToggleRow(Self.title(kind), isOn: Binding(
                    get: { settings.saves(kind) },
                    set: { settings.setSaves(kind, $0) }
                ))
            }
            SettingsDivider()
            SettingsNote(loc("Turning a type off stops saving it. What is already in the history stays."))
        }
    }

    private var data: some View {
        SettingsGroup(loc("History")) {
            SettingsToggleRow(loc("Keep a clipboard history"), isOn: $settings.isRecording)
            SettingsDivider()
            SettingsRow(loc("Keep for")) {
                // The value sits beside its stepper, not at the far side of the row.
                HStack(spacing: 6) {
                    Text(loc("\(settings.retentionDays) days")).monospacedDigit()
                    Stepper(loc("Keep for"), value: $settings.retentionDays, in: 1 ... 365).labelsHidden()
                }
            }
            SettingsDivider()
            SettingsRow(loc("History size")) {
                SettingsPopUp(
                    ClipboardSettings.historyLimits.map { ($0, loc("\($0) items")) },
                    selection: $settings.historyLimit
                )
            }
            SettingsDivider()
            SettingsRow(loc("Maximum image size")) {
                SettingsPopUp(
                    Self.imageLimits.map { ($0 * 1_000_000, loc("\($0) MB")) },
                    selection: $settings.imageByteLimit
                )
            }
        }
    }

    private var appearance: some View {
        SettingsGroup(loc("Behaviour")) {
            SettingsToggleRow(loc("Show the last item in the menu bar"), isOn: $settings.showsLastItem)
            SettingsDivider()
            SettingsToggleRow(loc("Paste on click"), isOn: Binding(
                get: { settings.pasteOnClick },
                set: { value in
                    settings.pasteOnClick = value
                    pasteOnClickChanged(value)
                }
            ))
            SettingsDivider()
            SettingsToggleRow(loc("Paste as plain text by default"), isOn: $settings.pastesPlainByDefault)
            if settings.pasteOnClick, !isAccessibilityTrusted {
                SettingsDivider()
                SettingsRow(loc("Needs Accessibility")) {
                    Button(loc("Open System Settings"), action: openAccessibility)
                }
            }
            SettingsDivider()
            SettingsNote(loc("Stored on this Mac, not encrypted. Pinned items are kept until you delete them."))
        }
    }

    private var apps: some View {
        SettingsGroup(loc("Never record from these apps")) {
            KeyboardNavigationRows(excluded, activate: { remove($0.id) }) { app in
                SettingsRow(app.name, caption: app.name == app.id ? nil : app.id) {
                    SettingsButton(loc("Remove")) { remove(app.id) }
                }
                SettingsDivider()
            }
            SettingsRow(loc("Apps")) {
                Menu(loc("Add App")) {
                    ForEach(addable) { app in
                        Button(app.name) { add(app.id) }
                    }
                    if !addable.isEmpty { Divider() }
                    Button(loc("Choose an App…"), action: chooseApp)
                }
                .fixedSize()
            }
        }
    }

    private var advanced: some View {
        SettingsCard {
            DisclosureGroup(loc("Advanced"), isExpanded: $showsAdvanced) {
                VStack(alignment: .leading, spacing: 0) {
                    kindRows
                    HStack {
                        TextField(loc("Bundle identifier"), text: $newApp).onSubmit(addTyped)
                        Button(loc("Add"), action: addTyped).disabled(newApp.isEmpty)
                    }
                    .padding(.vertical, 6)
                    Button(loc("Restore history defaults")) { settings = settings.restoringDefaults() }
                        .padding(.bottom, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.vertical, 8)
        }
    }

    private var kindRows: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Text(loc("Retention period")).frame(width: 110, alignment: .leading)
                Text(loc("Entry limit")).frame(width: 126, alignment: .leading)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.primary.opacity(0.60))
            .frame(height: 20)
            kindRuleRows
        }
    }

    private var kindRuleRows: some View {
        ForEach(ClipboardKind.allCases, id: \.self) { kind in
            SettingsRow(Self.title(kind)) {
                HStack(spacing: 10) {
                    SettingsPopUp(
                        [(0, loc("As above"))] + Self.retentionChoices.map { ($0, loc("\($0) days")) },
                        selection: rule(kind, \.retentionDays)
                    )
                    .frame(width: 110)
                    .accessibilityLabel(loc("Retention period"))
                    SettingsPopUp(
                        [(0, loc("As above"))] + ClipboardSettings.kindLimits.map { ($0, loc("\($0) items")) },
                        selection: rule(kind, \.limit)
                    )
                    .frame(width: 126)
                    .accessibilityLabel(loc("Entry limit"))
                }
            }
        }
    }

    static func title(_ kind: ClipboardKind) -> String {
        switch kind {
        case .text: loc("Text")
        case .link: loc("Links")
        case .image: loc("Images")
        case .file: loc("Files")
        case .color: loc("Colors")
        }
    }

    private func rule(_ kind: ClipboardKind, _ path: WritableKeyPath<ClipboardKindRule, Int>) -> Binding<Int> {
        Binding(
            get: { settings.rule(for: kind)[keyPath: path] },
            set: { value in
                var rule = settings.rule(for: kind)
                rule[keyPath: path] = value
                settings.kindRules[kind.rawValue] = rule
            }
        )
    }

    private func add(_ id: String) {
        guard !id.isEmpty, !settings.excludedApps.contains(id) else { return }
        settings.excludedApps.append(id)
    }

    private func addTyped() {
        add(newApp.trimmingCharacters(in: .whitespaces))
        newApp = ""
    }

    private func remove(_ id: String) {
        settings.excludedApps.removeAll { $0 == id }
    }
}
