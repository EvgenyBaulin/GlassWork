import GlassWorkCore
import SwiftUI

struct OverviewPanel: View {
    let monitor: SystemMonitor

    var body: some View {
        OverviewPanelContent(
            cpu: monitor.cpu,
            memory: monitor.memory,
            disk: monitor.volumes.first,
            processes: monitor.processes,
            gpu: monitor.gpus.first
        )
    }
}

/// Rings for CPU, memory and the startup disk, then the busiest processes with their CPU and memory.
struct OverviewPanelContent: View {
    let cpu: CPUSample?
    let memory: MemorySample?
    let disk: DiskVolume?
    let processes: [ProcessUsage]
    var gpu: GPUSample?
    @Environment(\.panelActions) private var actions

    var body: some View {
        PanelFrame(
            module: .overview,
            subtitle: cpu == nil && memory == nil && disk == nil ? loc("Collecting data…") : loc("Updated now"),
            footerTitle: loc("Open Activity Monitor"),
            footerAction: { actions.openApp("com.apple.ActivityMonitor") }
        ) {
            HStack(alignment: .top, spacing: 0) {
                if actions.moduleOptions(.overview).flag(ItemOption.showsCPU, default: true) { ring(
                    cpu?.total,
                    Palette.blue,
                    loc("CPU"),
                    cpu.map { loc("User \(Format.percent($0.user)) · Sys \(Format.percent($0.system))") }
                )
                }
                if actions.moduleOptions(.overview).flag(ItemOption.showsMemory, default: true) { ring(
                    memory?.usedShare,
                    Palette.green,
                    loc("Memory"),
                    memory.map(MemoryText.usedOfTotal)
                ) }
                if actions.moduleOptions(.overview).flag(ItemOption.showsDisk, default: true) { ring(
                    disk.map { 1 - $0.freeShare },
                    Palette.cyan,
                    loc("Disk"),
                    disk.map { loc("\(DiskText.size(Double($0.free))) free") }
                )
                }
                if actions.moduleOptions(.overview)[ItemOption.showsGPU] == "true" {
                    ring(gpu?.utilization, Palette.purple, loc("GPU"), gpu?.name)
                }
            }
            .padding(.bottom, 2)
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text(loc("Busiest right now")).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(loc("CPU · Memory")).font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                TopProcesses(processes: processes, sort: .cpu)
            }
        }
    }

    /// No value yet is a dash, not a ring at 0%.
    private func ring(_ value: Double?, _ tint: Color, _ title: String, _ caption: String?) -> some View {
        VStack(spacing: 0) {
            RingGauge(value: value ?? 0, tint: tint, lineWidth: 6) {
                Text(value.map { Format.percent($0) } ?? "—").font(.system(size: 16, weight: .heavy, design: .rounded))
            }
            .frame(width: 64, height: 64)
            Text(title).font(.system(size: 12, weight: .semibold)).padding(.top, 8)
            Text(caption ?? " ").font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1).padding(.top, 3)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Memory figures in the binary units Activity Monitor uses, so a 32 GB Mac reads 32 GB: 19.8 GB, 32 GB, 512 MB.
enum MemoryText {
    static func parts(_ bytes: UInt64) -> (number: String, unit: String) {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var scaled = Double(bytes)
        var index = 0
        while scaled >= 1023.95, index < units.count - 1 {
            scaled /= 1024
            index += 1
        }
        var number = String(format: "%.1f", scaled)
        if number.hasSuffix(".0") {
            number.removeLast(2)
        }
        return (number, units[index])
    }

    static func bytes(_ bytes: UInt64) -> String {
        let (number, unit) = parts(bytes)
        return LocalizedFormat.localizedUnit("\(number) \(unit)")
    }

    /// "19.8 of 32 GB", with the unit once when both share it.
    static func usedOfTotal(_ memory: MemorySample) -> String {
        let used = parts(memory.used)
        let total = parts(memory.total)
        return used.unit == total.unit
            ? loc("\(LocalizedFormat.localizedUnit(used.number)) of \(bytes(memory.total))")
            : loc("\(bytes(memory.used)) of \(bytes(memory.total))")
    }
}
