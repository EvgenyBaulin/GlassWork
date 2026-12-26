import GlassWorkCore
import SwiftUI

public struct UpdatesSettingsContent: View {
    @Binding private var settings: UpdatesSettings
    private let updates: [AvailableUpdate]
    private let known: [AvailableUpdate]
    @Environment(\.panelActions) private var actions
    @State private var excludedID = ""

    public init(settings: Binding<UpdatesSettings>, updates: [AvailableUpdate] = [], known: [AvailableUpdate] = []) {
        _settings = settings
        self.updates = updates
        self.known = known
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("What to show")) {
                SettingsRow(
                    loc("Excluded apps and packages"),
                    caption: loc(
                        """
                        Excluded items disappear from lists, counts and Update All. Checks still \
                        read the selected sources.
                        """
                    )
                )
                ForEach(settings.excludedIDs.sorted(), id: \.self) { id in
                    SettingsRow(id) {
                        SettingsButton(loc("Remove")) { settings.include(id) }
                    }
                }
                HStack {
                    TextField(loc("App, for example npm:typescript"), text: $excludedID)
                        .textFieldStyle(.roundedBorder)
                    Button(loc("Add")) {
                        settings.exclude(excludedID.trimmingCharacters(in: .whitespacesAndNewlines), known: known)
                        excludedID = ""
                    }.disabled(excludedID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(.vertical, 8)
                if !updates.isEmpty {
                    Menu(loc("Exclude an available update")) {
                        ForEach(updates) { update in
                            Button(update.name) { settings.exclude(update.id, known: known) }
                        }
                    }.padding(.bottom, 8)
                }
            }
            SettingsGroup(loc("Data")) {
                ForEach(UpdateSourceID.allCases, id: \.self) { source in
                    SettingsToggleRow(source.title, isOn: Binding(
                        get: { settings.enabledSources.contains(source) },
                        set: { enabled in
                            if enabled {
                                settings.enabledSources.insert(source)
                            } else {
                                settings.enabledSources.remove(source)
                            }
                        }
                    ))
                }
            }
            SettingsGroup(loc("Advanced")) {
                SettingsToggleRow(loc("Automatically check for updates"), isOn: $settings.autoCheck)
                SettingsRow(loc("Check interval")) {
                    Picker(loc("Check interval"), selection: $settings.intervalHours) {
                        ForEach(UpdatesSettings.intervalChoices, id: \.self) { hours in
                            Text(loc("\(hours) h")).tag(hours)
                        }
                    }.labelsHidden().fixedSize()
                }
                SettingsToggleRow(loc("Include greedy casks"), isOn: $settings.greedyCasks)
                SettingsRow(loc("Includes apps that update themselves and casks without a fixed version."))
                SettingsRow(
                    loc(
                        """
                        Checks never install updates. Manual checks remain available when automatic \
                        checks are off. Failed sources keep their last results and retry at the next \
                        check.
                        """
                    )
                )
            }
            SettingsGroup(loc("GlassWork updates")) {
                SettingsRow(loc("Configured in General settings.")) {
                    SettingsButton(loc("Open…")) { actions.openMainSection(.settings) }
                }
            }
            Button(loc("Reset update settings")) { settings = UpdatesSettings() }
        }
    }
}
