import GlassWorkCore
import SwiftUI

public struct UpdatesSettingsContent: View {
    @Binding private var settings: UpdatesSettings
    private let updates: [AvailableUpdate]
    private let known: [AvailableUpdate]
    @Environment(\.panelActions) private var actions
    @State private var excludedID = ""
    @State private var showsDeveloper: Bool

    /// The sources everyone has; the rest are under the developer disclosure.
    private static let everydaySources: [UpdateSourceID] = [.macOS, .appStore, .sparkle]

    public init(settings: Binding<UpdatesSettings>, updates: [AvailableUpdate] = [], known: [AvailableUpdate] = []) {
        self.init(settings: settings, updates: updates, known: known, showsDeveloper: false)
    }

    /// `showsDeveloper` opens the disclosure from the start, so a snapshot can draw what is in it.
    init(
        settings: Binding<UpdatesSettings>,
        updates: [AvailableUpdate] = [],
        known: [AvailableUpdate] = [],
        showsDeveloper: Bool
    ) {
        _settings = settings
        self.updates = updates
        self.known = known
        _showsDeveloper = State(initialValue: showsDeveloper)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("Where to look for updates")) {
                sourceRows(Self.everydaySources)
            }
            SettingsGroup(loc("Automatic check")) {
                SettingsToggleRow(loc("Automatically check for updates"), isOn: $settings.autoCheck)
                SettingsRow(loc("Check interval")) {
                    Picker(loc("Check interval"), selection: $settings.intervalHours) {
                        ForEach(UpdatesSettings.intervalChoices, id: \.self) { hours in
                            Text(loc("\(hours) h")).tag(hours)
                        }
                    }.labelsHidden().fixedSize()
                }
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
            DisclosureGroup(loc("Advanced · for developers"), isExpanded: $showsDeveloper) {
                developer
            }
            Button(loc("Reset update settings")) { settings = UpdatesSettings() }
        }
    }

    private var developer: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                sourceRows(UpdateSourceID.allCases.filter { !Self.everydaySources.contains($0) })
                SettingsToggleRow(loc("Include greedy casks"), isOn: $settings.greedyCasks)
                SettingsRow(loc("Includes apps that update themselves and casks without a fixed version."))
            }
            exclusions
        }
    }

    private var exclusions: some View {
        SettingsGroup(loc("Don’t show updates for")) {
            SettingsRow(loc(
                """
                Excluded items disappear from lists, counts and Update All. Checks still \
                read the selected sources.
                """
            ))
            ForEach(settings.excludedIDs.sorted(), id: \.self) { id in
                SettingsRow(known.first { $0.id == id }?.name ?? id) {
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
    }

    private func sourceRows(_ sources: [UpdateSourceID]) -> some View {
        ForEach(sources, id: \.self) { source in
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
}
