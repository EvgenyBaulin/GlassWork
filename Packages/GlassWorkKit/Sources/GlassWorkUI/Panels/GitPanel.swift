import AppKit
import GlassWorkCore
import SwiftUI

struct GitPanel: View {
    let reading: GitReading?
    let selected: String?
    let manual: [String]
    var now = Date()
    @Environment(\.panelActions) private var actions
    @State private var hovered: String?

    /// `hoveredRow` draws a row as if the pointer were over it, for snapshots.
    init(reading: GitReading?, selected: String?, manual: [String], now: Date = Date(), hoveredRow: String? = nil) {
        self.reading = reading
        self.selected = selected
        self.manual = manual
        self.now = now
        _hovered = State(initialValue: hoveredRow)
    }

    private static let privacySettings = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
    )

    private var repositories: [GitRepository] {
        reading?.repositories ?? []
    }

    private var readable: [GitRepository] {
        repositories.filter { $0.problem == nil }
    }

    private var inMenuBar: String? {
        reading?.selected(path: selected)?.path
    }

    var body: some View {
        PanelFrame(
            module: .git,
            subtitle: repositories.isEmpty ? "" : subtitle,
            footerTitle: reading == .notInstalled ? nil : loc("Add Folder…"),
            footerAction: addFolder
        ) {
            switch reading {
            case nil:
                PanelMessage(symbol: "arrow.triangle.branch", title: loc("Looking for repositories…"))
            case .notInstalled:
                PanelMessage(
                    symbol: "arrow.triangle.branch",
                    title: loc("Git is not on this Mac"),
                    detail: loc("This item is for programmers — you can turn it off.")
                )
                TurnOffItemButton(module: .git)
            case .repositories where repositories.isEmpty:
                PanelMessage(
                    symbol: "folder",
                    title: loc("No repositories found"),
                    detail: loc("GlassWork looks in ~/Developer. Add other folders below.")
                )
            case .repositories:
                list
            }
        }
    }

    private var subtitle: String {
        repositories.count == 1 ? loc("1 repository") : loc("\(repositories.count) repositories")
    }

    @ViewBuilder
    private var list: some View {
        KeyboardNavigationRows(repositories.filter { $0.problem != nil }) { repository in
            problem(repository)
        }
        // Rows reach past the content edge by their padding, so their text lines up with the rest of the panel.
        VStack(alignment: .leading, spacing: 4) {
            KeyboardNavigationRows(readable.prefix(10), activate: { repository in
                actions.setOption(.git, DeveloperOptions.Key.repository, repository.path)
            }) { repository in
                row(repository)
            }
        }
        .padding(.horizontal, -8)
        .padding(.vertical, -6)
        if readable.count > 10 {
            Text(loc("and \(readable.count - 10) more")).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        ReadOnlyNote(
            text: loc("Read-only: GlassWork never commits, fetches or pushes. Ahead and behind use your last fetch.")
        )
    }

    private func row(_ repository: GitRepository) -> some View {
        let isHovered = hovered == repository.path
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(repository.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if repository.path == inMenuBar {
                        HStack(spacing: 4) {
                            Circle().fill(Palette.blue).frame(width: 6, height: 6)
                            Text(loc("In menu bar")).font(.system(size: 10)).foregroundStyle(.tertiary)
                        }
                    }
                }
                HStack(spacing: 4) {
                    PanelGlyph(kind: .gitBranch, box: 11)
                    Text(repository.status?.head ?? "—")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(caption(repository))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .padding(.leading, 15)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                badges(repository.status)
                if isHovered {
                    rowActions(repository)
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(.white.opacity(isHovered ? 0.08 : 0), in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .onHover { inside in
            let path = inside ? repository.path : nil
            if hovered != path { hovered = path }
        }
        .onTapGesture { actions.setOption(.git, DeveloperOptions.Key.repository, repository.path) }
    }

    private func caption(_ repository: GitRepository) -> String {
        if let behind = repository.status?.behind, behind > 0 {
            return loc("Behind by \(behind) since your last fetch")
        }
        guard let date = repository.lastCommit else { return loc("No commits yet") }
        return loc("Last commit \(DeveloperText.ago(date, to: now))")
    }

    @ViewBuilder
    private func badges(_ status: GitStatus?) -> some View {
        if let status {
            if status.isClean, status.ahead == 0, status.behind == 0, status.operation == nil {
                Text(loc("Up to date")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.green.asText)
            } else {
                HStack(spacing: 4) {
                    if let operation = status.operation {
                        badge(operation.title)
                    }
                    if status.conflicted > 0 {
                        badge("⚠ \(status.conflicted)")
                    }
                    if status.changed > 0 {
                        badge("±\(status.changed)")
                    }
                    if status.ahead > 0 {
                        badge("↑\(status.ahead)")
                    }
                    if status.behind > 0 {
                        badge("↓\(status.behind)")
                    }
                }
            }
        }
    }

    private func badge(_ text: String) -> some View {
        Text.arrows(text)
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(.white.opacity(0.12), in: Capsule())
    }

    /// Bare glyphs under the badges, as the design draws them on a hovered row.
    private func rowActions(_ repository: GitRepository) -> some View {
        HStack(spacing: 10) {
            glyphButton(.gitTerminal, help: loc("Open in Terminal")) {
                openInTerminal(repository.path)
            }
            glyphButton(.gitFolder, help: loc("Reveal in Finder")) {
                actions.openURL(URL(filePath: repository.path))
            }
            if repository.isManual {
                Button {
                    setManual(GitRepositoryList.removing(repository.path, from: manual))
                } label: {
                    Image(systemName: "minus.circle").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(loc("Remove from List"))
            }
        }
        .padding(.trailing, 8)
    }

    private func glyphButton(_ kind: PanelGlyph.Kind, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            PanelGlyph(kind: kind, box: 14).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func problem(_ repository: GitRepository) -> some View {
        VStack(spacing: 8) {
            switch repository.problem {
            case .needsPermission:
                PanelMessage(
                    symbol: "lock",
                    title: loc("\(repository.name) needs access"),
                    detail: loc("macOS protects this folder. Allow GlassWork in System Settings to read it."),
                    tint: Palette.orange
                )
                problemButtons(repository) {
                    Button(loc("Open Privacy Settings…")) { Self.privacySettings.map(actions.openURL) }
                }
            case .missing:
                PanelMessage(
                    symbol: "exclamationmark.triangle",
                    title: loc("\(repository.name) is no longer a repository"),
                    detail: loc("\(repository.path) has no .git folder. It was moved or deleted."),
                    tint: Palette.red
                )
                problemButtons(repository) {
                    Button(loc("Locate…")) { locate(repository) }
                }
            default:
                PanelMessage(
                    symbol: "exclamationmark.triangle",
                    title: loc("Can't read \(repository.name)"),
                    tint: Palette.orange
                )
                problemButtons(repository) { EmptyView() }
            }
        }
    }

    private func problemButtons(_ repository: GitRepository, @ViewBuilder extra: () -> some View) -> some View {
        HStack {
            if repository.isManual {
                Button(loc("Remove from List")) { setManual(GitRepositoryList.removing(repository.path, from: manual)) }
            }
            extra()
        }
        .controlSize(.small)
        .frame(maxWidth: .infinity)
    }

    private func openInTerminal(_ path: String) {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            return
        }
        NSWorkspace.shared.open(
            [URL(filePath: path)],
            withApplicationAt: terminal,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    private func addFolder() {
        chooseFolder { path in
            if !manual.contains(path) {
                setManual(manual + [path])
            }
        }
    }

    private func locate(_ repository: GitRepository) {
        chooseFolder { path in
            setManual(manual.map { $0 == repository.path ? path : $0 })
        }
    }

    private func chooseFolder(_ onChoose: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        NSApp.activate()
        panel.begin { response in
            if response == .OK, let url = panel.url {
                onChoose(GitDiscovery.plainPath(url))
            }
        }
    }

    private func setManual(_ paths: [String]) {
        actions.setOption(.git, DeveloperOptions.Key.repositories, DeveloperOptions.encode(paths))
    }
}
