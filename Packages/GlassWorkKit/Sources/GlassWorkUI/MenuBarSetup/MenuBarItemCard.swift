import GlassWorkCore
import SwiftUI

/// The card for the chosen module: where it lives, how it looks, what it shows and how often it updates.
/// Everything else is on the module's own page, behind "All options…".
struct MenuBarItemCard: View {
    let setting: ModuleSettings
    let store: SettingsStore
    let monitor: SystemMonitor
    let openOptions: () -> Void
    let didMove: (String) -> Void

    private var module: ModuleID {
        setting.id
    }

    /// Up to two pickers of what the item shows, such as how much history its graph draws.
    private var shows: [ModuleOptionSpec] {
        ModuleOptionSpec.rows(for: module)
            .filter { !$0.isAdvanced && $0.key != ItemOption.samplingSeconds }
            .filter { if case .choice = $0.kind { true } else { false } }
            .prefix(2)
            .map(\.self)
    }

    private var updates: ModuleOptionSpec? {
        ModuleOptionSpec.rows(for: module).first { $0.key == ItemOption.samplingSeconds }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            head
            Text(verbatim: module.about)
                .font(.system(size: 11))
                .foregroundStyle(SetupStyle.note)
                .fixedSize(horizontal: false, vertical: true)
            MenuBarItemStylePicker(
                module: module,
                content: ItemContent.content(
                    module, monitor: monitor, style: store.settings.numberStyle, options: setting.options
                ),
                numbers: store.settings.numberStyle,
                monitor: monitor,
                selection: Binding(
                    get: { setting.style },
                    set: { style in store.update { $0.update(module) { $0.style = style } } }
                )
            )
            if !shows.isEmpty {
                heading(loc("What to show"))
                ForEach(shows) { spec in
                    showRow(spec)
                }
            }
            if let updates, case let .choice(choices) = updates.kind {
                heading(loc("How often to refresh"))
                updatesChoice(updates, choices)
            }
            Button(action: openOptions) {
                Text(loc("All \(module.title) options…"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.blue)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .setupCard()
    }

    // MARK: Parts

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.primary.opacity(0.6))
    }

    private var head: some View {
        HStack(spacing: 9) {
            ModuleIcon(module, size: 28)
            Text(module.title).font(.system(size: 14, weight: .semibold))
            Spacer(minLength: 0)
            SetupChip(title: Self.title(of: setting.mode)) {
                ForEach([ModuleMode.menuBar, .hubOnly, .off], id: \.self) { mode in
                    Button(Self.title(of: mode)) {
                        store.update { $0.move([module], to: mode) }
                        didMove(Self.movedMessage(module.title, to: mode))
                    }
                }
            }
        }
    }

    private func showRow(_ spec: ModuleOptionSpec) -> some View {
        let value = spec.read(store.settings)
        let title: String = if case let .choice(choices) = spec.kind {
            choices.first { $0.value == value }.map { loc(String.LocalizationValue($0.title)) } ?? value
        } else {
            value
        }
        return HStack {
            Text(spec.localizedTitle).font(.system(size: 12))
            Spacer(minLength: 0)
            SetupChip(title: title) {
                if case let .choice(choices) = spec.kind {
                    ForEach(choices, id: \.value) { choice in
                        Button(loc(String.LocalizationValue(choice.title))) {
                            store.update { spec.write(&$0, choice.value) }
                        }
                    }
                }
            }
        }
        .frame(height: 26)
    }

    private func updatesChoice(_ spec: ModuleOptionSpec, _ choices: [OptionChoice]) -> some View {
        let value = spec.read(store.settings)
        return VStack(alignment: .leading, spacing: 10) {
            SetupSegments(
                options: choices.map(\.value),
                selection: Binding(get: { value }, set: { new in store.update { spec.write(&$0, new) } }),
                label: loc("How often to refresh"),
                title: { value in
                    choices.first { $0.value == value }.map { loc(String.LocalizationValue($0.title)) } ?? value
                }
            )
            if let seconds = Int(value) {
                Text(loc("Every \(seconds) seconds. Slower uses less energy."))
                    .font(.system(size: 11))
                    .foregroundStyle(SetupStyle.note)
            }
        }
    }

    // MARK: Text

    static func title(of mode: ModuleMode) -> String {
        switch mode {
        case .menuBar: loc("In menu bar")
        case .hubOnly: loc("In list")
        case .off: loc("Off")
        }
    }

    static func movedMessage(_ module: String, to mode: ModuleMode) -> String {
        loc("Moved \(module) to \(title(of: mode))")
    }
}
