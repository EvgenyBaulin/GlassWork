import AppKit
import GlassWorkCore
import SwiftUI

public struct UpdatesPanel: View {
    private let model: UpdatesModel

    public init(model: UpdatesModel) { self.model = model }

    public var body: some View {
        PanelFrame(module: .updates, subtitle: loc("\(model.count) updates")) {
            UpdatesContent(model: model)
        }
    }
}

/// Used by both the compact panel and the full-width page.
struct UpdatesContent: View {
    let model: UpdatesModel
    var now: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                HStack(spacing: 8) {
                    Text(UpdatesText.checked(model.store.lastCheckDate, now: now ?? context.date))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    checkButton
                }
            }
            UpdatesHeader(model: model)
            if model.updates.isEmpty, model.store.errorsBySource.keys.allSatisfy({
                !model.store.enabledSources.contains($0)
            }) {
                PanelMessage(
                    symbol: model.store.isChecking ? "arrow.triangle.2.circlepath" : "checkmark.circle",
                    title: emptyTitle,
                    tint: model.store.lastCheckDate == nil ? .secondary : Palette.green
                )
            }
            ForEach(visibleGroups, id: \.self) { group in
                groupSection(group)
                if group != visibleGroups.last { Divider() }
            }
        }
    }

    private var visibleGroups: [UpdateGroup] {
        UpdateGroup.allCases.filter { !model.rows(in: $0).isEmpty || !model.errors(in: $0).isEmpty }
    }

    private var emptyTitle: String {
        if model.store.isChecking { return loc("Checking for updates…") }
        return model.store.lastCheckDate == nil ? loc("Check for available updates") : loc("Everything is up to date")
    }

    private var checkButton: some View {
        HStack(spacing: 6) {
            if model.store.isChecking {
                ProgressView().controlSize(.mini)
            }
            Button(loc("Check now")) { Task { await model.check() } }
                .disabled(model.store.isChecking || model.hasRunningUpdate)
        }
        .controlSize(.small)
    }

    @ViewBuilder
    private func excludeButton(_ update: AvailableUpdate) -> some View {
        if let exclude = model.exclude {
            Button(loc("Don’t show updates for this")) { exclude(update) }
        }
    }

    @ViewBuilder
    private func groupSection(_ group: UpdateGroup) -> some View {
        let rows = model.rows(in: group)
        let errors = model.errors(in: group)
        if !rows.isEmpty || !errors.isEmpty {
            PanelSection(title: group.title, caption: "\(rows.count)") {
                ForEach(UpdateSourceID.allCases.filter { group.sources.contains($0) }, id: \.self) { source in
                    let sourceRows = rows.filter { $0.source == source }
                    if model.canUpdateAll(source: source) {
                        HStack {
                            if group == .developer {
                                Text(source.title).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(loc("Update all")) { Task { await model.runAll(source: source) } }
                                .disabled(model.store.isChecking)
                        }
                        .font(.system(size: 11))
                        .controlSize(.small)
                    }
                    KeyboardNavigationRows(sourceRows, activate: { update in
                        Task { await model.run(update) }
                    }) { update in
                        UpdateRow(
                            update: update, state: model.state(for: update),
                            disabled: model.store.isChecking || model.isCompleted(update),
                            output: model.queue.current?.id == update.id ? model.queue.lastOutputLine : nil,
                            run: { Task { await model.run(update) } },
                            remove: { model.queue.remove(id: update.id) },
                            cancel: { model.queue.cancelRunning() }
                        )
                        .contextMenu { excludeButton(update) }
                    }
                }
                ForEach(errors, id: \.source) { error in
                    HStack(alignment: .top, spacing: 8) {
                        Text(verbatim: "\(error.source.title): \(error.message)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button(loc("Retry")) { Task { await model.check(only: [error.source]) } }
                            .controlSize(.mini)
                            .disabled(model.store.isChecking || model.hasRunningUpdate)
                    }
                }
            }
        }
    }
}
