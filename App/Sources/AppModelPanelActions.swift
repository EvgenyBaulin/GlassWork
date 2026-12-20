import AppKit
import GlassWorkCore
import GlassWorkUI

extension AppModel {
    /// What the panels may ask the app to do.
    var actions: PanelActions {
        PanelActions(
            openSettings: { [weak self] module in self?.showSettings(module: module) },
            detach: { [weak self] module in self?.panels.detach(module) },
            attach: { [weak self] module in self?.panels.attach(module) },
            openApp: { bundleID in
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
            },
            openURL: { NSWorkspace.shared.open($0) },
            quit: { [weak self] in self?.quit($0, force: $1) },
            showInFinder: { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: $0)]) },
            updateSettings: { [weak self] change in self?.store.update(change) },
            updateState: { [weak self] change in self?.store.update(undoable: false, change) },
            useClipboardEntry: { [weak self] entry, plain in self?.clipboard.use(entry, plainText: plain) },
            isPasteAllowed: { Accessibility.isTrusted },
            openFanCurves: { [weak self] in self?.showFanCurves() },
            moduleOptions: { [weak self] in self?.store.settings.module($0)?.options ?? [:] },
            openMainSection: { [weak self] in self?.showMainWindow($0) }
        )
    }
}
