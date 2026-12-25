import Carbon
import GlassWorkCore
import GlassWorkUI
import SwiftUI

struct GlassWorkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // Windows are created on demand. The scene is here for its menus: left alone, ⌘, would open it empty.
        Settings { EmptyView() }
            .commands {
                CommandGroup(after: .appInfo) {
                    Button(loc("Check for Updates…")) { delegate.updates.checkNow() }
                        .disabled(!delegate.updates.canCheck)
                }
                CommandGroup(replacing: .appSettings) {
                    Button(loc("Settings…")) { delegate.showSettings() }.keyboardShortcut(",")
                }
                CommandGroup(replacing: .saveItem) {
                    Button(loc("Close Window")) { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut("w")
                }
                CommandGroup(after: .windowArrangement) {
                    Button("GlassWork") { delegate.showMainWindow() }.keyboardShortcut("0")
                    Button(loc("Open Island")) { delegate.showIsland() }
                        .keyboardShortcut("i", modifiers: [.command, .option])
                        .disabled(!delegate.isIslandEnabled)
                }
                CommandGroup(replacing: .help) {
                    Button(loc("How to Use GlassWork")) { AppHelp.openGuide() }
                    Button(loc("Show Welcome Again")) { delegate.showWelcome() }
                    Button(loc("Report a Problem…")) { AppHelp.reportProblem() }
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let updates = UpdateController()
    private var model: AppModel?
    /// A click on a widget can be what launches the app, and then it arrives before the model exists.
    private var pendingDestination: WidgetDestination?

    func applicationDidFinishLaunching(_: Notification) {
        // Read first: the event is only there during launch.
        let isQuietLaunch = wasOpenedAtLogin
        updates.start()
        model = AppModel(updates: updates)
        model?.registerMemoryPressureHandling()
        if let pendingDestination {
            model?.open(pendingDestination)
        } else if !isQuietLaunch {
            model?.showMainWindowAtLaunch()
        }
        pendingDestination = nil
    }

    /// Logging in should bring back the menu bar, not put a window in front of everything.
    private var wasOpenedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
    }

    func application(_: NSApplication, open urls: [URL]) {
        let store = SnapshotStore()
        let destinations = urls.compactMap { url in
            WidgetLink.destination(from: url, shownIn: store.read(WidgetSnapshot.self, for: WidgetSnapshot.key))
        }
        guard let destination = destinations.last else { return }
        if let model {
            model.open(destination)
        } else {
            pendingDestination = destination
        }
    }

    /// A change is saved a moment after it is made: quitting waits for that save.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        // Where the floating windows are is a setting too.
        model.panels.flushDetached()
        guard model.store.hasUnsavedChanges else { return .terminateNow }
        Task {
            await model.store.flush()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_: Notification) {
        model?.prepareToQuit()
    }

    /// The app lives in the menu bar, so closing the window is not the end of it.
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    /// A click on the Dock icon, or opening the app again from Finder or Spotlight.
    ///
    /// The flag says nothing here: the Dock bar is a window too.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        showMainWindow()
        return false
    }

    func showMainWindow() {
        model?.showMainWindow()
    }

    var isIslandEnabled: Bool { model?.store.settings.island.isEnabled == true }

    func showIsland() {
        model?.showIslandFromKeyboard()
    }

    func showSettings() {
        model?.showSettings()
    }

    func showWelcome() {
        model?.showWelcome()
    }
}
