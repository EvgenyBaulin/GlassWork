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
                UpdatesSettingsContent(settings: Binding(
                    get: { store.settings.updates },
                    set: { value in store.update { $0.updates = value } }
                ), updates: model.updates, known: model.store.knownUpdates)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
    }
}
