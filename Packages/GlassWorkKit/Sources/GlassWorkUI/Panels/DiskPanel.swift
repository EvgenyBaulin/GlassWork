import GlassWorkCore
import SwiftUI

struct DiskPanel: View {
    let monitor: SystemMonitor

    var body: some View {
        DiskPanelContent(
            volumes: monitor.volumes,
            activity: monitor.diskActivity,
            points: { monitor.displayPoints($0, module: .disk, in: .minute) }
        )
    }
}

/// Every mounted volume with its free space and what kind of volume it is, then the last minute of reads and writes.
struct DiskPanelContent: View {
    let volumes: [DiskVolume]
    let activity: DiskActivity?
    let points: (Metric) -> [History<Double>.Point]
    @Environment(\.panelActions) private var actions

    var body: some View {
        PanelFrame(
            module: .disk,
            subtitle: loc("\(volumes.count) volumes"),
            footerTitle: loc("Open Disk Utility"),
            footerAction: { actions.openApp("com.apple.DiskUtility") }
        ) {
            // With no volumes, the header's divider is the only one needed.
            if !volumes.isEmpty {
                KeyboardNavigationRows(volumes) { volume in
                    row(volume)
                }
                Divider()
            }
<<<<<<< HEAD
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(loc("Read · Write")).font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 8)
                    Text(loc("R \(DiskText.rate(activity?.read ?? 0)) · W \(DiskText.rate(activity?.write ?? 0))"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
=======
            Divider()
            if HardwareDisplayOptions(options: actions.moduleOptions(.disk)).showsHistory {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(loc("Read · Write")).font(.system(size: 12, weight: .semibold))
                        Spacer(minLength: 8)
                        Text(loc("R \(DiskText.rate(activity?.read ?? 0)) · W \(DiskText.rate(activity?.write ?? 0))"))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    InteractiveChart(
                        series: [
                            rateSeries("read", loc("Read"), Palette.cyan.opacity(0.85), .diskRead),
                            rateSeries("write", loc("Write"), Palette.cyan.opacity(0.4), .diskWrite),
                        ],
                        mirrored: true,
                        height: 48,
                        areaOpacity: 1,
                        lineWidth: nil
                    )
                    .padding(.top, 9)
                    Text
                        .arrows(
                            HardwareDisplayOptions(options: actions.moduleOptions(.disk)).period
                                .map { loc("Last \(Int($0 / 60)) min") } ?? loc("read ↑   write ↓   last minute")
                        )
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 6)
>>>>>>> origin/main
                }
            }
        }
    }

    /// The name and free space, a bar of the used share under the name, and a line on what the volume is.
    private func row(_ volume: DiskVolume) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image("PanelDisk", bundle: .module)
                    .renderingMode(.template)
                    .foregroundStyle(.primary)
                    .frame(width: 15, height: 15)
                Text(volume.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                Text(loc("\(DiskText.size(Double(volume.free))) free of \(DiskText.size(Double(volume.total)))"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Group {
                ThinBar(value: 1 - volume.freeShare, tint: volume.freeShare < 0.1 ? Palette.orange : Palette.cyan)
                    .padding(.top, 7)
                let detail = DiskText.detail(volume)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .padding(.top, 6)
                }
            }
            .padding(.leading, 22)
        }
    }

    private func rateSeries(_ id: String, _ title: String, _ color: Color, _ metric: Metric) -> ChartSeries {
        ChartSeries(id: id, title: title, color: color, points: points(metric)) {
            Format.rate($0, style: .precise)
        }
    }
}

/// Words and figures of the Disk panel.
enum DiskText {
    /// What the volume is, from what the system reports about it: "APFS · startup disk · purgeable 18 GB counted as
    /// free", "External · APFS", "Disk image · read-only".
    static func detail(_ volume: DiskVolume) -> String {
        let isStartup = volume.path == "/"
        var parts: [String] = []
        if volume.isDiskImage == true {
            parts.append(loc("Disk image"))
        } else if volume.isNetwork == true {
            parts.append(loc("Network volume"))
        } else if !volume.isInternal {
            parts.append(loc("External"))
        }
        if volume.isDiskImage != true, let format = volume.format, !format.isEmpty {
            parts.append(format)
        }
        if isStartup {
            parts.append(loc("startup disk"))
        } else if volume.isReadOnly == true {
            // The startup disk is the sealed, read-only system volume on every Mac, so saying so there tells nothing.
            parts.append(loc("read-only"))
        }
        if let purgeable = volume.purgeable, purgeable > 0 {
            parts.append(loc("purgeable \(size(Double(purgeable))) counted as free"))
        }
        return parts.joined(separator: " · ")
    }

    /// Three significant digits without trailing zeros, in decimal units like Finder: 214 GB, 1.21 TB, 2.1 GB, 18 GB.
    static func size(_ bytes: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var scaled = max(bytes, 0)
        var index = 0
        while scaled >= 999.5, index < units.count - 1 {
            scaled /= 1000
            index += 1
        }
        let decimals = scaled < 9.995 ? 2 : scaled < 99.95 ? 1 : 0
        var digits = String(format: "%.\(decimals)f", scaled)
        if digits.contains(".") {
            while digits.hasSuffix("0") {
                digits.removeLast()
            }
            if digits.hasSuffix(".") {
                digits.removeLast()
            }
        }
        return "\(digits) \(units[index])"
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        "\(size(bytesPerSecond))/s"
    }
}
