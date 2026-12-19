import GlassWorkCore
import SwiftUI

public struct UpdatesPage: View {
    private let model: UpdatesModel
    private let store: SettingsStore

    public init(model: UpdatesModel, store: SettingsStore) {
        self.model = model
        self.store = store
    }

    public var body: some View {
        MainSectionPage(heading: loc("Updates"), message: loc("\(model.count) updates")) {
            VStack(alignment: .leading, spacing: 12) {
                UpdatesContent(model: model)
                Divider()
                Text(loc("Settings")).font(.headline)
                Toggle(loc("Automatically check every 6 hours"), isOn: setting(\.autoCheck))
                Toggle(loc("Include greedy casks"), isOn: setting(\.greedyCasks))
                Text(loc("Includes apps that update themselves and casks without a fixed version."))
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                Text(loc("Sources")).font(.headline)
                ForEach(UpdateSourceID.allCases, id: \.self) { source in
                    Toggle(source.title, isOn: Binding(
                        get: { store.settings.updates.enabledSources.contains(source) },
                        set: { enabled in
                            store.update {
                                if enabled {
                                    $0.updates.enabledSources.insert(source)
                                } else {
                                    $0.updates.enabledSources.remove(source)
                                }
                            }
                        }
                    ))
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
    }

    private func setting(_ key: WritableKeyPath<UpdatesSettings, Bool>) -> Binding<Bool> {
        Binding(get: { store.settings.updates[keyPath: key] }, set: { value in
            store.update { $0.updates[keyPath: key] = value }
        })
    }
}
