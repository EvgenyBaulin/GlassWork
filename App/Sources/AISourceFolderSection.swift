import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// A folder to look in when the tools' files are not in the home folder. Only the app reads it: the widget
/// extension has no access to files and gets the numbers in its snapshot.
struct AISourceFolderSection: View {
    let store: SettingsStore

    private var folder: String? {
        AIUsageOption.chosenSourceFolder(store.settings.module(.aiUsage)?.options ?? [:])
    }

    var body: some View {
        Section(loc("Source folder")) {
            LabeledContent {
                HStack {
                    Button(folder == nil ? loc("Choose Folder…") : loc("Change Folder…"), action: choose)
                    if folder != nil {
                        Button(loc("Reset")) { set(nil) }
                    }
                }
            } label: {
                Text(loc("Look in"))
                Text(folder ?? loc("The home folder only"))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Text(loc("Used for tools that are not found in the home folder. Pick a folder that holds their files."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func set(_ path: String?) {
        store.update { $0.update(.aiUsage) { $0.options[AIUsageOption.sourceFolder] = path } }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = loc("Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        set(url.standardizedFileURL.path)
    }
}
