import GlassWorkCore
import SwiftUI

struct NotesPanel: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions
    @Environment(\.colorScheme) private var scheme
    @FocusState private var isTyping: Bool

    var body: some View {
        let store = monitor.everyday
        let options = actions.moduleOptions(.notes)
        let isMono = options.choice(ItemOption.notesFont, default: NotesFont.system) == .mono
        let ink = EverydayInk(scheme: scheme)
        let count = store.data.note.count
        // Every change is written at once, so the note is always saved.
        PanelFrame(module: .notes, subtitle: loc("Saved")) {
            VStack(alignment: .leading, spacing: 16) {
                TextEditor(text: Binding(
                    get: { store.data.note },
                    set: { value in store.update { $0.note = value } }
                ))
                .font(.system(size: 13, design: isMono ? .monospaced : .default))
                .lineSpacing(4)
                .foregroundStyle(ink.strong)
                .tint(Palette.yellow)
                .scrollContentBackground(.hidden)
                .focused($isTyping)
                .padding(.horizontal, 7)
                .padding(.vertical, 10)
                .frame(height: options.choice(ItemOption.panelSize, default: PanelSize.medium).noteHeight)
                .background(ink.strong.opacity(0x0F / 255), in: .rect(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(isTyping ? Palette.yellow.opacity(0.7) : ink.rowDivider, lineWidth: 1.5)
                }
                HStack(spacing: 8) {
                    Text(CountedText.choose(count, singular: loc("1 character"), plural: loc("\(count) characters")))
                        .foregroundStyle(ink.caption)
                    Spacer(minLength: 0)
                    Text(loc("⌘A ⌘C ⌘V work")).foregroundStyle(ink.faint)
                }
                .font(.system(size: 11))
                .lineLimit(1)
            }
        }
    }
}

private struct MonthGridCell: Identifiable {
    enum Content { case week(Int), day(Int?) }

    let id: Int
    let content: Content
}

/// One month with today marked. Panels can add ISO week numbers and a dot under days that have events.
struct MonthGrid: View {
    let month: Date
    var eventDays: Set<Int> = []
    var showsWeeks = false
    /// The height of a day. A widget with less room than its design makes it smaller.
    var cellHeight: CGFloat = 24

    private static let weekWidth: CGFloat = 20

    private var columns: [GridItem] {
        let days = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        return showsWeeks ? [GridItem(.fixed(Self.weekWidth), spacing: 2)] + days : days
    }

    var body: some View {
        let today = Calendar.current.component(.day, from: month)
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(cells) { item in
                switch item.content {
                case let .week(number):
                    Text("\(number)")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .frame(width: Self.weekWidth, height: cellHeight)
                case let .day(day):
                    cell(day, isToday: day == today)
                }
            }
        }
    }

    /// Week numbers and days in one flat list, so the grid sees plain cells with stable ids.
    private var cells: [MonthGridCell] {
        var items: [MonthGridCell.Content] = []
        for row in MonthRows.rows(for: month) {
            if showsWeeks {
                items.append(.week(row.week))
            }
            items += row.days.map { .day($0) }
        }
        return items.enumerated().map { MonthGridCell(id: $0.offset, content: $0.element) }
    }

    private func cell(_ day: Int?, isToday: Bool) -> some View {
        Text(day.map(String.init) ?? "")
            .font(.system(size: 12, weight: isToday ? .bold : .regular))
            .monospacedDigit()
            .frame(width: 24, height: cellHeight)
            .background(isToday ? Palette.red : .clear, in: Circle())
            .overlay(alignment: .bottom) {
                if let day, eventDays.contains(day) {
                    Circle()
                        .fill(isToday ? Color.white : Palette.red)
                        .frame(width: 3, height: 3)
                        .padding(.bottom, 2)
                }
            }
    }
}

/// What a click on a colour copies. The choice is the same one as in Settings.
struct ColourFormatPicker: View {
    let format: ColourFormat
    let select: (ColourFormat) -> Void

    var body: some View {
        Picker(loc("Copy as"), selection: Binding(get: { format }, set: select)) {
            Text("HEX").tag(ColourFormat.hex)
            Text("RGB").tag(ColourFormat.rgb)
            Text("HSL").tag(ColourFormat.hsl)
            Text("SwiftUI").tag(ColourFormat.swiftUI)
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
    }
}

struct DeviceBatteriesPanel: View {
    let monitor: SystemMonitor

    var body: some View {
        PanelFrame(module: .deviceBatteries, subtitle: "") {
            DeviceBatteryList(devices: monitor.deviceBatteries, hasRead: monitor.hasReadDevices)
        }
    }
}

/// Accessory batteries, or what is happening instead: the first read still running, or no devices.
struct DeviceBatteryList: View {
    let devices: [DeviceBattery]
    let hasRead: Bool

    var body: some View {
        if !hasRead {
            Text(loc("Looking for devices…"))
                .foregroundStyle(.secondary)
                .font(.system(size: 12))
        } else if devices.isEmpty {
            Text(loc("No devices with a battery connected"))
                .foregroundStyle(.secondary)
                .font(.system(size: 12))
        }
        ForEach(devices) { device in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(device.name).font(.system(size: 13))
                    Spacer()
                    if device.isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.green)
                            .help(loc("Charging"))
                    }
                    Text(Format.percent(device.charge)).monospacedDigit().font(.system(size: 13))
                }
                ThinBar(value: device.charge, tint: device.charge < 0.2 ? Palette.red : Palette.green)
            }
        }
    }
}

extension Color {
    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(
            red: Double(value >> 16 & 0xFF) / 255,
            green: Double(value >> 8 & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

extension NSColor {
    /// "#RRGGBB" in sRGB.
    var hexString: String? {
        guard let color = usingColorSpace(.sRGB) else { return nil }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent]
            .map { Int(($0 * 255).rounded()) }
        return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }
}
