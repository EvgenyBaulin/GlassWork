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
        self.snapshot = snapshot ?? SnapshotStore().read(WidgetSnapshot.self, for: WidgetSnapshot.key)
    }

    public var body: some View {
        DeveloperSettingsContent(module: module, values: Binding(
            get: { store.settings.module(module)?.options ?? [:] },
            set: { values in store.update { $0.update(module) { $0.options = values } } }
        ), snapshot: snapshot, store: store)
    }
}

struct DeveloperSettingsContent: View {
    let module: ModuleID
    @Binding var values: [String: String]
    @State var showsAdvanced = false
    var snapshot: WidgetSnapshot?
    var store: SettingsStore?

    private func sources(_ key: String) -> [(String, String)] {
        let rows = catalog(key)
        let order = DeveloperOptions.decode(values[key])
        guard ["shownRepositories", "favouriteDevices"].contains(key), !order.isEmpty else { return rows }
        return order.compactMap { id in rows.first { $0.0 == id } } + rows.filter { !order.contains($0.0) }
    }

    private func catalog(_ key: String) -> [(String, String)] {
        switch key {
        case "shownRepositories":
            (snapshot?.instanceData?.repositories ?? snapshot?.git?.repositories ?? []).map { ($0.path, $0.name) }
        case "containerIDs": (snapshot?.instanceData?.containers ?? snapshot?.docker?.containers ?? []).map { (
                $0.id,
                $0.name
            ) }
        case "containerProjects": Array(Set(
                (snapshot?.instanceData?.containers ?? snapshot?.docker?.containers ?? [])
                    .compactMap(\.project)
            )).sorted()
                .map { (
                    $0,
                    $0
                ) }
        case "serverProjects": Array(Set(
                (snapshot?.instanceData?.servers ?? snapshot?.devServers?.servers ?? [])
                    .map(\.project)
            )).sorted()
                .map { ($0, $0) }
        case "allowedPorts": (snapshot?.instanceData?.servers ?? snapshot?.devServers?.servers ?? []).map { (
                String($0.port),
                String($0.port)
            ) }
        case "githubRepositories":
            Array(Set(
                (snapshot?.instanceData?.github?.mine ?? snapshot?.github?.mine ?? [])
                    .map(\.repository) +
                    (snapshot?.instanceData?.github?.requested ?? snapshot?.github?.requested ?? [])
                    .map(\.repository)
                    + (snapshot?.instanceData?.reviews ?? snapshot?.reviews ?? [])
                    .map(\.repository) + (snapshot?.instanceData?.runs ?? snapshot?.runs ?? [])
                    .compactMap(\.repository)
            ))
            .sorted().map { (
                $0,
                $0
            ) }
        case "favouriteDevices": (snapshot?.instanceData?.simulators ?? [])
            .map { ($0.id, $0.name + " · " + $0.runtime) }
        case "simulatorRuntimes": Array(Set((snapshot?.instanceData?.simulators ?? []).map(\.runtime))).sorted().map { (
                $0,
                $0
            ) }
        default: []
        }
    }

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
                } else {
                    SettingsRow(loc("Empty selections show all collected sources"))
                }
            }
            SettingsGroup(loc("Data")) {
                switch module {
                case .git: field("Repository paths in display order", key: "shownRepositories")
                case .docker:
                    field("Container IDs", key: "containerIDs")
                    field("Compose projects", key: "containerProjects")
                case .devServers:
                    field("Server projects", key: "serverProjects")
                    field("Allowed ports", key: "allowedPorts")
                case .github: field("GitHub repositories (owner/name)", key: "githubRepositories")
                case .simulators:
                    field("Favourite device IDs in display order", key: "favouriteDevices")
                    field("Simulator runtimes", key: "simulatorRuntimes")
                default: EmptyView()
                }
            }
            SettingsGroup(loc("Appearance")) {
                SettingsRow(loc("Shared settings apply to panels, Dock and widgets"))
            }
            SettingsGroup(loc("Advanced")) {
                DisclosureGroup(loc("Advanced"), isExpanded: $showsAdvanced) {
                    Text(loc("Enter one exact source per line. Missing sources stay hidden until they return."))
                        .font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
                    ForEach(keys, id: \.self) { key in manualField(key) }
                    if let store {
                        ForEach(ModuleOptionSpec.rows(for: module)) { OptionRow(spec: $0, store: store) }
                        DeveloperOptionsSection(module: module, store: store)
                    }
                    Button(loc("Restore display defaults")) { values = DeveloperDisplayOptions.resetting(values) }
                        .padding(.bottom, 8)
                }.padding(.vertical, 8)
            }
        }
    }

    private func binding(_ key: String, _ fallback: String = "") -> Binding<String> {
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

    private func field(_ title: String, key: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingsRow(loc(title)) {
                Button(loc("All")) { values[key] = "" }
            }
            let rows = sources(key)
            if rows.isEmpty { SettingsRow(loc("No collected sources yet")) }
            ForEach(rows, id: \.0) { id, name in
                HStack {
                    SettingsToggleRow(name, isOn: Binding(get: {
                        let selected = DeveloperOptions.decode(values[key])
                        return selected.isEmpty || selected.contains(id)
                    }, set: { enabled in
                        var selected = DeveloperOptions.decode(values[key])
                        if selected.isEmpty { selected = rows.map(\.0) }
                        selected.removeAll { $0 == id || $0 == "__none__" }
                        if enabled { selected.append(id) }
                        values[key] = selected.isEmpty ? "__none__" : selected.joined(separator: "\n")
                    }))
                    if ["shownRepositories", "favouriteDevices"].contains(key) {
                        Button { move(id, key: key, rows: rows) } label: { Image(systemName: "arrow.up") }
                            .help(loc("Move up")).disabled(rows.first?.0 == id)
                    }
                }
            }
            let missing = DeveloperOptions.decode(values[key]).filter { id in
                id != "__none__" && !rows.contains { $0.0 == id }
            }
            if !missing.isEmpty {
                SettingsRow(loc("Source is no longer available"), caption: missing.joined(separator: ", "))
            }
        }
    }

    private func move(_ id: String, key: String, rows: [(String, String)]) {
        var order = rows.map(\.0)
        guard let index = order.firstIndex(of: id), index > 0 else { return }
        order.swapAt(index, index - 1)
        values[key] = order.joined(separator: "\n")
    }

    private func title(for key: String) -> String {
        switch key {
        case "shownRepositories": "Repository paths in display order"
        case "containerIDs": "Container IDs"
        case "containerProjects": "Compose projects"
        case "serverProjects": "Server projects"
        case "allowedPorts": "Allowed ports"
        case "githubRepositories": "GitHub repositories (owner/name)"
        case "favouriteDevices": "Favourite device IDs in display order"
        case "simulatorRuntimes": "Simulator runtimes"
        default: "Source identifiers"
        }
    }

    private func manualField(_ key: String) -> some View {
        SettingsRow(loc(title(for: key))) {
            TextField(loc("Source identifiers"), text: binding(key), axis: .vertical)
                .lineLimit(2 ... 4).textFieldStyle(.roundedBorder).frame(width: 260)
        }
    }
}
