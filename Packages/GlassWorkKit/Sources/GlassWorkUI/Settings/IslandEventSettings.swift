import GlassWorkCore
import SwiftUI

struct IslandEventSettings: View {
    @Binding var settings: IslandSettings
    @State private var selectedKind = IslandEventKind.meeting

    var body: some View {
        SettingsRow(loc("Event")) {
            Picker(loc("Event"), selection: $selectedKind) {
                ForEach(IslandSettingsContent.eventKinds, id: \.self) { kind in
                    Text(kind.settingsTitle).tag(kind)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
        SettingsDivider()
        SettingsToggleRow(loc("Show in the compact island"), isOn: Binding(
            get: { settings.compactMutedEvents.allows(selectedKind) },
            set: { settings.compactMutedEvents.set(selectedKind, allowed: $0) }
        ))
        .disabled(!settings.mutedEvents.allows(selectedKind))
        SettingsDivider()
        SettingsRow(loc("Priority"), caption: loc("Lower numbers appear first")) {
            Stepper(value: priority, in: 0 ... 30) {
                Text(priority.wrappedValue, format: .number).monospacedDigit()
            }
            .fixedSize()
            .accessibilityLabel(loc("Priority"))
        }
        SettingsDivider()
        if hasBriefEvents {
            SettingsRow(loc("Event duration"), caption: loc("For brief events; ongoing warnings stay until resolved")) {
                Picker(loc("Event duration"), selection: duration) {
                    Text(loc("Use global setting")).tag(0.0)
                    ForEach(durationChoices, id: \.self) { seconds in
                        Text(loc("\(Int(seconds)) seconds")).tag(seconds)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
        } else {
            SettingsRow(
                loc("Event duration"),
                caption: loc("Ongoing events stay while active. Automatic expansion uses the time in Behaviour.")
            )
        }
        SettingsDivider()
        SettingsRow(loc("Reset event options")) {
            Button(loc("Use defaults")) {
                settings.eventPriorities[selectedKind.rawValue] = selectedKind.importance
                settings.eventDurations[selectedKind.rawValue] = 0
            }
            .buttonStyle(.bordered)
        }
    }

    private var priority: Binding<Int> {
        Binding(
            get: { settings.eventPriorities[selectedKind.rawValue] ?? selectedKind.importance },
            set: { settings.eventPriorities[selectedKind.rawValue] = $0 }
        )
    }

    private var duration: Binding<Double> {
        Binding(
            get: { settings.eventDurations[selectedKind.rawValue] ?? 0 },
            set: { settings.eventDurations[selectedKind.rawValue] = $0 }
        )
    }

    private var hasBriefEvents: Bool {
        ![IslandEventKind.meeting, .inProgress, .timers, .systemAlert, .keepAwake, .nowPlaying].contains(selectedKind)
    }

    private var durationChoices: [Double] {
        Array(Set([2.0, 4, 8, 15, 30] + (duration.wrappedValue > 0 ? [duration.wrappedValue] : []))).sorted()
    }
}
