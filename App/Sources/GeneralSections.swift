import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// The language macOS started the app with, read before the override is written.
enum LaunchLanguage {
    static let value = LanguageOverride.stored()
}

extension AppModel {
    /// Hands the language, clock and week choices to the formatters, and the language to macOS.
    func applyRegional() {
        _ = LaunchLanguage.value
        RegionalFormat.apply(store.settings.regional)
        LanguageOverride.apply(store.settings.regional.language)
    }
}

/// The General page's language and time choices.
struct GeneralRegionalSection: View {
    let store: SettingsStore
    var body: some View {
        RegionalSection(
            settings: Binding(
                get: { store.settings.regional },
                set: { value in store.update { $0.regional = value } }
            ),
            temperature: Binding(
                get: {
                    let options = store.settings.module(.sensors)?.options
                    return options?.choice(ItemOption.temperatureUnit, default: .system) ?? .system
                },
                set: { value in
                    store.update { $0.update(.sensors) { $0.options[ItemOption.temperatureUnit] = value.rawValue } }
                }
            ),
            runningLanguage: LaunchLanguage.value
        )
    }
}

/// The General page's view of the background rebuild.
struct GeneralUpdatesSection: View {
    let updates: UpdateController

    var body: some View {
        let local = updates.localBuild
        AutoUpdateSection(
            status: local.status,
            hasLog: local.hasLog,
            usesLocalBuild: updates.usesLocalBuild,
            checkoutPath: local.checkout?.path(percentEncoded: false),
            control: local.control,
            setEnabled: { enabled in
                Task { await local.perform(enabled ? .enable : .disable) }
            },
            rebuild: { Task { await local.perform(.rebuild) } },
            viewLog: {
                NSWorkspace.shared.open(AutoUpdate.logURL())
            }
        ) {
            SoftwareUpdatesSection(updates: updates)
        }
        .onAppear { local.refresh() }
    }
}
