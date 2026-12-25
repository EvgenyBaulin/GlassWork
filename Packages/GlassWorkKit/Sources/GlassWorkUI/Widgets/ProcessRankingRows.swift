import GlassWorkCore
import SwiftUI

/// Process and application rows share one filtering and ranking projection on every surface.
struct ProcessRankingRows: View {
    let apps: [AppUsage]
    let processes: [ProcessUsage]
    let options: [String: String]
    let cores: Int
    let limit: Int
    var body: some View {
        let choice = TopAppsOptions(options: options)
        let candidates = choice.usesProcesses ? processes : apps.map {
            ProcessUsage(bundleID: $0.bundleID, pid: $0.pid, name: $0.name, cpu: $0.cpu, memory: $0.memory)
        }
        TopProcessRows(
            processes: choice.project(candidates, cores: cores, limit: limit),
            limit: limit,
            ranking: choice.ranking,
            preservesOrder: true
        )
    }
}
