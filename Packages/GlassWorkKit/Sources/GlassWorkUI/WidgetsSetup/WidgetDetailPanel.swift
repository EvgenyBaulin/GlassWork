import GlassWorkCore
import SwiftUI

/// The selected widget: a bigger preview, its size, what it shows and the choices it has.
struct WidgetDetailPanel: View {
    let store: SettingsStore
    let kind: WidgetKind
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    let now: Date
    let onDesktop: Int
    let chooseSize: (WidgetSize) -> Void
    let openOptions: () -> Void

    private var weather: WeatherSettings {
        store.settings.weather
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                ModuleIcon(kind.module, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.title).font(.system(size: 14, weight: .semibold))
                    Text(loc("On your desktop: \(onDesktop)"))
                        .font(.system(size: 11))
                        .foregroundStyle(SetupStyle.note)
                }
            }
            WidgetPreview(kind: kind, size: size, snapshot: snapshot, now: now, style: .selected)
            sizePicker
            Text(kind.galleryDetail ?? kind.gallerySummary)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.primary.opacity(0xB8 / 255))
                .fixedSize(horizontal: false, vertical: true)
            dataRows
            Text(refreshNote)
                .font(.system(size: 11))
                .foregroundStyle(SetupStyle.note)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .setupCard()
    }

    private var sizePicker: some View {
        HStack(spacing: 2) {
            ForEach(WidgetSize.allCases, id: \.self) { option in
                let isOn = option == size
                Button {
                    chooseSize(option)
                } label: {
                    Text(option.label)
                        .font(.system(size: 11.5, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? Color.primary : Color.primary.opacity(0xB3 / 255))
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background(isOn ? SetupStyle.selectedSegment : .clear, in: .rect(cornerRadius: 6))
                        .contentShape(.rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(height: 26)
        .background(SetupStyle.field, in: .rect(cornerRadius: 8))
    }

    @ViewBuilder
    private var dataRows: some View {
        if kind == .weather || kind.hasWidgetOptions {
            Text(loc("Data")).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(SetupStyle.dataTitle)
        }
        if kind == .weather {
            row(loc("Place")) { placeChip }
            row(loc("Units")) { unitChip }
        } else if kind.hasWidgetOptions {
            row(loc("Options")) {
                Button(action: openOptions) {
                    Text(loc("Open…"))
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(SetupStyle.control, in: .rect(cornerRadius: 6))
                        .contentShape(.rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 0) {
            Text(title).font(.system(size: 12))
            Spacer(minLength: 0)
            control()
        }
        .frame(height: 26)
    }

    private var placeChip: some View {
        let title = weather.useCurrentLocation ? loc("Current location") : weather.places.first?
            .name ?? loc("Not chosen")
        return SetupChip(title: title) {
            Button(loc("Current location")) {
                store.update { $0.weather.useCurrentLocation = true }
            }
            ForEach(weather.places) { place in
                Button(place.name) {
                    store.update { settings in
                        settings.weather.useCurrentLocation = false
                        guard let index = settings.weather.places.firstIndex(of: place) else { return }
                        settings.weather.places.insert(settings.weather.places.remove(at: index), at: 0)
                    }
                }
            }
        }
    }

    private var unit: TemperatureUnit {
        store.settings.module(.sensors)?.options.choice(ItemOption.temperatureUnit, default: .system) ?? .system
    }

    private var unitChip: some View {
        SetupChip(title: unit.title) {
            ForEach(TemperatureUnit.allCases, id: \.self) { choice in
                Button(choice.title) {
                    store.update { $0.update(.sensors) { $0.options[ItemOption.temperatureUnit] = choice.rawValue } }
                }
            }
        }
    }

    /// How often the widget reads new data. macOS decides the exact moment.
    private var refreshNote: String {
        let minutes = kind == .weather ? weather.refreshMinutes : max(1, store.settings.widgets.heartbeatSeconds / 60)
        switch minutes {
        case 1: return loc("Refreshes about every minute. macOS picks the exact moment.")
        case 60: return loc("Refreshes about every hour. macOS picks the exact moment.")
        default: return loc("Refreshes about every \(minutes) minutes. macOS picks the exact moment.")
        }
    }
}

private extension TemperatureUnit {
    var title: String {
        switch self {
        case .system: loc("System")
        case .celsius: "°C"
        case .fahrenheit: "°F"
        }
    }
}
