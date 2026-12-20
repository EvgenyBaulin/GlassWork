import Foundation
@testable import GlassWorkCore
import Testing

struct DockFileSelectionTests {
    private let order = ["/a", "/b", "/c", "/d", "/e"]

    @Test func aPlainClickOpensAndSelectsNothing() {
        var selection = DockFileSelection()
        let opens = selection.click("/b", command: false, shift: false, order: order)
        #expect(opens)
        #expect(selection.selected.isEmpty)
    }

    @Test func commandClickTogglesOneFile() {
        var selection = DockFileSelection()
        _ = selection.click("/b", command: true, shift: false, order: order)
        _ = selection.click("/d", command: true, shift: false, order: order)
        #expect(selection.selected == ["/b", "/d"])
        _ = selection.click("/b", command: true, shift: false, order: order)
        #expect(selection.selected == ["/d"])
    }

    @Test func shiftClickExtendsFromTheLastClick() {
        var selection = DockFileSelection()
        _ = selection.click("/b", command: true, shift: false, order: order)
        _ = selection.click("/d", command: false, shift: true, order: order)
        #expect(selection.selected == ["/b", "/c", "/d"])
    }

    @Test func draggingASelectedFileTakesTheWholeSelectionInOrder() {
        var selection = DockFileSelection(selected: ["/d", "/b"])
        let grabbed = selection.grab("/d", order: order)
        #expect(grabbed == ["/b", "/d"])
    }

    @Test func draggingAnUnselectedFileTakesItAlone() {
        var selection = DockFileSelection(selected: ["/d", "/b"])
        let grabbed = selection.grab("/a", order: order)
        #expect(grabbed == ["/a"])
        #expect(selection.selected == ["/a"])
    }

    @Test func filesThatLeftTheStackLeaveTheSelection() {
        var selection = DockFileSelection(selected: ["/a", "/z"])
        selection.keep(only: order)
        #expect(selection.selected == ["/a"])
    }
}

struct DockFileDropTests {
    private typealias Drop = DockFileDrop

    @Test(arguments: [
        (true, false, false, DockFileOperation.move),
        (false, false, false, .copy),
        (true, true, false, .copy),
        (false, false, true, .move),
        (true, true, true, .move),
        (false, true, false, .copy),
    ])
    func decisionTable(sameVolume: Bool, option: Bool, command: Bool, expected: DockFileOperation) {
        #expect(Drop.operation(sameVolume: sameVolume, option: option, command: command) == expected)
    }

    @Test func aFreeNameStays() {
        #expect(Drop.uniqueName("a.txt") { _ in false } == "a.txt")
    }

    @Test func aTakenNameGetsCopyThenNumbers() {
        var taken: Set = ["report.pdf"]
        #expect(Drop.uniqueName("report.pdf") { taken.contains($0) } == "report copy.pdf")
        taken.insert("report copy.pdf")
        #expect(Drop.uniqueName("report.pdf") { taken.contains($0) } == "report copy 2.pdf")
        #expect(Drop.uniqueName("Makefile") { $0 == "Makefile" } == "Makefile copy")
    }

    @Test func aFolderCannotGoIntoItself() {
        #expect(Drop.isInside("/a/b", of: "/a"))
        #expect(Drop.isInside("/a", of: "/a"))
        #expect(!Drop.isInside("/ab", of: "/a"))
    }
}

struct DockBarDropTests {
    private let centers = [28.0, 92, 156, 220]

    @Test func betweenTilesIsAGap() {
        #expect(DockBarDrop.target(pointer: 60, centers: centers, size: 56) == .gap(1))
        #expect(DockBarDrop.target(pointer: 0, centers: centers, size: 56) == .gap(0))
        #expect(DockBarDrop.target(pointer: 400, centers: centers, size: 56) == .gap(4))
    }

    @Test func theMiddleOfATileIsOntoIt() {
        #expect(DockBarDrop.target(pointer: 94, centers: centers, size: 56) == .onto(1, after: true))
        #expect(DockBarDrop.target(pointer: 90, centers: centers, size: 56) == .onto(1, after: false))
    }

    @Test func theEdgeOfATileIsStillAGap() {
        #expect(DockBarDrop.target(pointer: 76, centers: centers, size: 56) == .gap(1))
    }

    @Test func removalNeedsDistanceFromTheBar() {
        let bar = CGRect(x: 100, y: 0, width: 400, height: 70)
        #expect(!DockBarDrop.isOutside(CGPoint(x: 300, y: 100), bar: bar))
        #expect(DockBarDrop.isOutside(CGPoint(x: 300, y: 300), bar: bar))
        #expect(DockBarDrop.isOutside(CGPoint(x: 10, y: 30), bar: bar))
    }

    @Test func movingATileInFrontOfAnother() {
        let apps = (0 ..< 4).map { DockItem.app(DockApp(path: "/Applications/\($0).app", name: "\($0)")) }
        #expect(DockLayout.moving(apps[3], before: apps[1], in: apps) == [apps[0], apps[3], apps[1], apps[2]])
        #expect(DockLayout.moving(apps[0], before: nil, in: apps) == [apps[1], apps[2], apps[3], apps[0]])
        #expect(DockLayout.moving(apps[1], before: apps[1], in: apps) == apps)
    }
}

struct DockStackOptionsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var files: [DockFile] {
        [
            DockFile(path: "/b.pdf", name: "b.pdf", added: now, modified: now.addingTimeInterval(-50)),
            DockFile(path: "/a.zip", name: "a.zip", added: now.addingTimeInterval(-10), modified: now),
            DockFile(
                path: "/c",
                name: "c",
                added: now.addingTimeInterval(-20),
                isFolder: true,
                created: now.addingTimeInterval(100)
            ),
        ]
    }

    private func names(_ sort: DockStackSort) -> [String] {
        DockFiles.ordered(files, by: sort).map(\.name)
    }

    @Test func everySortOrder() {
        #expect(names(.dateAdded) == ["b.pdf", "a.zip", "c"])
        #expect(names(.name) == ["a.zip", "b.pdf", "c"])
        #expect(names(.dateModified) == ["a.zip", "c", "b.pdf"])
        #expect(names(.dateCreated) == ["c", "b.pdf", "a.zip"])
        #expect(names(.kind) == ["c", "b.pdf", "a.zip"])
    }

    @Test func theNewestFinishedDownloadSkipsFilesStillArriving() {
        let arriving = DockFile(path: "/x", name: "x", added: now.addingTimeInterval(5), isDownloading: true)
        #expect(DockFileDrag.newestFinished(in: files + [arriving])?.name == "b.pdf")
        #expect(DockFileDrag.newestFinished(in: [arriving]) == nil)
    }

    @Test func oldSettingsStillDecode() throws {
        let json = Data("""
        {"items":[{"stack":{"_0":{"path":"/Users/x/Downloads","name":"Downloads","style":"grid","isDownloads":true}}}]}
        """.utf8)
        let settings = try JSONDecoder().decode(DockSettings.self, from: json)
        #expect(settings.dragsNewestDownload)
        let stack = try #require(settings.stacks.first)
        #expect(stack.style == .list)
        #expect(stack.sort == .dateAdded)
        #expect(!stack.showsAsFolder)
    }

    @Test func aChosenGridSurvivesARoundTrip() throws {
        var stack = DockStack.downloads(name: "Downloads")
        stack.style = .grid
        stack.sort = .name
        stack.showsAsFolder = true
        let data = try JSONEncoder().encode(stack)
        let decoded = try JSONDecoder().decode(DockStack.self, from: data)
        #expect(decoded.style == .grid)
        #expect(decoded.sort == .name)
        #expect(decoded.showsAsFolder)
    }
}
