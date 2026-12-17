import Foundation

/// Keeps full-resolution readings because the long-term history combines samples into minute buckets.
struct AppUsageAverages: Sendable {
    /// Reads are at least one second apart; include both ends of a five-minute window.
    static let capacity = 301

    private struct Sample: Sendable {
        var cpu: Double?
        var memory: UInt64
    }

    private struct Track: Sendable {
        var pid: Int32
        var samples = History<Sample>(capacity: AppUsageAverages.capacity)
    }

    private var tracks: [AppUsage.ID: Track] = [:]

    mutating func record(_ apps: [AppUsage], hasCPU: Bool, at date: Date) {
        let ids = Set(apps.map(\.id))
        tracks = tracks.filter { ids.contains($0.key) }
        for app in apps {
            var track = tracks[app.id] ?? Track(pid: app.pid)
            if track.pid != app.pid || track.samples.latest.map({ $0.date >= date }) == true {
                track = Track(pid: app.pid)
            }
            track.samples.append(Sample(cpu: hasCPU ? app.cpu : nil, memory: app.memory), at: date)
            tracks[app.id] = track
        }
    }

    mutating func retain(pids: Set<Int32>) {
        tracks = tracks.filter { pids.contains($0.value.pid) }
    }

    func averaged(_ apps: [AppUsage], over window: TopAppsAverage, at date: Date) -> [AppUsage] {
        guard window != .now else { return apps }
        return apps.compactMap { app in
            guard let track = tracks[app.id], track.pid == app.pid else { return nil }
            let points = track.samples.points(since: date.addingTimeInterval(-window.duration))
                .filter { $0.date <= date }
            guard !points.isEmpty else { return nil }
            let cpu = points.compactMap(\.value.cpu)
            var averaged = app
            averaged.cpu = cpu.isEmpty ? 0 : cpu.reduce(0, +) / Double(cpu.count)
            let memory = points.reduce(0.0) { $0 + Double($1.value.memory) } / Double(points.count)
            averaged.memory = UInt64(exactly: memory.rounded(.towardZero)) ?? .max
            return averaged
        }
    }
}
