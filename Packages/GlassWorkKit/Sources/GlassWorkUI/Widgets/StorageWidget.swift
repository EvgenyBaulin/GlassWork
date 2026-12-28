import GlassWorkCore
import SwiftUI
import WidgetKit

/// Space on the startup disk, then the external drives and disk images. The large sizes add what the Finder
/// would show for the disk: how much can be purged, the file system and how a drive is attached.
struct StorageWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot

    /// Number and unit of a size, as the design writes them: "182 GB", "3.1 GB", "1.21 TB".
    private static func parts(_ bytes: UInt64) -> (number: String, unit: String) {
        var value = Double(bytes)
        var unit = "B"
        for next in ["KB", "MB", "GB", "TB", "PB"] where value >= 1000 {
            value /= 1000
            unit = next
        }
        let digits = unit == "TB" ? 2 : (value >= 10 ? 0 : 1)
        let number = String(format: "%.\(digits)f", locale: AppLocalization.numberLocale, value)
        return (number, LocalizedFormat.localizedUnit(unit))
    }

    private static func size(_ bytes: UInt64) -> String {
        let (number, unit) = parts(bytes)
        return "\(number) \(unit)"
    }

    private var main: DiskVolume? {
        snapshot.volumes.first
    }

    private var others: [DiskVolume] {
        Array(snapshot.volumes.dropFirst())
    }

    private var figure: DiskFigure {
        snapshot.displayOptions(.disk).values.choice(ItemOption.diskFigure, default: .free)
    }

    var body: some View {
        if figure == .activity {
            DiskActivityWidget(context: TimeContext(
                size: size,
                snapshot: snapshot,
                now: snapshot.date,
                showsSeconds: false
            ))
        } else if figure == .both {
            VStack {
                storage
                Text(
                    "↓ \(LocalizedFormat.rate(snapshot.diskActivity?.read ?? 0)) · ↑ \(LocalizedFormat.rate(snapshot.diskActivity?.write ?? 0))"
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        } else { storage }
    }

    @ViewBuilder private var storage: some View {
        if main == nil {
            WidgetChecking(symbol: ModuleID.disk.symbol, tint: Palette.cyan)
        } else {
            switch size {
            case .small, .medium: compact
            case .large: large
            case .extraLarge: extraLarge
            }
        }
    }

    private func ring(
        diameter: CGFloat,
        line: CGFloat,
        figure figureSize: CGFloat,
        unitLine: Bool = false
    ) -> some View {
        RingGauge(
            value: main?.freeShare ?? 0,
            tint: Palette.cyan,
            lineWidth: line,
            readout: RingReadout(
                usedTitle: loc("Free"),
                freeTitle: loc("Used"),
                usedValue: main.map { LocalizedFormat.bytes(Double($0.free), style: .compact) },
                freeValue: main
                    .map { LocalizedFormat.bytes(Double($0.total - min($0.free, $0.total)), style: .compact) }
            )
        ) {
            VStack(spacing: 0) {
                if figure == .freePercent {
                    Text(main.map { Format.percent($0.freeShare) } ?? "—")
                        .font(.system(size: figureSize, weight: .semibold, design: .rounded))
                } else if let main, unitLine {
                    let free = Self.parts(main.free)
                    Text(free.number).font(.system(size: figureSize, weight: .heavy, design: .rounded))
                    Text(loc("\(free.unit) free")).font(.system(size: figureSize > 30 ? 13 : 11))
                        .foregroundStyle(.secondary)
                } else if let main {
                    // "182 GB" over "free": a bare "182G" in a ring did not say what it counted.
                    Text(LocalizedFormat.bytes(Double(main.free)))
                        .font(.system(size: figureSize, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, line + 4)
                    Text(loc("disk.free")).font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    Text(verbatim: "—").font(.system(size: figureSize, weight: .semibold, design: .rounded))
                }
            }
        }
        .frame(width: diameter, height: diameter)
    }

    private var compact: some View {
        HStack(spacing: 16) {
            VStack(spacing: 4) {
                ring(diameter: 112, line: 10, figure: 20)
                // The ring is the startup disk unless another volume was chosen, which has to be named.
                if let main, main.path != "/" {
                    Text(main.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                        .frame(maxWidth: 112)
                }
            }
            if size != .small {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(others.prefix(4)) { volume in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(volume.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                ThinBar(value: 1 - volume.freeShare, tint: Palette.cyan)
                            }
                            if volume.isEjectable {
                                WidgetActionButton(action: .eject(path: volume.path)) {
                                    Image(systemName: "eject.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 22, height: 22)
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        WidgetFrameHeader(
            module: .disk,
            title: loc("Storage and Drives"),
            note: loc("\(snapshot.volumes.count) volumes")
        )
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            HStack(alignment: .top, spacing: 16) {
                ring(diameter: 100, line: 10, figure: 28, unitLine: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(main?.name ?? "—").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(freeOf).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    if let purgeable = main?.purgeable, purgeable > 0 {
                        Text(loc("Purgeable \(Self.size(purgeable))"))
                            .font(.system(size: 11)).foregroundStyle(.tertiary)
                    }
                    if let kind = mainKind {
                        Text(kind).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                .padding(.top, 10)
            }
            .padding(.top, 10)
            Divider().padding(.top, 16)
            driveHeading.padding(.top, 13)
            drives(iconSize: 30, spacing: 12).padding(.top, 10)
            Spacer(minLength: 0)
        }
    }

    private var extraLarge: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                header
                VStack(spacing: 0) {
                    ring(diameter: 150, line: 14, figure: 40, unitLine: true).padding(.top, 8)
                    Text(main?.name ?? "—").font(.system(size: 16, weight: .semibold)).padding(.top, 14)
                    Text(freeOf).font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 2)
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    ForEach(facts, id: \.title) { fact in
                        HStack {
                            Text(fact.title).foregroundStyle(.secondary)
                            Spacer()
                            Text(fact.value).fontWeight(.medium)
                        }
                        .font(.system(size: 12))
                    }
                }
            }
            .frame(width: 348)
            Divider().padding(.horizontal, 16)
            VStack(alignment: .leading, spacing: 0) {
                driveHeading
                drives(iconSize: 36, spacing: 24).padding(.top, 16)
                Spacer(minLength: 0)
                Divider()
                Text(loc("Free space and disk health are informational. Finder handles all unmount and eject actions."))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var freeOf: String {
        guard let main else { return "—" }
        return loc("\(Self.size(main.free)) free of \(Self.size(main.total))")
    }

    private var mainKind: String? {
        guard let main else { return nil }
        let parts = [main.format, main.isInternal ? loc("internal SSD") : main.connection].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var facts: [(title: String, value: String)] {
        guard let main else { return [] }
        var rows = [(loc("Used"), Self.size(main.total - min(main.free, main.total)))]
        if let purgeable = main.purgeable {
            rows.append((loc("Purgeable"), Self.size(purgeable)))
        }
        if let mainKind {
            rows.append((loc("Format"), mainKind))
        }
        return rows
    }

    private var driveHeading: some View {
        WidgetSection(title: loc("External drives and images · \(others.count)"))
    }

    private func drives(iconSize: CGFloat, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(others.prefix(3)) { volume in
                HStack(spacing: 12) {
                    Image(systemName: volume.isDiskImage == true ? "opticaldisc" : "externaldrive")
                        .font(.system(size: iconSize * 0.45))
                        .foregroundStyle(tint(volume))
                        .frame(width: iconSize, height: iconSize)
                        .background(tint(volume).opacity(0.2), in: .rect(cornerRadius: iconSize * 0.28))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(volume.name)
                            .font(.system(size: iconSize > 30 ? 15 : 13, weight: .semibold))
                            .lineLimit(1)
                        if let detail = detail(volume), iconSize > 30 {
                            Text(detail).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        ThinBar(value: 1 - volume.freeShare, tint: tint(volume))
                        Text(
                            volume.isDiskImage == true
                                ? loc("Disk image")
                                : loc("\(Self.size(volume.free)) free")
                        )
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func detail(_ volume: DiskVolume) -> String? {
        var parts: [String] = []
        if volume.isReadOnly == true, volume.isDiskImage == true {
            parts.append(loc("Read-only"))
        } else if let connection = volume.connection {
            parts.append(connection)
        }
        if volume.isDiskImage != true, let format = volume.format {
            parts.append(format)
        }
        parts.append(Self.size(volume.total))
        return parts.joined(separator: " · ")
    }

    private func tint(_ volume: DiskVolume) -> Color {
        if volume.isDiskImage == true { return Palette.purple }
        let index = others.firstIndex(of: volume) ?? 0
        return [Palette.cyan, Palette.orange, Palette.purple][index % 3]
    }
}

/// The tile, title and note at the top of the large widgets.
struct WidgetFrameHeader: View {
    let module: ModuleID
    let title: String
    var note = ""

    var body: some View {
        HStack(spacing: 10) {
            ModuleIcon(module, size: 28)
            Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 8)
            Text(note).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
