import Foundation
@testable import GlassWorkCore
import Testing

struct DockRunningSectionTests {
    private let safari = DockApp(path: "/Applications/Safari.app", name: "Safari")
    private let mail = DockApp(path: "/Applications/Mail.app", name: "Mail")
    private let notes = DockApp(path: "/Applications/Notes.app", name: "Notes")
    private let maps = DockApp(path: "/Applications/Maps.app", name: "Maps")
    private let helper = DockApp(path: "/Applications/Helper.app", name: "Helper")
    private let downloads = DockStack(path: "/made/up/Downloads", name: "Downloads")

    private func info(_ app: DockApp, at seconds: Double? = nil, regular: Bool = true, id: String? = nil)
        -> DockRunningInfo
    {
        DockRunningInfo(
            app: app,
            bundleID: id,
            isRegular: regular,
            launchDate: seconds.map { Date(timeIntervalSince1970: $0) }
        )
    }

    // MARK: Which apps show

    @Test func appsShowInLaunchOrderWhateverTheSystemListsFirst() {
        let shown = DockRunningSection.visible(
            [info(notes, at: 30), info(mail, at: 10), info(maps, at: 20)],
            pinned: []
        )

        #expect(shown == [mail, maps, notes])
    }

    @Test func anAppWithoutALaunchDateGoesLastInTheListedOrder() {
        let shown = DockRunningSection.visible(
            [info(notes), info(mail, at: 10), info(maps)],
            pinned: []
        )

        #expect(shown == [mail, notes, maps])
    }

    @Test func agentsAndBackgroundHelpersAreLeftOut() {
        let shown = DockRunningSection.visible([info(helper, regular: false), info(mail, at: 1)], pinned: [])

        #expect(shown == [mail])
    }

    @Test func pinnedAppsAreLeftOutByPathAndByBundleIdentifier() {
        let shown = DockRunningSection.visible(
            [info(safari, at: 1), info(mail, at: 2, id: "com.apple.mail"), info(notes, at: 3)],
            pinned: [safari],
            pinnedBundleIDs: ["com.apple.mail"]
        )

        #expect(shown == [notes])
    }

    @Test func finderNeverShowsHere() {
        let shown = DockRunningSection.visible([info(.finder, at: 1), info(mail, at: 2)], pinned: [])

        #expect(shown == [mail])
    }

    @Test func theSameAppTwiceShowsOnce() {
        let shown = DockRunningSection.visible([info(mail, at: 1), info(mail, at: 2)], pinned: [])

        #expect(shown == [mail])
    }

    @Test func recentsThatAreRunningAreLeftOutOfRecents() {
        #expect(DockRunningSection.without([mail, notes], shown: [mail]) == [notes])
    }

    // MARK: Where they stand

    @Test func runningAppsStandBetweenThePinnedAppsAndTheWidgets() {
        let arrangement = DockArrangement(
            items: [.app(safari), .widget(.stopwatch), .stack(downloads)],
            iconSize: 48,
            length: .infinity,
            showsTrash: true,
            running: [mail, notes]
        )

        #expect(arrangement.slots.map(\.id) == [
            DockSlot.item(.app(safari)).id,
            DockSlot.running(mail).id,
            DockSlot.running(notes).id,
            DockSlot.item(.widget(.stopwatch)).id,
            DockSlot.item(.stack(downloads)).id,
            DockSlot.trash.id,
        ])
        #expect(arrangement.dividers == [0, 2, 3])
    }

    @Test func withNoRunningAppsTheBarIsAsItWas() {
        let items: [DockItem] = [.app(safari), .widget(.stopwatch)]
        let plain = DockArrangement(items: items, iconSize: 48, length: .infinity, showsTrash: true)
        let empty = DockArrangement(items: items, iconSize: 48, length: .infinity, showsTrash: true, running: [])

        #expect(plain == empty)
        #expect(plain.dividers == [0, 1])
        #expect(!plain.slots.contains { if case .running = $0 { true } else { false } })
    }

    @Test func runningAppsTakeRoomWhenIconsHaveToShrink() {
        let roomy = DockArrangement(items: [.app(safari)], iconSize: 48, length: .infinity, running: [mail])
        let tight = DockArrangement(items: [.app(safari)], iconSize: 48, length: 100, running: [mail, notes, maps])

        #expect(roomy.iconSize == 48)
        #expect(tight.iconSize < 48)
    }

    @MainActor
    @Test func liveStateShowsRunningAppsOnlyWhenSwitchedOnAndNeverPinnedOnes() {
        var settings = DockSettings()
        settings.items = [.app(safari)]
        let state = DockLiveState(settings: settings)
        state.runningApps = [safari, mail]

        #expect(state.arrangement.slots.contains(.running(mail)))
        #expect(!state.arrangement.slots.contains(.running(safari)))

        settings.showsRunningApps = false
        state.settings = settings
        #expect(state.shownRunningApps.isEmpty)
    }

    @MainActor
    @Test func aRunningRecentIsShownOnceInTheRunningSection() {
        var settings = DockSettings()
        settings.items = [.app(safari)]
        settings.showsRecents = true
        let state = DockLiveState(settings: settings)
        state.runningApps = [mail]
        state.recentApps = [mail, notes]

        let slots = state.arrangement.slots
        #expect(slots.contains(.running(mail)))
        #expect(!slots.contains(.recent(mail)))
        #expect(slots.contains(.recent(notes)))
    }

    // MARK: Keeping and unpinning

    @Test func keepingAnAppPinsItAfterTheLastAppAndBeforeTheWidgets() {
        let items: [DockItem] = [.app(.finder), .app(safari), .widget(.stopwatch)]

        let result = DockLayout.pinning(mail, in: items)

        #expect(result == [.app(.finder), .app(safari), .app(mail), .widget(.stopwatch)])
    }

    @Test func keepingAnAppTwiceOrAnAppInAFolderChangesNothing() {
        let folder = AppFolder(name: "Work", apps: [mail, notes])
        let items: [DockItem] = [.app(.finder), .app(safari), .folder(folder)]

        #expect(DockLayout.pinning(safari, in: items) == items)
        #expect(DockLayout.pinning(mail, in: items) == items)
        #expect(DockLayout.pinning(.finder, in: items) == items)
    }

    @Test func aPinnedAppMovesOutOfTheRunningSectionAndBackWhenUnpinned() {
        var items: [DockItem] = [.app(.finder)]
        let running = [info(mail, at: 1)]

        #expect(DockRunningSection.visible(running, pinned: DockSettings.apps(of: items)) == [mail])
        items = DockLayout.pinning(mail, in: items)
        #expect(DockRunningSection.visible(running, pinned: DockSettings.apps(of: items)).isEmpty)
        items = DockLayout.removing(.app(mail), from: items)
        #expect(DockRunningSection.visible(running, pinned: DockSettings.apps(of: items)) == [mail])
    }

    // MARK: Clicks

    @Test func clickRouterFollowsTheModifiers() {
        let none = DockClickModifiers()
        let command = DockClickModifiers.command
        let option = DockClickModifiers.option
        let both: DockClickModifiers = [.option, .command]
        // Keys held, then what a click on an app that is not in front does, and on the one in front.
        let table: [(DockClickModifiers, [DockClickAction])] = [
            (none, [.open, .open]),
            (command, [.showInFinder, .showInFinder]),
            (option, [.openHidingFront, .hide]),
            (both, [.hideOthers, .hideOthers]),
        ]
        for (modifiers, expected) in table {
            let actual = [false, true].map { DockClickAction.route(modifiers: modifiers, isFrontmost: $0) }
            #expect(actual == expected)
        }
    }

    // MARK: Settings

    @Test func settingsWrittenBeforeTheSectionExistedKeepLoadingWithItOn() throws {
        let old = Data(#"{"isEnabled": true, "showsRecents": true, "iconSize": 40}"#.utf8)

        let settings = try JSONDecoder().decode(DockSettings.self, from: old)

        #expect(settings.showsRunningApps)
        #expect(settings.showsCloseButton)
        #expect(settings.showsRecents)
        #expect(settings.iconSize == 40)
    }

    @Test func theTwoNewSettingsSurviveARoundTrip() throws {
        var settings = DockSettings()
        settings.showsRunningApps = false
        settings.showsCloseButton = false

        let data = try JSONEncoder().encode(settings)
        let back = try JSONDecoder().decode(DockSettings.self, from: data)

        #expect(!back.showsRunningApps)
        #expect(!back.showsCloseButton)
    }
}

private extension DockSettings {
    static func apps(of items: [DockItem]) -> [DockApp] {
        var settings = DockSettings()
        settings.items = items
        return settings.apps
    }
}
