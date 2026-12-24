import GlassWorkCore
import SwiftUI

struct IslandBehaviourSettings: View {
    @Binding var settings: IslandSettings

    var body: some View {
        SettingsGroup(loc("Behaviour")) {
            SettingsRow(loc("Open the island"), systemImage: "cursorarrow.rays") {
                Picker(loc("Open the island"), selection: $settings.openMode) {
                    Text(loc("On hover")).tag(IslandOpenMode.hover)
                    Text(loc("On click")).tag(IslandOpenMode.click)
                    Text(loc("On hover or click")).tag(IslandOpenMode.hoverOrClick)
                }
                .labelsHidden()
                .fixedSize()
            }
            if settings.openMode.allowsHover {
                SettingsDivider()
                SettingsRow(loc("Hover delay")) {
                    HStack {
                        Slider(value: $settings.hoverDelay, in: 0 ... 1.5, step: 0.05)
                            .frame(width: 150)
                            .accessibilityLabel(loc("Hover delay"))
                        Text(settings.hoverDelay, format: .number.precision(.fractionLength(2)))
                            .monospacedDigit().frame(width: 38)
                        Text(loc("seconds"))
                    }
                }
            }
            SettingsDivider()
            SettingsRow(
                loc("Collapse"),
                caption: settings.openMode.allowsHover
                    ? loc("When the pointer leaves for one second, or on an outside click or Esc")
                    : loc("On an outside click or Esc")
            )
            SettingsDivider()
            SettingsToggleRow(
                loc("Expand automatically for events"),
                caption: loc("New events, track changes and timers finishing can open the card"),
                isOn: $settings.automaticallyExpands
            )
            SettingsDivider()
            SettingsRow(loc("Keep expanded for")) {
                HStack {
                    Slider(value: $settings.expandedDuration, in: 1 ... 30, step: 1)
                        .frame(width: 150)
                        .accessibilityLabel(loc("Keep expanded for"))
                    Text(loc("\(Int(settings.expandedDuration)) seconds"))
                        .monospacedDigit().frame(width: 70, alignment: .trailing)
                }
            }
            .disabled(!settings.automaticallyExpands)
            SettingsDivider()
            SettingsRow(loc("Warn before a meeting")) {
                Stepper(value: $settings.meetingLeadMinutes, in: 1 ... 60) {
                    Text(loc("\(settings.meetingLeadMinutes) min"))
                }
                .fixedSize()
                .accessibilityLabel(loc("Warn before a meeting"))
            }
            SettingsDivider()
            SettingsRow(
                loc("Time on screen"),
                caption: loc("How long brief events stay in the compact island")
            ) {
                SettingsSegmented([
                    (IslandEventDuration.short, loc("Short")),
                    (IslandEventDuration.normal, loc("Medium")),
                    (IslandEventDuration.long, loc("Long")),
                ], selection: $settings.eventDuration)
            }
        }
    }
}
