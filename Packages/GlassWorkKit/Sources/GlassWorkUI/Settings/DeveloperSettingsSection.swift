import GlassWorkCore
import SwiftUI

public struct DeveloperSettingsSection: View {
    public static let modules: Set<ModuleID> = [.git, .docker, .devServers, .github, .simulators]
    let module: ModuleID
    let store: SettingsStore
    let snapshot: WidgetSnapshot?

    public init(module: ModuleID, store: SettingsStore, snapshot: WidgetSnapshot? = nil) {
        self.module = module
        self.store = store
        self.snapshot = snapshot
    }

    public var body: some View {
        DeveloperSettingsContent(module: module, values: Binding(
            get: { store.settings.module(module)?.options ?? [:] },
            set: { values in store.update { $0.update(module) { $0.options = values } } }
        ), snapshot: snapshot, store: store)
    }
}

/// What the module lists, how it collects it and the exact identifiers for sources that are not there now.
struct DeveloperSettingsContent: View {
    /// Stored when every source is switched off: an empty value means all of them.
    private static let nothing = "__none__"

    let module: ModuleID
    @Binding var values: [String: String]
    @State var showsAdvanced = false
    var snapshot: WidgetSnapshot?
    var store: SettingsStore?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("What to show")) {
                if module == .docker {
                    SettingsRow(loc("Container status")) {
                        SettingsPopUp([
                            ("all", loc("All")),
                            ("running", loc("Running")),
                            ("stopped", loc("Stopped")),
                        ], selection: binding("containerStatus", "all"))
                    }
                    SettingsDivider()
                }
                ForEach(keys, id: \.self) { key in
                    sourceRows(key)
                    SettingsDivider()
                }
                SettingsRow(loc("Applies to the menu bar, panels, Dock and widgets."))
            }
            data
            SettingsGroup(loc("Advanced")) {
                DisclosureGroup(loc("Enter sources by hand"), isExpanded: $showsAdvanced) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(loc("Enter one exact source per line. Missing sources stay hidden until they return."))
                            .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
                        ForEach(keys, id: \.self) { manualField($0) }
                    }
                }
                .padding(.vertical, 8)
                SettingsDivider()
                SettingsButtonRow {
                    SettingsButton(loc("Restore display defaults")) {
                        values = DeveloperDisplayOptions.resetting(values)
                    }
                }
            }
        }
    }

    /// Settings of the collector itself; GitHub and Simulators have none.
    @ViewBuilder private var data: some View {
        if let store, [.git, .docker, .devServers].contains(module) {
            SettingsGroup(loc("Data")) {
                let specs = ModuleOptionSpec.rows(for: module)
                ForEach(specs) { spec in
                    if spec.id != specs.first?.id { SettingsDivider() }
                    specRow(spec, store: store)
                }
                if module == .docker {
                    SettingsDivider()
                    dockerTool(store)
                }
                if module == .devServers {
                    SettingsDivider()
                    SettingsRow(loc("Open in")) {
                        BrowserPicker(selection: option(store, DeveloperOptions.Key.openIn)) {
                            set(store, DeveloperOptions.Key.openIn, $0)
                        }
                        .labelsHidden().fixedSize()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func specRow(_ spec: ModuleOptionSpec, store: SettingsStore) -> some View {
        let value = Binding(
            get: { spec.read(store.settings) },
            set: { new in store.update { spec.write(&$0, new) } }
        )
        switch spec.kind {
        case .toggle:
            SettingsToggleRow(spec.localizedTitle, isOn: Binding(
                get: { value.wrappedValue == "true" },
                set: { value.wrappedValue = String($0) }
            ))
        case let .choice(choices):
            SettingsRow(spec.localizedTitle) {
                SettingsPopUp(
                    choices.map { ($0.value, loc(String.LocalizationValue($0.title))) },
                    selection: value
                )
            }
        case let .text(placeholder):
            SettingsRow(spec.localizedTitle) {
                TextField("", text: value, prompt: Text(verbatim: placeholder))
                    .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 260)
            }
        default:
            OptionRow(spec: spec, store: store)
        }
    }

    private func dockerTool(_ store: SettingsStore) -> some View {
        let path = option(store, DeveloperOptions.Key.dockerPath)
        return SettingsRow(loc("Command line tool"), caption: path ?? loc("Automatic")) {
            Button(loc("Choose docker…")) {
                DockerBinaryPicker.choose { set(store, DeveloperOptions.Key.dockerPath, $0) }
            }
            if path != nil {
                Button(loc("Use automatic")) { set(store, DeveloperOptions.Key.dockerPath, nil) }
            }
        }
    }

    private func option(_ store: SettingsStore, _ key: String) -> String? {
        store.settings.module(module)?.options[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    private func set(_ store: SettingsStore, _ key: String, _ value: String?) {
        store.update { $0.update(module) { $0.options[key] = value } }
    }

    private func binding(_ key: String, _ fallback: String) -> Binding<String> {
        Binding(get: { values[key] ?? fallback }, set: { values[key] = $0 })
    }

    private var keys: [String] {
        switch module {
        case .git: ["shownRepositories"]
        case .docker: ["containerIDs", "containerProjects"]
        case .devServers: ["serverProjects", "allowedPorts"]
        case .github: ["githubRepositories"]
        case .simulators: ["favouriteDevices", "simulatorRuntimes"]
        default: []
        }
    }

    @ViewBuilder
    private func sourceRows(_ key: String) -> some View {
        let rows = sources(key)
        let selected = DeveloperOptions.decode(values[key])
        SettingsRow(title(for: key), caption: rows.isEmpty ? loc("Nothing found yet") : nil) {
            if !selected.isEmpty {
                Button(loc("Show all")) { values[key] = nil }
            }
        }
        ForEach(rows, id: \.id) { source in
            SettingsRow(source.name) {
                if ["shownRepositories", "favouriteDevices"].contains(key) {
                    Button { moveUp(source.id, key: key, rows: rows) } label: { Image(systemName: "arrow.up") }
                        .help(loc("Move up"))
                        // A hidden row has no place in the order, so there is nothing to move.
                        .disabled(rows.first?.id == source.id || !(selected.isEmpty || selected.contains(source.id)))
                }
                SetupSwitch(isOn: isShown(source.id, key: key, rows: rows))
            }
            .padding(.leading, 12)
        }
        let missing = selected.filter { id in id != Self.nothing && !rows.contains { $0.id == id } }
        if !missing.isEmpty {
            SettingsRow(loc("Source is no longer available"), caption: missing.joined(separator: ", "))
        }
    }

    private func isShown(_ id: String, key: String, rows: [Source]) -> Binding<Bool> {
        Binding(get: {
            let selected = DeveloperOptions.decode(values[key])
            return selected.isEmpty || selected.contains(id)
        }, set: { enabled in
            var selected = DeveloperOptions.decode(values[key])
            if selected.isEmpty { selected = rows.map(\.id) }
            selected.removeAll { $0 == id || $0 == Self.nothing }
            if enabled { selected.append(id) }
            values[key] = selected.isEmpty ? Self.nothing : selected.joined(separator: "\n")
        })
    }

    private func moveUp(_ id: String, key: String, rows: [Source]) {
        let order = DeveloperSourceOrder.movingUp(
            id, selected: DeveloperOptions.decode(values[key]), available: rows.map(\.id)
        )
        values[key] = order.joined(separator: "\n")
    }

    private func title(for key: String) -> String {
        switch key {
        case "shownRepositories", "githubRepositories": loc("Repositories")
        case "containerIDs": loc("Containers")
        case "containerProjects": loc("Compose projects")
        case "serverProjects": loc("Server projects")
        case "allowedPorts": loc("Ports")
        case "favouriteDevices": loc("Devices")
        default: loc("Simulator runtimes")
        }
    }

    private func manualTitle(for key: String) -> String {
        switch key {
        case "shownRepositories": loc("Repository paths in display order")
        case "containerIDs": loc("Container IDs")
        case "containerProjects": loc("Compose projects")
        case "serverProjects": loc("Server projects")
        case "allowedPorts": loc("Allowed ports")
        case "githubRepositories": loc("GitHub repositories (owner/name)")
        case "favouriteDevices": loc("Favourite device IDs in display order")
        default: loc("Simulator runtimes")
        }
    }

    private func manualField(_ key: String) -> some View {
        let isNothing = values[key] == Self.nothing
        return SettingsRow(manualTitle(for: key)) {
            TextField(
                "",
                text: Binding(get: { isNothing ? "" : values[key] ?? "" }, set: { values[key] = $0 }),
                prompt: Text(isNothing ? loc("Nothing is shown") : loc("One per line")),
                axis: .vertical
            )
            .labelsHidden()
            .lineLimit(2 ... 4).textFieldStyle(.roundedBorder).frame(width: 260)
        }
    }
}

private extension DeveloperSettingsContent {
    struct Source {
        var id: String
        var name: String
    }

    /// What was collected, the chosen ones first in their order where the order matters.
    private func sources(_ key: String) -> [Source] {
        let rows = catalog(key)
        let order = DeveloperOptions.decode(values[key])
        guard ["shownRepositories", "favouriteDevices"].contains(key), !order.isEmpty else { return rows }
        return order.compactMap { id in rows.first { $0.id == id } } + rows.filter { !order.contains($0.id) }
    }

    private func catalog(_ key: String) -> [Source] {
        let data = snapshot?.instanceData
        let containers = data?.containers ?? snapshot?.docker?.containers ?? []
        let servers = data?.servers ?? snapshot?.devServers?.servers ?? []
        switch key {
        case "shownRepositories":
            return (data?.repositories ?? snapshot?.git?.repositories ?? []).map { Source(id: $0.path, name: $0.name) }
        case "containerIDs": return containers.map { Source(id: $0.id, name: $0.name) }
        case "containerProjects": return named(containers.compactMap(\.project))
        case "serverProjects": return named(servers.map(\.project))
        case "allowedPorts": return servers.map { Source(id: String($0.port), name: String($0.port)) }
        case "githubRepositories":
            let github = data?.github ?? snapshot?.github
            var names = (github?.mine ?? []).map(\.repository) + (github?.requested ?? []).map(\.repository)
            names += (data?.reviews ?? snapshot?.reviews ?? []).map(\.repository)
            names += (data?.runs ?? snapshot?.runs ?? []).compactMap(\.repository)
            return named(names)
        case "favouriteDevices":
            return (data?.simulators ?? []).map { Source(id: $0.id, name: $0.name + " · " + $0.runtime) }
        case "simulatorRuntimes": return named((data?.simulators ?? []).map(\.runtime))
        default: return []
        }
    }

    private func named(_ names: [String]) -> [Source] {
        Set(names).sorted().map { Source(id: $0, name: $0) }
    }
}
