import Foundation
import GlassWorkCore
import Observation

@MainActor @Observable
final class LocalBuildUpdates {
    private(set) var status = AutoUpdate.status(isInstalled: false, lastBuild: nil)
    private(set) var control = AutoUpdateControlState()
    private(set) var checkout: URL?
    private(set) var hasLog = false
    @ObservationIgnored private let runner: any ProcessRunning = ProcessRunner()

    init() {
        refresh()
    }

    func refresh() {
        let manager = FileManager.default
        // The compiled source path remains usable for local builds while that checkout still exists.
        let source = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        checkout = AutoUpdate.sourceCheckout(
            candidates: [source.path(percentEncoded: false), AutoUpdate.stateFolder().appending(path: "src").path],
            exists: { manager.fileExists(atPath: $0) }
        )
        let installed = manager.fileExists(atPath: AutoUpdate.agentURL().path(percentEncoded: false))
        let stamp = try? manager.attributesOfItem(atPath: AutoUpdate.stampURL().path(percentEncoded: false))
        status = AutoUpdate.status(isInstalled: installed, lastBuild: stamp?[.modificationDate] as? Date)
        hasLog = manager.fileExists(atPath: AutoUpdate.logURL().path(percentEncoded: false))
    }

    func perform(_ operation: AutoUpdateOperation) async {
        refresh()
        guard let checkout, control.begin(operation, hasCheckout: true) else { return }
        let result = await AutoUpdateCommand(checkout: checkout, operation: operation).run(using: runner)
        refresh()
        control.finish(result)
    }
}
