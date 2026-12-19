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
                                .disabled(model.store.isChecking || model.hasRunningUpdate)
                        }
                        .font(.system(size: 11))
                        .controlSize(.small)
                    }
                    ForEach(sourceRows) { update in
                        UpdateRow(
                            update: update, state: model.state(for: update),
                            disabled: model.hasRunningUpdate || model.store.isChecking || model.isCompleted(update)
                        ) { Task { await model.run(update) } }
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

private struct UpdateRow: View {
    let update: AvailableUpdate
    let state: UpdateRunState?
    let disabled: Bool
    let run: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                icon
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(update.name)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(2)
                    Text(verbatim: "\(update.installedVersion) → \(update.latestVersion)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if state == .running {
                    ProgressView().controlSize(.small).accessibilityLabel(loc("Updating…"))
                } else {
                    Button(actionTitle, action: run)
                        .controlSize(.small)
                        .disabled(disabled)
                        .help(actionHelp)
                }
            }
            if let state {
                result(state)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 34)
            }
        }
        .padding(.vertical, 3)
    }

    private var actionTitle: String {
        if case .command = update.action { return loc("Update") }
        return loc("Open")
    }

    private var actionHelp: String {
        if case let .command(argv, _) = update.action {
            let prefix = update.action.isBackgroundCommand ? loc("Run command") : loc("Open in Terminal")
            return prefix + ": " + argv.joined(separator: " ")
        }
        return loc("Open")
    }

    @ViewBuilder
    private var icon: some View {
        if let url = appURL {
            Image(nsImage: appIcon(url))
                .resizable().scaledToFit()
        } else {
            Image(systemName: update.source.symbol)
                .font(.system(size: 20))
                .foregroundStyle(Palette.blue)
        }
    }

    private func appIcon(_ url: URL) -> NSImage {
        IconCache.shared.image(for: "updates-app:\(url.path)", size: 26) {
            if let bundle = Bundle(url: url),
               let name = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String
            {
                let filename = name.hasSuffix(".icns") ? name : name + ".icns"
                if let resource = bundle.resourceURL?.appending(path: filename),
                   let image = NSImage(contentsOf: resource) { return image }
            }
            return NSWorkspace.shared.icon(forFile: url.path)
        } ?? NSImage()
    }

    private var appURL: URL? {
        if case let .openApp(url) = update.action { return url }
        for key in update.deduplicationKeys where key.hasPrefix("app:") {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: String(key.dropFirst(4))) {
                return url
            }
        }
        if update.source == .appStore || update.id.hasPrefix("brew:cask:") {
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: update.name)
                ?? NSWorkspace.shared.fullPath(forApplication: update.name).map { URL(filePath: $0) }
        }
        return nil
    }

    @ViewBuilder
    private func result(_ state: UpdateRunState) -> some View {
        switch state {
        case .running: Text(loc("Updating…"))
        case .opened: Text(loc("Opened"))
        case .terminalOpened: Text(loc("Opened in Terminal — finish the update there"))
        case let .succeeded(output):
            Label(loc("Updated"), systemImage: "checkmark.circle").foregroundStyle(Palette.green)
            outputDisclosure(output)
        case let .failed(output):
            Label(loc("Update failed"), systemImage: "exclamationmark.circle").foregroundStyle(Palette.orange)
            outputDisclosure(output)
        }
    }

    @ViewBuilder
    private func outputDisclosure(_ output: String) -> some View {
        if !output.isEmpty {
            DisclosureGroup(loc("Command output")) {
                Text(output).textSelection(.enabled).font(.system(size: 10, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
