import AppKit
import GlassWorkCore
import SwiftUI

/// The default length, the quick lengths and the schedule of the Keep Awake page.
struct KeepAwakeLengthSettings: View {
    @Binding var options: [String: String]
    @State private var custom = ""

    private var rule: KeepAwakeRule { KeepAwakeRule(options: options) }

    var body: some View {
        SettingsRow(loc("Quick lengths"), caption: loc("Offered here and on the Dock card")) {
            Menu {
                ForEach(Set(KeepAwakeRule.presetChoices + rule.presets).sorted(), id: \.self) { minutes in
                    Toggle(KeepAwakeText.length(minutes), isOn: Binding(
                        get: { rule.presets.contains(minutes) },
                        set: { set(preset: minutes, isOn: $0) }
                    ))
                }
            } label: {
                Text(rule.presets.map { KeepAwakeText.length($0) }.joined(separator: ", "))
            }
            .fixedSize()
        }
        SettingsDivider()
        SettingsRow(loc("Own length"), caption: loc("In minutes, up to a day")) {
            TextField(loc("Own length"), text: $custom, prompt: Text(verbatim: "90"))
                .textFieldStyle(.roundedBorder).labelsHidden().frame(width: 60)
                .onSubmit(useCustom)
            Button(loc("Use as default"), action: useCustom).disabled(entered == nil)
        }
    }

    private var entered: Int? {
        Int(custom).flatMap { (1 ... KeepAwakeRule.longestMinutes).contains($0) ? $0 : nil }
    }

    private func useCustom() {
        guard let entered else { return }
        options.setOption(ItemOption.keepAwakeMinutes, to: String(entered), default: "0")
        custom = ""
    }

    private func set(preset: Int, isOn: Bool) {
        var presets = Set(rule.presets)
        if isOn {
            guard presets.count < KeepAwakeRule.presetLimit else { return }
            presets.insert(preset)
        } else {
            presets.remove(preset)
        }
        let stored = presets.sorted().map(String.init).joined(separator: ",")
        let fallback = KeepAwakeRule.defaultPresets.map(String.init).joined(separator: ",")
        options.setOption("presets", to: stored, default: fallback)
    }
}

/// The hours and weekdays of the schedule condition.
struct KeepAwakeScheduleSettings: View {
    @Binding var options: [String: String]
    @Environment(\.locale) private var locale

    private var schedule: KeepAwakeSchedule { KeepAwakeSchedule(options: options) }

    var body: some View {
        SettingsGroup(loc("Schedule")) {
            SettingsRow(loc("From")) { hours("scheduleFrom", value: schedule.startHour, fallback: "9") }
            SettingsDivider()
            SettingsRow(loc("To")) { hours("scheduleTo", value: schedule.endHour, fallback: "18") }
            SettingsDivider()
            SettingsRow(loc("Days")) {
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                    Toggle(symbol(day), isOn: Binding(
                        get: { schedule.days.contains(day) },
                        set: { set(day: day, isOn: $0) }
                    ))
                    .toggleStyle(.button)
                }
            }
        }
    }

    private func symbol(_ day: Int) -> String {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar.shortStandaloneWeekdaySymbols[day - 1]
    }

    private func set(day: Int, isOn: Bool) {
        var result = schedule
        if isOn { result.days.insert(day) } else { result.days.remove(day) }
        options.setOption("scheduleDays", to: result.storedDays, default: KeepAwakeSchedule().storedDays)
    }

    private func hours(_ key: String, value: Int, fallback: String) -> some View {
        SettingsPopUp(
            (0 ..< 24).map { ($0, String(format: "%02d:00", $0)) },
            selection: Binding(get: { value }, set: { options.setOption(key, to: String($0), default: fallback) })
        )
    }
}

/// Which tools, builds and folders count, and which condition wins.
struct KeepAwakeAdvancedSettings: View {
    @Binding var options: [String: String]
    @Binding var isExpanded: Bool
    var chooseFolder: () -> Void = {}

    private var triggers: KeepAwakeTriggers { KeepAwakeTriggers(options: options) }

    var body: some View {
        SettingsGroup(loc("Advanced")) {
            DisclosureGroup(loc("Advanced"), isExpanded: $isExpanded) {
                content.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(loc("AI tools that count")).font(.subheadline.weight(.semibold)).padding(.top, 8)
            ForEach(AIAgentProcesses.names, id: \.self) { name in
                SettingsToggleRow(name, isOn: counts(name, key: "ignoredAgents"))
            }
            Text(loc("Build tools that count")).font(.subheadline.weight(.semibold)).padding(.top, 8)
            ForEach(BuildToolGroup.allCases, id: \.self) { group in
                SettingsToggleRow(Self.title(group), isOn: counts(group.rawValue, key: "ignoredBuildTools"))
            }
            Text(loc("Download folders")).font(.subheadline.weight(.semibold)).padding(.top, 8)
            if triggers.downloadFolders.isEmpty {
                SettingsRow(loc("The Downloads folder"))
            }
            ForEach(triggers.downloadFolders, id: \.self) { folder in
                SettingsRow((folder as NSString).abbreviatingWithTildeInPath) {
                    SettingsButton(loc("Remove")) {
                        let rest = triggers.downloadFolders.filter { $0 != folder }
                        options.setOption("downloadFolders", to: rest.joined(separator: "\n"), default: "")
                    }
                }
            }
            Button(loc("Choose a Folder…"), action: chooseFolder).padding(.vertical, 6)
            Text(loc("""
            A low battery turns it off first. Then your own switch wins. Among the conditions: apps, building, \
            AI tools, downloads, schedule, power.
            """))
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            Button(loc("Restore Keep Awake defaults")) { options = KeepAwakeRule.resetting(options) }
                .padding(.bottom, 8)
        }
    }

    static func title(_ group: BuildToolGroup) -> String {
        switch group {
        case .apple: loc("Xcode, Swift and C")
        case .rust: loc("Rust")
        case .javascript: loc("JavaScript")
        case .other: loc("Make, CMake, Go, Docker and others")
        }
    }

    private func counts(_ name: String, key: String) -> Binding<Bool> {
        Binding(
            get: { !KeepAwakeTriggers.apps(from: options[key]).contains(name) },
            set: { isOn in
                var ignored = KeepAwakeTriggers.apps(from: options[key]).filter { $0 != name }
                if !isOn { ignored.append(name) }
                options[key] = KeepAwakeTriggers.stored(ignored)
            }
        )
    }
}
