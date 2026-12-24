import GlassWorkCore
import SwiftUI

public struct AIUsageSettingsSection: View {
    let store: SettingsStore
    let reading: AIUsageReading?
    public init(store: SettingsStore, reading: AIUsageReading? = nil) {
        self.store = store
        self.reading = reading ?? SnapshotStore().read(WidgetSnapshot.self, for: WidgetSnapshot.key)?.aiUsage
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
    @State var showsAdvanced = false
    var store: SettingsStore?
    var reading: AIUsageReading?

    private var order: [AITool] {
        let saved = AIUsagePresentation(options: values).order
        return saved + AITool.allCases.filter { !saved.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                    SettingsRow(tool.title) {
                        Toggle(tool.title, isOn: Binding(
                            get: { values.flag(AIUsageOption.enabledKey(tool), default: true) },
                            set: { values[AIUsageOption.enabledKey(tool)] = String($0) }
                        )).labelsHidden()
                        Button { move(tool, by: -1) } label: { Image(systemName: "arrow.up") }
                            .disabled(order.first == tool).help(loc("Move up"))
                        Button { move(tool, by: 1) } label: { Image(systemName: "arrow.down") }
                            .disabled(order.last == tool).help(loc("Move down"))
                    }
                }
            }
            SettingsGroup(loc("Data")) {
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
                SettingsRow(loc("Menu bar tool")) {
                    SettingsPopUp(
                        [("highest", loc("Highest"))] + order.map { ($0.rawValue, $0.title) },
                        selection: binding(AIUsageOption.menuBarTool, "highest")
                    )
                }
                SettingsRow(loc("Window")) {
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
            SettingsGroup(loc("Advanced")) {
                DisclosureGroup(loc("Advanced"), isExpanded: $showsAdvanced) {
                    SettingsRow(loc("Warn at (share)")) {
                        Picker(loc("Warn at (share)"), selection: binding(AIUsageOption.warnPercent, "90")) {
                            ForEach(Array(stride(from: 50, through: 100, by: 5)), id: \.self) {
                                Text("\($0)%").tag(String($0))
                            }
                        }.labelsHidden().fixedSize()
                    }
                    Toggle(loc("Notify at warning"), isOn: Binding(
                        get: { values.flag(AIUsageOption.notifyAtWarning, default: true) },
                        set: { values[AIUsageOption.notifyAtWarning] = String($0) }
                    ))
                    Button(loc("Restore display defaults")) {
                        values = AIUsagePresentation.resetting(values)
                    }.padding(.vertical, 8)
                }.padding(.vertical, 8)
            }
        }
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
