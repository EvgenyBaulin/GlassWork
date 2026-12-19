import Foundation
@testable import GlassWorkCore
import Testing

/// macOS 27's own menu bar items, as its MenuBarAgent process lists them, and the count of hidden items.
struct HiddenBarSystemItemsTests {
    private func entry(
        _ pid: Int32,
        _ index: Int,
        _ title: String?,
        x: Double,
        width: Double = 24,
        bundle: String? = "com.example.app",
        identifier: String? = nil,
        status: String? = nil
    ) -> MenuBarEntry {
        var entry = MenuBarEntry(pid: pid, index: index, appName: "App \(pid)", title: title, minX: x, width: width)
        entry.height = 24
        entry.bundleID = bundle
        entry.identifier = identifier
        entry.status = status
        return entry
    }

    // MARK: Names

    @Test func anItemIsNamedByWhatItSaysFirst() {
        #expect(MenuBarEntry.label(title: " ", description: "Clock", help: nil, identifier: nil) == "Clock")
        #expect(MenuBarEntry.label(title: nil, description: nil, help: "Tip", identifier: nil) == "Tip")
    }

    /// An item of macOS's that says nothing is named after its identifier.
    @Test func aSilentSystemItemIsNamedByItsIdentifier() {
        let name = { MenuBarEntry.label(title: nil, description: nil, help: nil, identifier: $0) }
        #expect(name("com.apple.menuextra.controlcenter") == "Control Center")
        #expect(name("com.apple.menuextra.wifi") == "Wi-Fi")
        #expect(name("com.apple.menuextra.nowplaying") == "Now Playing")
        #expect(name("com.apple.menuextra.battery") == "Battery")
        #expect(name("com.apple.menuextra.somethingnew") == "Somethingnew")
        #expect(name("com.example.item") == nil)
        #expect(name(nil) == nil)
    }

    @Test func theMenuBarProcessIsCalledMacOS() {
        #expect(MenuBarEntry.appName("MenuBarAgent", bundleID: "com.apple.MenuBarAgent") == "macOS")
        #expect(MenuBarEntry.appName("Telegram", bundleID: "ru.keepcoder.Telegram") == "Telegram")
    }

    @Test func statusJoinsWhatTheItemSays() {
        #expect(MenuBarEntry.status([" ", "Battery", nil, "60%"]) == "Battery\n60%")
        #expect(MenuBarEntry.status([nil, " "]) == nil)
    }

    // MARK: What can move

    @Test func theClockControlCenterAndLiveActivitiesStay() {
        let agent = "com.apple.MenuBarAgent"
        let clock = entry(1, 1, "Clock", x: 1880, bundle: agent, identifier: "com.apple.menuextra.clock")
        let centre = entry(
            1,
            0,
            "Control Center",
            x: 1842,
            bundle: agent,
            identifier: "com.apple.menuextra.controlcenter"
        )
        let activity = entry(
            1, 2, "System & App Protection Override", x: 1165, bundle: agent,
            identifier: "live-activity-pill-com.apple.accessibility.AXVisualSupportAgent"
        )
        let input = entry(2, 0, "U.S.", x: 1789, bundle: "com.apple.TextInputMenuAgent")
        #expect(!HiddenBarItems.isMovable(clock))
        #expect(!HiddenBarItems.isMovable(centre))
        #expect(!HiddenBarItems.isMovable(activity))
        #expect(HiddenBarItems.isMovable(input))
    }

    @Test func theMenuBarsOwnMarkIsNotListed() {
        let agent = "com.apple.MenuBarAgent"
        let marks = [
            entry(1, 0, nil, x: 900, bundle: agent, identifier: "menu-bar-overflow-indicator"),
            entry(1, 1, "Show Hidden Menu Bar Items", x: 900, bundle: agent),
            entry(1, 2, "Hide Hidden Menu Bar Items", x: 900, bundle: agent),
        ]
        let items = HiddenBarItems.items(
            marks + [entry(1, 3, "Clock", x: 1880, bundle: agent, identifier: "com.apple.menuextra.clock")],
            separatorMaxX: 1000,
            alwaysHiddenMaxX: nil,
            ownPID: 99
        )
        #expect(items.map(\.name) == ["Clock"])
    }

    // MARK: Count

    @Test func theCountTakesHiddenAndLeftOutItems() {
        let entries = [
            entry(1, 0, "Shown", x: 1200),
            entry(2, 0, "Hidden", x: 900),
            entry(3, 0, "Left out", x: -.infinity, width: 0),
            entry(4, 0, "Always", x: 600),
        ]
        let items = HiddenBarItems.items(entries, separatorMaxX: 1000, alwaysHiddenMaxX: 700, ownPID: 99)
        #expect(HiddenBarItems.hiddenCount(items) == 3)
        #expect(HiddenBarItems.hiddenCount([]) == 0)
    }

    @Test func theCountIsDrawnOnlyWhileCollapsed() {
        #expect(HiddenBarMark.count(3, isCollapsed: true) == "+3")
        #expect(HiddenBarMark.count(3, isCollapsed: false) == nil)
        #expect(HiddenBarMark.count(0, isCollapsed: true) == nil)
        #expect(HiddenBarMark.count(nil, isCollapsed: true) == nil)
        #expect(HiddenBarMark.count(250, isCollapsed: true) == "+99")
    }

    // MARK: Status

    /// Keyed so that a title that changes is still the same item; this app's own items are left out.
    @Test func statusIsKeptForOtherAppsHiddenItems() {
        let entries = [
            entry(1, 0, "Shown", x: 1200, status: "Shown"),
            entry(2, 0, "3 new", x: 900, bundle: "com.example.mail", status: "3 new"),
            entry(
                3,
                1,
                "Wi-Fi",
                x: 850,
                bundle: "com.apple.x",
                identifier: "com.apple.menuextra.wifi",
                status: "Wi-Fi"
            ),
            entry(99, 0, "CPU", x: 800, bundle: "own", status: "CPU"),
            entry(4, 0, nil, x: 750, bundle: "com.example.quiet"),
        ]
        let items = HiddenBarItems.items(entries, separatorMaxX: 1000, alwaysHiddenMaxX: nil, ownPID: 99)
        #expect(HiddenBarItems.hiddenStatus(items) == [
            "com.example.mail|0": "3 new",
            "com.apple.x|com.apple.menuextra.wifi": "Wi-Fi",
        ])
    }
}
