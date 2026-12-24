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
    @State private var previewSelection = WidgetInstanceSelection()
    @Environment(\.panelActions) private var actions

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
            WidgetPreview(
                kind: kind,
                size: size,
                snapshot: previewSelection.project(snapshot, at: now, kind: kind),
                now: now,
                style: .selected
            )
            sizePicker
            Text(kind.galleryDetail ?? kind.gallerySummary)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.primary.opacity(0xB8 / 255))
                .fixedSize(horizontal: false, vertical: true)
            if WidgetPreviewOptions.applies(to: kind) {
                WidgetPreviewOptions(kind: kind, snapshot: snapshot, selection: $previewSelection)
            }
            dataRows
            Text(refreshNote)
                .font(.system(size: 11))
                .foregroundStyle(SetupStyle.note)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: kind) { previewSelection = WidgetInstanceSelection() }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .setupCard()
    }

    private var sizePicker: some View {
        Picker(loc("Size"), selection: Binding(get: { size }, set: chooseSize)) {
            ForEach(WidgetSize.allCases, id: \.self) { option in
                Text(option.label).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    @ViewBuilder
    private var dataRows: some View {
        if kind.hasWidgetOptions {
            optionsRow(openOptions)
            if [.todo, .weather, .clock, .numeralsClock, .minimalClock, .flipClock, .digitalClock, .modularClock]
                .contains(kind)
            {
                Text(loc("Shared settings apply here. To override one desktop widget, use Edit Widget on the desktop."))
                    .font(.system(size: 11)).foregroundStyle(SetupStyle.note).fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }
        } else if let module = kind.featurePageModule {
            optionsRow { actions.openSettings(module) }
        }
    }

    @ViewBuilder
    private func optionsRow(_ open: @escaping () -> Void) -> some View {
        Text(loc("Data")).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(SetupStyle.dataTitle)
        row(loc("Options")) {
            Button(loc("Open…"), action: open).buttonStyle(.bordered).controlSize(.small)
        }
    }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 0) {
            Text(title).font(.system(size: 12))
            Spacer(minLength: 0)
            control()
        }.frame(height: 26)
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
