import GlassWorkCore
import SwiftUI

public struct AIUsageSettingsSection: View {
    let store: SettingsStore
    let reading: AIUsageReading?
    public init(store: SettingsStore, reading: AIUsageReading? = nil) {
        self.store = store
        self.reading = reading
    }

    public var body: some View {
        AIUsageSettingsContent(values: Binding(
            get: { store.settings.module(.aiUsage)?.options ?? [:] },
            set: { values in store.update { $0.update(.aiUsage) { $0.options = values } } }
        ), store: store, reading: reading)
    }
}

struct AIUsageSettingsContent: View {
    @Binding var values: [String: String]
    var store: SettingsStore?
    var reading: AIUsageReading?
    @State private var showsAdvanced = false

    private var order: [AITool] {
        let saved = AIUsagePresentation(options: values).order
        return saved + AITool.allCases.filter { !saved.contains($0) }
    }

    var body: some View {
        SettingsStack {
            SettingsGroup(loc("What to show")) {
                SettingsRow(loc("Widget window")) {
                    SettingsPopUp(
                        [
                            ("all", loc("All")),
                            ("fiveHour", loc("5 hours")),
                            ("week", loc("This week")),
                            ("month", loc("This month")),
                        ],
                        selection: binding("widgetWindow", "all")
                    )
                }
                ForEach(order) { tool in
                    SettingsDivider()
                    SettingsRow(tool.title) {
                        Button { move(tool, by: -1) } label: { Image(systemName: "arrow.up") }
                            .disabled(order.first == tool).help(loc("Move up"))
                        Button { move(tool, by: 1) } label: { Image(systemName: "arrow.down") }
                            .disabled(order.last == tool).help(loc("Move down"))
                        SetupSwitch(isOn: flag(AIUsageOption.enabledKey(tool)))
                    }
                }
            }
            SettingsGroup(loc("Updates")) {
                SettingsRow(loc("Refresh every")) {
                    SettingsPopUp(
                        [1, 5, 15, 30, 60].map { (String($0), loc("\($0) min")) },
                        selection: binding("refreshMinutes", "5")
                    )
                }
            }
            if let store { AISourceFolderSection(store: store) }
            AIToolStatusSection(reading: reading)
            SettingsGroup(loc("Appearance")) {
                SettingsRow(loc("Widget tool")) {
                    SettingsPopUp(
                        [("first", loc("First found"))] + order.map { ($0.rawValue, $0.title) },
                        selection: binding(AIUsageOption.widgetTool, "first")
                    )
                }
                SettingsDivider()
                SettingsRow(loc("Menu bar tool")) {
                    SettingsPopUp(
                        [("highest", loc("Highest"))] + order.map { ($0.rawValue, $0.title) },
                        selection: binding(AIUsageOption.menuBarTool, "highest")
                    )
                }
                SettingsDivider()
                SettingsRow(loc("Limit in the menu bar")) {
                    SettingsPopUp(
                        [
                            ("both", loc("Both")),
                            ("highest", loc("Highest")),
                            ("fiveHour", loc("5 hours")),
                            ("week", loc("This week")),
                        ],
                        selection: binding(AIUsageOption.window, "both")
                    )
                }
            }
            AdvancedSettings(isExpanded: $showsAdvanced) {
                SettingsRow(loc("Warn at (share)")) {
                    SettingsPopUp(
                        stride(from: 50, through: 100, by: 5).map { (String($0), "\($0)%") },
                        selection: binding(AIUsageOption.warnPercent, String(AIUsageOption.defaultWarnPercent))
                    )
                }
                SettingsDivider()
                SettingsToggleRow(loc("Notify at warning"), isOn: flag(AIUsageOption.notifyAtWarning))
                SettingsDivider()
                SettingsButtonRow {
                    SettingsButton(loc("Restore display defaults")) {
                        values = AIUsagePresentation.resetting(values)
                    }
                }
            }
        }
    }

    /// Switches that are on unless stored as off.
    private func flag(_ key: String) -> Binding<Bool> {
        Binding(get: { values.flag(key, default: true) }, set: { values[key] = String($0) })
    }

    private func binding(_ key: String, _ fallback: String) -> Binding<String> {
        Binding(get: { values[key] ?? fallback }, set: { values[key] = $0 })
    }

    private func move(_ tool: AITool, by step: Int) {
        var tools = order
        guard let index = tools.firstIndex(of: tool), tools.indices.contains(index + step) else { return }
        tools.swapAt(index, index + step)
        values["toolOrder"] = tools.map(\.rawValue).joined(separator: "\n")
    }
}
