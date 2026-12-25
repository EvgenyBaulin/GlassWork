import AppKit
import GlassWorkCore
import SwiftUI

/// The apps that keep the Mac awake while they run, for the Keep Awake page.
public struct KeepAwakeAppsSection: View {
    private let store: SettingsStore
    @State private var runningApps: [KeepAwakeApp] = []

    public init(store: SettingsStore) {
        self.store = store
    }

    private var options: [String: String] {
        store.settings.module(.keepAwake)?.options ?? [:]
    }

    private var chosen: [String] {
        KeepAwakeTriggers(options: options).apps
    }

    private func save(_ apps: [String]) {
        store.update { $0.update(.keepAwake) { $0.options[ItemOption.keepAwakeApps] = KeepAwakeTriggers.stored(apps) } }
    }

    public var body: some View {
        KeepAwakeAppList(
            apps: chosen.map(KeepAwakeApp.init(bundleID:)),
            isOn: options.flag(ItemOption.keepAwakeWhileApps, default: false),
            addable: runningApps.filter { !chosen.contains($0.id) },
            add: { save(chosen + [$0]) },
            remove: { id in save(chosen.filter { $0 != id }) },
            choose: chooseApp
        )
        .task { runningApps = KeepAwakeApp.running() }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = loc("Add")
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        let picked = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        save(chosen + picked)
    }
}

/// An app on the list, with the name and icon macOS gives it. An app that is not installed shows its identifier.
struct KeepAwakeApp: Identifiable, Equatable {
    let id: String
    let name: String
    let icon: NSImage?

    init(id: String, name: String, icon: NSImage? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
    }

    init(bundleID: String) {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let name = url.map { FileManager.default.displayName(atPath: $0.path(percentEncoded: false)) }
        self.init(
            id: bundleID,
            name: MediaAppName.localized(
                bundleID: bundleID,
                fallback: name.map { $0.hasSuffix(".app") ? String($0.dropLast(4)) : $0 } ?? bundleID
            ),
            icon: url.map { NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false)) }
        )
    }

    /// Apps with a Dock icon that run now, by name.
    static func running() -> [KeepAwakeApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                app.bundleIdentifier.map { KeepAwakeApp(id: $0, name: app.localizedName ?? $0, icon: app.icon) }
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func == (lhs: KeepAwakeApp, rhs: KeepAwakeApp) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name
    }
}

struct KeepAwakeAppList: View {
    let apps: [KeepAwakeApp]
    let isOn: Bool
    var addable: [KeepAwakeApp] = []
    var add: (String) -> Void = { _ in }
    var remove: (String) -> Void = { _ in }
    var choose: () -> Void = {}

    var body: some View {
        Section {
            if apps.isEmpty {
                Text(loc("No apps chosen yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            KeyboardNavigationRows(apps, activate: { remove($0.id) }) { app in
                HStack(spacing: 8) {
                    icon(app)
                    Text(verbatim: app.name)
                    Spacer()
                    Button(loc("Remove")) { remove(app.id) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            Menu(loc("Add App")) {
                ForEach(addable) { app in
                    Button(app.name) { add(app.id) }
                }
                if !addable.isEmpty {
                    Divider()
                }
                Button(loc("Choose an App…"), action: choose)
            }
            .fixedSize()
        } header: {
            Text(loc("Apps that keep this Mac awake"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    isOn
                        ? loc("Keep Awake stays on while any of these apps is running.")
                        : loc("Used once “Turn on while chosen apps are running” is on.")
                )
                Text(loc("If you turn Keep Awake off while a condition holds, it stays off until they all end."))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func icon(_ app: KeepAwakeApp) -> some View {
        if let image = app.icon {
            Image(nsImage: image).resizable().frame(width: 18, height: 18)
        } else {
            Image(systemName: "app.dashed").frame(width: 18, height: 18).foregroundStyle(.secondary)
        }
    }
}
