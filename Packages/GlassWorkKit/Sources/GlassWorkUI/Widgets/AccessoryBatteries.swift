import GlassWorkCore
import SwiftUI

/// What the Battery widget shows on a Mac without a battery of its own: the accessories that report one.
struct AccessoryBatteries: View {
    let size: WidgetSize
    let devices: [DeviceBattery]
    var display = HardwareDisplayOptions()
    @Environment(\.colorScheme) private var scheme

    private var ink: WidgetInk {
        WidgetInk(scheme: scheme)
    }

    private var sorted: [DeviceBattery] {
        display.devices(devices)
    }

    var body: some View {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        case .extraLarge: extraLarge
        }
    }

    // MARK: Pieces

    private func glyph(_ device: DeviceBattery, size pointSize: Int) -> some View {
        Group {
            if let name = device.kind.glyphName {
                // The designs draw only the mouse at 22 pt; the others stop at 18.
                let exported = name == "Mouse" ? pointSize : min(pointSize, 18)
                Image("Accessory\(name)\(exported)", bundle: .module).renderingMode(.template)
            } else {
                Image(systemName: "battery.75percent").font(.system(size: CGFloat(pointSize) * 0.8))
            }
        }
        .foregroundStyle(ink.strong)
        .frame(width: CGFloat(pointSize), height: CGFloat(pointSize))
    }

    private func bolt(x: CGFloat, y: CGFloat) -> some View {
        Image("AccessoryBolt11", bundle: .module).frame(width: 11, height: 11).offset(x: x, y: y)
    }

    private func percent(_ device: DeviceBattery) -> String {
        Format.percent(device.charge)
    }

    private func bar(_ device: DeviceBattery, x: CGFloat, y: CGFloat, width: CGFloat) -> some View {
        ThinBar(value: device.charge, tint: device.charge < display.warning(for: device) ? Palette.red : Palette.green)
            .frame(width: width, height: 4)
            .offset(x: x, y: y)
    }

    private func header(x: CGFloat, y: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Image("AccessoryBattery13", bundle: .module).frame(width: 13, height: 13).offset(x: x, y: y + 1)
            FrameText(
                text: loc("Battery").uppercased(), x: x + 18, y: y, size: 11, weight: .semibold,
                color: Palette.green, tracking: 0.44
            )
        }
    }

    /// The tile and title of the large sizes.
    private var tileHeader: some View {
        ZStack(alignment: .topLeading) {
            ModuleIcon(.battery, size: 28).offset(x: 16, y: 16)
            FrameText(text: loc("Battery"), x: 54, y: 21, size: 15, weight: .semibold, color: ink.strong)
        }
    }

    private func caption(_ text: String, x: CGFloat, y: CGFloat) -> some View {
        FrameText(
            text: text.uppercased(), x: x, y: y, size: 10.5, weight: .semibold, color: ink.strong.opacity(0x8C / 255),
            tracking: 0.63
        )
    }

    private var accessoriesCaption: String {
        display.values[ItemOption.deviceOrder]?
            .isEmpty == false ? loc("Accessories · \(devices.count)") :
            loc("Accessories · \(devices.count), lowest first")
    }

    /// How many rows of a list the height allows: whole rows only, a few points either way change nothing.
    private static func rows(base: Int, pitch: CGFloat, shift: FrameShift) -> Int {
        max(base + Int(((shift.high + 4) / pitch).rounded(.down)), 1)
    }

    // MARK: Sizes

    private var small: some View {
        FrameLayout(size: .small) { shift in
            if let lowest = sorted.first {
                header(x: 16, y: 13)
                glyph(lowest, size: 22).offset(x: 16, y: 40)
                FrameText(
                    text: percent(lowest), x: 14, y: 66, size: 44, weight: .heavy, design: .rounded,
                    color: ink.strong, width: 140
                )
                FrameText(
                    text: lowest.name, x: 16, y: 122 + shift.high, size: 13, weight: .semibold, color: ink.strong,
                    width: 138 + shift.wide
                )
                FrameText(
                    text: display.values[ItemOption.deviceOrder]?
                        .isEmpty == false ? loc("Selected accessory") : loc("Lowest accessory"), x: 16,
                    y: 140 + shift.high, size: 12, color: ink.normal,
                    width: 138 + shift.wide
                )
            }
        }
    }

    private var medium: some View {
        FrameLayout(size: .medium, give: CGSize(width: 8, height: 0)) { shift in
            Image("AccessoryDesktop26", bundle: .module)
                .renderingMode(.template)
                .foregroundStyle(ink.strong)
                .frame(width: 26, height: 26)
                .offset(x: 16, y: 18)
            FrameText(
                text: loc("No battery"), x: 16, y: 92 + shift.high, size: 15, weight: .semibold, color: ink.strong
            )
            Text(loc("Desktop Mac · showing your accessories"))
                .font(.system(size: 12))
                .foregroundStyle(ink.normal)
                .frame(width: 150, alignment: .leading)
                .offset(x: 16, y: 114 + shift.high)
            Rectangle().fill(ink.divider).frame(width: 1, height: 138 + shift.high).offset(x: 174, y: 16)
            ForEach(Array(sorted.prefix(3).enumerated()), id: \.element.id) { index, device in
                let y = 20 + CGFloat(index) * (46 + shift.high / 2)
                glyph(device, size: 14).offset(x: 188, y: y + 1)
                FrameText(
                    text: device.name, x: 208, y: y, size: 13, weight: .medium, color: ink.strong, width: 90
                )
                if display.showsState, device.isCharging {
                    bolt(x: 296 + shift.wide, y: y + 2)
                }
                FrameText(
                    text: percent(device), x: 288 + shift.wide, y: y, size: 13, weight: .semibold, color: ink.strong,
                    width: 60, alignment: .trailing
                )
                bar(device, x: 188, y: y + 21, width: 160 + shift.wide)
            }
        }
    }

    private func footer(_ shift: FrameShift) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(ink.divider).frame(width: 332 + shift.wide, height: 1).offset(x: 16, y: 286 + shift.high)
            Image("AccessoryDesktop18", bundle: .module)
                .renderingMode(.template)
                .foregroundStyle(ink.strong)
                .frame(width: 18, height: 18)
                .offset(x: 16, y: 300 + shift.high)
            Text(loc("This Mac has no internal battery. Accessories report their charge over Bluetooth."))
                .font(.system(size: 12))
                .lineSpacing(17 - 14.5)
                .foregroundStyle(ink.normal)
                .frame(width: 304 + shift.wide, alignment: .leading)
                .offset(x: 44, y: 300 + shift.high)
        }
    }

    private var large: some View {
        FrameLayout(size: .large, give: CGSize(width: 8, height: 24)) { shift in
            tileHeader
            FrameText(
                text: loc("Accessories"), x: 248 + shift.wide, y: 23, size: 12, color: ink.normal, width: 100,
                alignment: .trailing
            )
            caption(accessoriesCaption, x: 16, y: 58)
            ForEach(
                Array(sorted.prefix(Self.rows(base: 5, pitch: 40, shift: shift)).enumerated()), id: \.element.id
            ) { index, device in
                let y = 80 + CGFloat(index) * 40
                glyph(device, size: 14).offset(x: 16, y: y + 1)
                HStack(spacing: 8) {
                    Text(device.name).font(.system(size: 13, weight: .medium)).foregroundStyle(ink.strong)
                    if display.showsState, device.isCharging {
                        Image("AccessoryBolt11", bundle: .module).frame(width: 11, height: 11)
                    }
                }
                .lineLimit(1)
                .frame(width: 240, alignment: .leading)
                .offset(x: 36, y: y)
                FrameText(
                    text: percent(device), x: 288 + shift.wide, y: y, size: 13, weight: .semibold, color: ink.strong,
                    width: 60, alignment: .trailing
                )
                if display.showsComponents {
                    DeviceComponents(device: device).frame(width: 240, alignment: .leading).offset(x: 36, y: y + 16)
                } else { bar(device, x: 16, y: y + 21, width: 332 + shift.wide) }
            }
            footer(shift)
        }
    }

    private var extraLarge: some View {
        FrameLayout(size: .extraLarge, give: CGSize(width: 48, height: 24)) { shift in
            tileHeader
            FrameText(
                text: loc("Desktop Mac"), x: 264, y: 23, size: 12, color: ink.normal, width: 100, alignment: .trailing
            )
            Rectangle().fill(ink.divider).frame(width: 1, height: 350 + shift.high).offset(x: 380, y: 16)
            Image("AccessoryDesktop44", bundle: .module)
                .renderingMode(.template)
                .foregroundStyle(ink.strong)
                .frame(width: 44, height: 44)
                .offset(x: 16, y: 66)
            FrameText(
                text: loc("No internal battery"), x: 16, y: 124, size: 18, weight: .semibold, color: ink.strong
            )
            Text(
                loc(
                    """
                    This Mac runs on its power adapter. The widget shows your Bluetooth accessories instead, \
                    lowest first.
                    """
                )
            )
            .font(.system(size: 13))
            .lineSpacing(19 - 15.5)
            .foregroundStyle(ink.normal)
            .frame(width: 340, alignment: .leading)
            .offset(x: 16, y: 152)
            caption(loc("Lowest"), x: 16, y: 236 + shift.high)
            if let lowest = sorted.first {
                RingGauge(value: lowest.charge, tint: Palette.green, lineWidth: 8) {
                    Text(percent(lowest)).font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink.strong)
                }
                .frame(width: 72, height: 72)
                .offset(x: 16, y: 256 + shift.high)
                FrameText(
                    text: lowest.name, x: 104, y: 270 + shift.high, size: 15, weight: .semibold, color: ink.strong,
                    width: 260
                )
                FrameText(text: loc("Connected"), x: 104, y: 292 + shift.high, size: 12, color: ink.normal, width: 260)
            }
            caption(accessoriesCaption, x: 398, y: 22)
            ForEach(
                Array(sorted.prefix(Self.rows(base: 5, pitch: 66, shift: shift)).enumerated()), id: \.element.id
            ) { index, device in
                let y = 46 + CGFloat(index) * 66
                Circle().fill(ink.track).frame(width: 34, height: 34).offset(x: 398, y: y)
                glyph(device, size: 18).offset(x: 406, y: y + 8)
                FrameText(
                    text: device.name, x: 444, y: y, size: 14, weight: .medium, color: ink.strong,
                    width: 240 + shift.wide
                )
                if display.showsComponents {
                    DeviceComponents(device: device).frame(width: 240 + shift.wide, alignment: .leading).offset(
                        x: 444,
                        y: y + 19
                    )
                } else if display.showsState {
                    FrameText(
                        text: device.isConnected == false ? loc("Disconnected") : device
                            .isCharging ? loc("Charging") : loc("Connected"),
                        x: 444, y: y + 19, size: 12,
                        color: device.isCharging ? Palette.green : ink.normal, width: 240 + shift.wide
                    )
                }
                FrameText(
                    text: percent(device), x: 664 + shift.wide, y: y + 1, size: 18, weight: .heavy, design: .rounded,
                    color: ink.strong, width: 80, alignment: .trailing
                )
                bar(device, x: 444, y: y + 40, width: 300 + shift.wide)
            }
        }
    }
}

extension DeviceBattery.Kind {
    /// The name of the exported glyph, or nil for a kind the designs have none for.
    var glyphName: String? {
        switch self {
        case .headphones: "Pods"
        case .mouse: "Mouse"
        case .keyboard: "Keyboard"
        case .trackpad: "Trackpad"
        case .other: nil
        }
    }
}
