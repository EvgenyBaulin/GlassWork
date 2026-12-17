import Foundation
@testable import GlassWorkCore
import Testing

struct DockNewFolderTests {
    @Test func insertsAnEmptyFolderAtTheEndWithoutChangingExistingItems() {
        let before: [DockItem] = [.app(.finder), .widget(.battery), .stack(.downloads(name: "Downloads"))]
        var items = before
        let folder = DockLayout.insertNewFolder(named: "New Folder", into: &items)
        #expect(folder.name == "New Folder")
        #expect(folder.apps.isEmpty)
        #expect(items == before + [.folder(folder)])
        let arrangement = DockArrangement(items: items, iconSize: 48, length: 2000, showsTrash: true)
        #expect(arrangement.slots.contains(.item(.folder(folder))))
        #expect(arrangement.slots.last == .trash)
    }

    @Test func repeatedInsertionUsesUniqueNamesAndIdentities() {
        var items: [DockItem] = []
        let first = DockLayout.insertNewFolder(named: "New Folder", into: &items)
        let second = DockLayout.insertNewFolder(named: "New Folder", into: &items)
        let third = DockLayout.insertNewFolder(named: "New Folder", into: &items)
        #expect([first.name, second.name, third.name] == ["New Folder", "New Folder 2", "New Folder 3"])
        #expect(Set([first.id, second.id, third.id]).count == 3)
    }

    @Test func fillsNamingGapsAndHonoursTheLocalizedBase() {
        let items = ["Новая папка", "Новая папка 3", "Other"].map { DockItem.folder(AppFolder(name: $0, apps: [])) }
        #expect(DockLayout.newFolder(named: "Новая папка", in: items).name == "Новая папка 2")
        #expect(DockLayout.newFolder(named: "New Folder", in: items).name == "New Folder")
    }

    @Test func existingNamesAreComparedIgnoringCase() {
        let items: [DockItem] = [.folder(AppFolder(name: "NEW FOLDER", apps: []))]
        #expect(DockLayout.newFolder(named: "New Folder", in: items).name == "New Folder 2")
    }

    @Test func anEmptyFolderSurvivesNormalizationAndPersistence() throws {
        var dock = DockSettings()
        let folder = DockLayout.insertNewFolder(named: "New Folder", into: &dock.items)
        dock.normalize()
        let restored = try JSONDecoder().decode(DockSettings.self, from: JSONEncoder().encode(dock))
        #expect(restored.folders == [folder])
    }
}
