import AppKit
import GlassWorkCore
import SwiftUI

struct UpdateRow: View {
    let update: AvailableUpdate
    let state: UpdateRunState?
    let disabled: Bool
    let output: String?
    let run: () -> Void
    let remove: () -> Void
    let cancel: () -> Void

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
                if case .queued = state {
                    Button(action: remove) { Image(systemName: "xmark") }
                        .controlSize(.small)
                        .accessibilityLabel(loc("Remove from queue"))
                        .help(loc("Remove from queue"))
                } else if state == .running {
                    ProgressView().controlSize(.small).accessibilityLabel(loc("Updating…"))
                    if update.action.isBackgroundCommand {
                        Button(action: cancel) { Image(systemName: "xmark") }
                            .controlSize(.small)
                            .accessibilityLabel(loc("Cancel update"))
                            .help(loc("Cancel update"))
                    }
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
        if case .failed = state { return loc("Retry") }
        if state == .cancelled { return loc("Retry") }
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
        case let .queued(position): Text(UpdatesText.queued(position))
        case .running: Text(output ?? loc("Updating…")).lineLimit(1).truncationMode(.middle)
        case .cancelled: Text(loc("Update cancelled"))
        case .opened: Text(loc("Opened"))
        case .terminalOpened: Text(loc("Opened in Terminal — finish the update there"))
        case let .succeeded(output):
            Label(loc("Updated"), systemImage: "checkmark.circle").foregroundStyle(Palette.green.asText)
            outputDisclosure(output)
        case let .failed(output):
            Label(loc("Update failed"), systemImage: "exclamationmark.circle").foregroundStyle(Palette.orange.asText)
            Text(String(output.split(whereSeparator: \.isNewline).last?.suffix(160) ?? ""))
                .lineLimit(2)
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
