import CoreGraphics
import Foundation
@testable import GlassWorkCore
import Testing

struct HiddenBarItemsTests {
    private func entry(
        _ pid: Int32,
        _ index: Int,
        _ title: String,
        x: Double,
        width: Double = 24,
        bundle: String? = "com.example.app",
        identifier: String? = nil
    ) -> MenuBarEntry {
        var entry = MenuBarEntry(pid: pid, index: index, appName: "App \(pid)", title: title, minX: x, width: width)
        entry.minY = 0
        entry.height = 24
        entry.bundleID = bundle
        entry.identifier = identifier
        return entry
    }

    @Test func itemsFallIntoSectionsLeftToRight() {
        let entries = [
            entry(1, 0, "Visible", x: 1200),
            entry(2, 0, "Hidden right", x: 1100),
            entry(3, 0, "Hidden left", x: 1000),
            entry(4, 0, "Always", x: 700),
        ]
        let items = HiddenBarItems.items(entries, separatorMaxX: 1180, alwaysHiddenMaxX: 900, ownPID: 99)
        #expect(items.map(\.name) == ["Visible", "Hidden left", "Hidden right", "Always"])
        #expect(items.map(\.section) == [.visible, .hidden, .hidden, .alwaysHidden])
    }

    @Test func itemsTheMenuBarLeftOutAreHiddenAndKeepTheirOrder() {
        let entries = [
            entry(5, 0, "Gone B", x: -.infinity, width: 0),
            entry(1, 0, "Shown", x: 1200),
            entry(6, 0, "Gone A", x: -.infinity, width: 0),
            entry(2, 0, "On screen", x: 1100),
        ]
        let items = HiddenBarItems.items(entries, separatorMaxX: 1180, alwaysHiddenMaxX: nil, ownPID: 99)
        #expect(items.map(\.name) == ["Shown", "On screen", "Gone B", "Gone A"])
        #expect(HiddenBarItems.needsSurvey(items))
        #expect(!HiddenBarItems.needsSurvey(Array(items.prefix(2))))
    }

    @Test func ownersAndFixedItems() {
        #expect(HiddenBarItems.owner(bundleID: "com.apple.controlcenter", isOwn: false) == .macOS)
        #expect(HiddenBarItems.owner(bundleID: "com.tinyspeck.slackmacgap", isOwn: false) == .app)
        #expect(HiddenBarItems.owner(bundleID: "com.apple.controlcenter", isOwn: true) == .glassWork)
        let clock = entry(
            1,
            0,
            "Clock",
            x: 1400,
            bundle: "com.apple.controlcenter",
            identifier: "com.apple.menuextra.clock"
        )
        let wifi = entry(
            1,
            1,
            "Wi-Fi",
            x: 1300,
            bundle: "com.apple.controlcenter",
            identifier: "com.apple.menuextra.wifi"
        )
        #expect(!HiddenBarItems.isMovable(clock))
        #expect(HiddenBarItems.isMovable(wifi))
    }

    @Test func theSystemOverflowMarkIsNotListed() {
        let mark = entry(7, 0, "Show Hidden Items", x: 600, bundle: "com.apple.MenuBarAgent")
        let other = entry(7, 1, "Something", x: 650, bundle: "com.apple.MenuBarAgent")
        let items = HiddenBarItems.items([mark, other], separatorMaxX: 1000, alwaysHiddenMaxX: nil, ownPID: 99)
        #expect(items.map(\.name) == ["Something"])
    }

    @Test func picturesAreTakenOnlyForNewHiddenItems() {
        let items = HiddenBarItems.items(
            [entry(1, 0, "Shown", x: 1200), entry(2, 0, "Kept", x: 1000), entry(3, 0, "New", x: 1050)],
            separatorMaxX: 1180,
            alwaysHiddenMaxX: nil,
            ownPID: 99
        )
        let kept = Set(items.filter { $0.name == "Kept" }.map(\.pictureKey))
        #expect(HiddenBarItems.missingPictures(items, kept: kept).map(\.name) == ["New"])
    }

    @Test func everythingIsHiddenWhenNoMovableItemIsShown() {
        let clock = entry(
            1,
            0,
            "Clock",
            x: 1400,
            bundle: "com.apple.controlcenter",
            identifier: "com.apple.menuextra.clock"
        )
        let hidden = entry(2, 0, "Hidden", x: 1000)
        let shown = entry(3, 0, "Shown", x: 1250)
        let few = HiddenBarItems.items([clock, hidden], separatorMaxX: 1180, alwaysHiddenMaxX: nil, ownPID: 99)
        #expect(HiddenBarItems.isEverythingHidden(few))
        let more = HiddenBarItems.items([clock, hidden, shown], separatorMaxX: 1180, alwaysHiddenMaxX: nil, ownPID: 99)
        #expect(!HiddenBarItems.isEverythingHidden(more))
    }

    @Test func dropPointsLandOnEachSideOfTheSeparators() {
        let separator = CGRect(x: 1180, y: 0, width: 16, height: 24)
        let always = CGRect(x: 900, y: 0, width: 16, height: 24)
        #expect(HiddenBarMove.dropPoint(to: .visible, separator: separator, alwaysHidden: always)
            == CGPoint(x: 1198, y: 12))
        #expect(HiddenBarMove.dropPoint(to: .hidden, separator: separator, alwaysHidden: always)
            == CGPoint(x: 1182, y: 12))
        #expect(HiddenBarMove.dropPoint(to: .alwaysHidden, separator: separator, alwaysHidden: always)
            == CGPoint(x: 902, y: 12))
        #expect(HiddenBarMove.dropPoint(to: .alwaysHidden, separator: separator, alwaysHidden: nil) == nil)
        #expect(HiddenBarMove.separatorGrip(separator) == CGPoint(x: 1188, y: 12))
        #expect(HiddenBarMove.besideHub(CGRect(x: 1278, y: 0, width: 28, height: 24)) == CGPoint(x: 1280, y: 12))
    }

    @Test func aDragArrivesInEvenSteps() {
        let path = HiddenBarMove.path(from: CGPoint(x: 0, y: 12), to: CGPoint(x: 100, y: 12), steps: 4)
        #expect(path.map(\.x) == [25, 50, 75, 100])
        #expect(HiddenBarMove.path(from: .zero, to: CGPoint(x: 10, y: 0), steps: 0) == [CGPoint(x: 10, y: 0)])
    }

    @Test func aMoveIsCheckedAgainstTheBarReadAgain() {
        let before = HiddenBarItems.items(
            [entry(2, 0, "Slack", x: 1000)], separatorMaxX: 1180, alwaysHiddenMaxX: nil, ownPID: 99
        )
        // Read again after the move: the same item, now with another index among its app's items.
        let after = HiddenBarItems.items(
            [entry(2, 1, "Slack", x: 1210)], separatorMaxX: 1180, alwaysHiddenMaxX: nil, ownPID: 99
        )
        #expect(HiddenBarMove.didLand(before[0], in: .visible, now: after))
        #expect(!HiddenBarMove.didLand(before[0], in: .visible, now: before))
    }

    @Test func anItemWithAnIdentifierStaysTheSameWhenItsTitleChanges() {
        func item(_ entry: MenuBarEntry) -> HiddenBarItem {
            HiddenBarItem(entry: entry, section: .hidden, owner: .app, isMovable: true)
        }
        let before = item(entry(4, 0, "80%", x: 1000, identifier: "battery"))
        #expect(before.isSameItem(as: item(entry(4, 2, "79%", x: 1000, identifier: "battery"))))
        #expect(!before.isSameItem(as: item(entry(4, 0, "80%", x: 1000, identifier: "other"))))
        #expect(!before.isSameItem(as: item(entry(5, 0, "80%", x: 1000, identifier: "battery"))))
        let untitled = item(entry(4, 1, "", x: 1000))
        #expect(item(entry(4, 0, "A", x: 1000)).isSameItem(as: item(entry(4, 3, "A", x: 900))))
        #expect(!untitled.isSameItem(as: item(entry(4, 1, "B", x: 900))))
    }

    @Test func dropsInsideTheBar() {
        let rows: [MenuBarSection: ClosedRange<Double>] = [.hidden: 0 ... 36, .alwaysHidden: 37 ... 72]
        #expect(HiddenBarDragTarget.target(from: .hidden, dropY: -4, rows: rows) == .visible)
        #expect(HiddenBarDragTarget.target(from: .hidden, dropY: 50, rows: rows) == .alwaysHidden)
        #expect(HiddenBarDragTarget.target(from: .alwaysHidden, dropY: 10, rows: rows) == .hidden)
        #expect(HiddenBarDragTarget.target(from: .hidden, dropY: 10, rows: rows) == nil)
        #expect(HiddenBarDragTarget.target(from: .hidden, dropY: 200, rows: rows) == nil)
    }

    @Test func aFullReadingIsReusedWhileTheSameItemsAreShown() {
        let full = HiddenBarItems.items(
            [entry(1, 0, "Shown", x: 1200), entry(2, 0, "Hidden", x: 1000), entry(3, 0, "Always", x: 600)],
            separatorMaxX: 1180,
            alwaysHiddenMaxX: 900,
            ownPID: 99
        )
        // Collapsed: the hidden items have no place, and the always-hidden separator is out of sight.
        let collapsed = HiddenBarItems.items(
            [
                entry(1, 0, "Shown", x: 1200),
                entry(3, 0, "Always", x: -.infinity, width: 0),
                entry(2, 0, "Hidden", x: -.infinity, width: 0),
            ],
            separatorMaxX: 1180,
            alwaysHiddenMaxX: nil,
            ownPID: 99
        )
        let reused = HiddenBarItems.reuse(full, for: collapsed)
        #expect(reused?.map(\.name) == ["Shown", "Hidden", "Always"])
        #expect(reused?.map(\.section) == [.visible, .hidden, .alwaysHidden])
        #expect(reused?.last?.entry.isOnScreen == false)
        // Another item came into view: the old reading no longer holds.
        let moved = HiddenBarItems.items(
            [
                entry(1, 0, "Shown", x: 1200),
                entry(2, 0, "Hidden", x: 1250),
                entry(3, 0, "Always", x: -.infinity, width: 0),
            ],
            separatorMaxX: 1180,
            alwaysHiddenMaxX: nil,
            ownPID: 99
        )
        #expect(HiddenBarItems.reuse(full, for: moved) == nil)
        #expect(HiddenBarItems.reuse(full, for: Array(collapsed.prefix(2))) == nil)
    }

    @Test func theMachineCollapsesAtOnce() {
        var settings = HidingSettings()
        settings.isEnabled = true
        var machine = HiddenBarMachine()
        machine.configure(settings)
        machine.toggle(option: false, now: Date(timeIntervalSince1970: 0))
        #expect(!machine.isCollapsed)
        machine.collapse()
        #expect(machine.isCollapsed)
        #expect(machine.nextDeadline == nil)
    }

    @Test func hidingIsOffForNewInstallsAndOlderSettingsWithoutTheKey() throws {
        #expect(!HidingSettings().isEnabled)
        #expect(!AppSettings().hiding.isEnabled)
        let old = try JSONDecoder().decode(HidingSettings.self, from: Data(#"{"autoHideSeconds": 5}"#.utf8))
        #expect(!old.isEnabled)
    }
}
