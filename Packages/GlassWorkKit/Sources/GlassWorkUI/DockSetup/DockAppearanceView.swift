import GlassWorkCore
import SwiftUI

/// Appearance: start from a preset, then size, magnification and position.
struct DockAppearanceView: View {
    let store: SettingsStore

    private var dock: DockSettings {
        store.settings.dock
    }

    private var presets: [DockPreset] {
        DockPresets.offered(in: dock)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DockHeading(loc("Start from a preset"))
            HStack(alignment: .top, spacing: 8) {
                KeyboardNavigationRows(presets, activate: use) { preset in
                    DockPresetTile(preset: preset, isActive: dock.activePreset == preset.id) { use(preset) }
                }
            }
            settings
        }
    }

    private func use(_ preset: DockPreset) {
        let current = presets.first { $0.id == dock.activePreset }
        store.update { DockPresets.apply(preset, current: current, to: &$0.dock) }
    }

    private var settings: some View {
        VStack(spacing: 0) {
            DockSettingRow(title: loc("Icon size")) {
                valueSlider(
                    value: Binding(
                        get: { dock.iconSize },
                        set: { value in store.update { $0.dock.iconSize = value } }
                    ),
                    range: 32 ... 96,
                    label: loc("Icon size")
                )
            }
            DockSettingRow(title: loc("Magnification"), note: loc("Icons grow under the pointer")) {
                SetupSwitch(isOn: Binding(
                    get: { dock.magnifies },
                    set: { value in store.update { $0.dock.magnifies = value } }
                ))
            }
            DockSettingRow(title: loc("Magnified size")) {
                valueSlider(
                    value: Binding(
                        get: { dock.magnifiedSize },
                        set: { value in store.update { $0.dock.magnifiedSize = value } }
                    ),
                    range: 48 ... 128,
                    label: loc("Magnified size")
                )
            }
            .disabled(!dock.magnifies)
            .opacity(dock.magnifies ? 1 : 0.5)
            DockSettingRow(title: loc("Position")) {
                SetupSegments(
                    options: DockPosition.allCases,
                    selection: Binding(
                        get: { dock.position },
                        set: { value in store.update { $0.dock.position = value } }
                    ),
                    title: \.shortTitle
                )
            }
        }
        .dockSettingsCard()
    }

    private func valueSlider(value: Binding<Double>, range: ClosedRange<Double>, label: String) -> some View {
        VStack(spacing: 0) {
            SetupSlider(value: value, range: range, label: label)
                .accessibilityValue(loc("\(Int(value.wrappedValue)) pt"))
            HStack {
                Text(loc("Small"))
                Spacer(minLength: 0)
                Text(loc("Large"))
            }
            .font(.system(size: 10))
            .foregroundStyle(Color.primary.opacity(0.55))
            .accessibilityHidden(true)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

extension DockPosition {
    /// The word on a segment of the position control.
    var shortTitle: String {
        switch self {
        case .bottom: loc("Bottom")
        case .left: loc("On the left")
        case .right: loc("On the right")
        }
    }
}

/// A preset as a small Dock over the wallpaper, with its name under it.
private struct DockPresetTile: View {
    let preset: DockPreset
    let isActive: Bool
    let action: () -> Void

    /// The colours of the app squares in the small Dock, by built-in preset.
    private var appColours: [Color] {
        let hex: [UInt32] = switch DockPresetID(rawValue: preset.id) {
        case .everyday: [0x3B82F6, 0x14B8A6, 0xF59E0B, 0xEC4899]
        case .developer: [0x14B8A6, 0x6B7280, 0xA855F7, 0x60A5FA]
        case .productivity: [0x3B82F6, 0xF59E0B, 0x22C55E]
        case .student: [0xEC4899, 0x3B82F6, 0xF59E0B]
        case .systemMonitor: [0x3B82F6, 0x6B7280]
        case nil: [0x3B82F6, 0x14B8A6, 0xF59E0B]
        }
        return hex.map { Color(
            red: Double($0 >> 16 & 255) / 255,
            green: Double($0 >> 8 & 255) / 255,
            blue: Double($0 & 255) / 255
        ) }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                SetupWallpaper(angle: 150.94539650500798)
                    .frame(height: 50)
                    .overlay { miniDock }
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay {
                        if isActive {
                            RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.blue, lineWidth: 2)
                        }
                    }
                Text(preset.title)
                    .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? Color.primary : Color.primary.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 3)
                if let summary = preset.summary {
                    Text(summary)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.primary.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 3)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var miniDock: some View {
        HStack(spacing: 2) {
            ForEach(Array(appColours.enumerated()), id: \.offset) { _, colour in
                RoundedRectangle(cornerRadius: 2.5).fill(colour).frame(width: 9, height: 9)
            }
            Rectangle().fill(.black.opacity(0.25)).frame(width: 1, height: 9)
            ForEach(0 ..< min(preset.widgets.count, 6), id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(Color(red: 0x2A / 255, green: 0x28 / 255, blue: 0x38 / 255))
                    .frame(width: 9, height: 9)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(.white.opacity(0.3), in: .rect(cornerRadius: 5))
    }
}
