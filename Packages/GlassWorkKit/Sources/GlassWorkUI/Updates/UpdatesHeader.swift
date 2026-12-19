import GlassWorkCore
import SwiftUI

/// Shared batch actions for the panel and the main window.
struct UpdatesHeader: View {
    let model: UpdatesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { backgroundButton; terminalButton }
                VStack(alignment: .leading, spacing: 8) { backgroundButton; terminalButton }
            }
            if model.queue.isRunning {
                Text(UpdatesText.progress(model.queue.finished + 1, total: model.queue.total))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if !model.manualUpdates.isEmpty {
                HStack(spacing: 8) {
                    Text(UpdatesText.manual(model.manualUpdates.count))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button(loc("Open all")) { Task { await model.openAll() } }
                        .disabled(model.store.isChecking || model.isOpeningManual)
                }
            }
        }
        .controlSize(.small)
    }

    private var backgroundButton: some View {
        Button(loc("Update all")) { Task { await model.runAll() } }
            .disabled(model.backgroundUpdates.isEmpty || model.store.isChecking)
    }

    @ViewBuilder
    private var terminalButton: some View {
        if !model.terminalUpdates.isEmpty || model.isOpeningTerminal {
            Button(UpdatesText.terminal(model.terminalUpdates.count)) { Task { await model.runAllInTerminal() } }
                .disabled(model.store.isChecking || model.isOpeningTerminal)
        }
    }
}
