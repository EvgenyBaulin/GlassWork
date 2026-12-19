import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// The language macOS started the app with, read before the override is written. What macOS draws for the app
/// stays in it until the next launch.
enum LaunchLanguage {
    static let value = LanguageOverride.stored()
}

extension AppModel {
    /// Hands the language, clock and week choices to the formatters and the app's text, and the language to macOS
    /// for what it draws itself. SwiftUI views follow on their own; the AppKit parts are rebuilt here.
    func applyRegional() {
        _ = LaunchLanguage.value
        let shown = AppLocalization.localization
        RegionalFormat.apply(store.settings.regional, systemLanguages: LanguageOverride.systemLanguages())
        LanguageOverride.apply(store.settings.regional.language)
        if AppLocalization.localization != shown {
            statusBar.relocalize()
            panels.relocalize()
            mainWindow.relocalize()
            // The widgets read the language from the snapshot.
            Task { await publishSystemWidgets() }
        }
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

struct GeneralSessionSection: View {
    let store: SettingsStore

    var body: some View {
        SessionRestoreSection(behavior: Binding(
            get: { store.settings.sessionRestore },
            set: { value in store.update { $0.sessionRestore = value } }
        ))
    }
}
