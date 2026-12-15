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
            preview
            heading(loc("Style"))
            styles
            if !shows.isEmpty {
                heading(loc("Shows"))
                ForEach(shows) { spec in
                    showRow(spec)
                }
            }
            if let updates, case let .choice(choices) = updates.kind {
                heading(loc("Updates"))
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
        .menuBarCard()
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
            VStack(alignment: .leading, spacing: 1) {
                Text(module.title).font(.system(size: 14, weight: .semibold))
                Text(loc("GlassWork module"))
                    .font(.system(size: 11))
                    .foregroundStyle(MenuBarSetupStyle.note)
            }
            Spacer(minLength: 0)
            MenuBarChip(title: Self.title(of: setting.mode)) {
                ForEach([ModuleMode.menuBar, .hubOnly, .off], id: \.self) { mode in
                    Button(Self.title(of: mode)) {
                        store.update { $0.move([module], to: mode) }
                        didMove(Self.movedMessage(module.title, to: mode))
                    }
                }
            }
        }
    }

    private var preview: some View {
        ZStack {
            MenuBarWallpaper(angle: 167.1095196796931)
            item(setting.style).scaleEffect(1.25)
        }
        .frame(height: 46)
        .clipShape(.rect(cornerRadius: 8))
    }

    private func item(_ style: DisplayStyle) -> some View {
        MenuBarItemView(
            module: module,
            style: style,
            numbers: store.settings.numberStyle,
            options: setting.options,
            monitor: monitor
        )
    }

    private var styles: some View {
        let all = DisplayStyle.allCases
        return VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 6) {
                ForEach(all.prefix(3), id: \.self) { styleCell($0) }
            }
            HStack(alignment: .top, spacing: 6) {
                ForEach(all.dropFirst(3), id: \.self) { styleCell($0) }
            }
        }
    }

    private func styleCell(_ style: DisplayStyle) -> some View {
        let isSelected = style == setting.style
        return Button {
            store.update { $0.update(module) { $0.style = style } }
        } label: {
            VStack(spacing: 4) {
                item(style)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(MenuBarSetupStyle.field, in: .rect(cornerRadius: 7))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.blue, lineWidth: 2)
                        }
                    }
                Text(style.title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.7))
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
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
            MenuBarChip(title: title) {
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
            HStack(spacing: 2) {
                ForEach(choices, id: \.value) { choice in
                    let isSelected = choice.value == value
                    Button {
                        store.update { spec.write(&$0, choice.value) }
                    } label: {
                        Text(loc(String.LocalizationValue(choice.title)))
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                            .background(
                                isSelected ? MenuBarSetupStyle.selectedSegment : .clear,
                                in: .rect(cornerRadius: 6)
                            )
                            .contentShape(.rect(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .frame(height: 26)
            .background(MenuBarSetupStyle.field, in: .rect(cornerRadius: 8))
            if let seconds = Int(value) {
                Text(loc("Every \(seconds) seconds. Slower uses less energy."))
                    .font(.system(size: 11))
                    .foregroundStyle(MenuBarSetupStyle.note)
            }
        }
    }

    // MARK: Text

    static func title(of mode: ModuleMode) -> String {
        switch mode {
        case .menuBar: loc("In bar")
        case .hubOnly: loc("In list")
        case .off: loc("Off")
        }
    }

    static func movedMessage(_ module: String, to mode: ModuleMode) -> String {
        loc("Moved \(module) to \(title(of: mode))")
    }
}
