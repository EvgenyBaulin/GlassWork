import CoreGraphics
import Foundation
@testable import GlassWorkCore
import Testing

struct DockFileTransferRunTests {
    private let manager = FileManager.default

    /// A source and a destination folder that are removed after the body.
    private func withFolders(_ body: (URL, URL) throws -> Void) throws {
        let root = manager.temporaryDirectory.appending(path: "gw-drop-\(UUID().uuidString)")
        let source = root.appending(path: "source", directoryHint: .isDirectory)
        let target = root.appending(path: "target", directoryHint: .isDirectory)
        try manager.createDirectory(at: source, withIntermediateDirectories: true)
        try manager.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        try body(source, target)
    }

    private func file(_ name: String, in folder: URL, text: String = "new") throws -> URL {
        let url = folder.appending(path: name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func text(_ name: String, in folder: URL) -> String? {
        try? String(contentsOf: folder.appending(path: name), encoding: .utf8)
    }

    @Test func filesMoveWithinAVolumeAndNeverReplaceOthers() throws {
        try withFolders { source, target in
            _ = try file("a.txt", in: target, text: "old")
            let dropped = try file("a.txt", in: source)
            #expect(DockFileDrop.transfer([dropped], into: target, option: false, command: false).isEmpty)
            #expect(text("a.txt", in: target) == "old")
            #expect(text("a copy.txt", in: target) == "new")
            #expect(text("a.txt", in: source) == nil)
        }
    }

    @Test func optionCopies() throws {
        try withFolders { source, target in
            let dropped = try file("a.txt", in: source)
            #expect(DockFileDrop.transfer([dropped], into: target, option: true, command: false).isEmpty)
            #expect(text("a.txt", in: source) == "new")
            #expect(text("a.txt", in: target) == "new")
        }
    }

    @Test func failuresAreReturnedAndTheRestStillGo() throws {
        try withFolders { source, target in
            let missing = source.appending(path: "missing.txt")
            let good = try file("good.txt", in: source)
            let failures = DockFileDrop.transfer(
                [missing, target.deletingLastPathComponent(), good], into: target, option: false, command: false
            )
            #expect(failures.map(\.name) == ["missing.txt", target.deletingLastPathComponent().lastPathComponent])
            #expect(failures.last?.reason == .intoItself)
            #expect(text("good.txt", in: target) == "new")
        }
    }

    @Test func aFileAlreadyInTheFolderIsLeftAlone() throws {
        try withFolders { _, target in
            let dropped = try file("a.txt", in: target)
            #expect(DockFileDrop.transfer([dropped], into: target, option: true, command: false).isEmpty)
            #expect(try manager.contentsOfDirectory(atPath: target.path) == ["a.txt"])
        }
    }

    @MainActor
    @Test func aFolderStaysBusyUntilItsLastDropEnds() {
        let state = DockLiveState()
        state.beginTransfer(into: "/a")
        state.beginTransfer(into: "/a")
        state.endTransfer(into: "/a")
        #expect(state.transfers == ["/a": 1])
        state.endTransfer(into: "/a")
        #expect(state.transfers.isEmpty)
    }
}

struct DockDownloadFollowTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func partial(size: Int64 = 1, age: TimeInterval) -> DockFile {
        DockFile(
            path: "/x/a.part", name: "a", size: size, added: now, isDownloading: true,
            modified: now.addingTimeInterval(-age)
        )
    }

    @Test func aLeftoverPartialFileIsNotFollowed() {
        var follow = DockDownloadFollow()
        #expect(follow.delay(after: [partial(age: 600)], at: now) == nil)
        #expect(follow.delay(after: [partial(age: 600)], at: now) == nil)
    }

    @Test func aFinishedFileIsNotFollowed() {
        var follow = DockDownloadFollow()
        #expect(follow.delay(after: [DockFile(path: "/x/a", name: "a", added: now)], at: now) == nil)
    }

    @Test func aQuietDownloadIsReadLessOftenAndThenDropped() {
        var follow = DockDownloadFollow()
        let file = [partial(age: 0)]
        let delays = (0 ..< 5).map { _ in follow.delay(after: file, at: now) }
        #expect(delays == [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(8)])
        #expect(follow.delay(after: file, at: now.addingTimeInterval(121)) == nil)
    }

    @Test func aGrowingFileCountsWhateverItsDate() {
        var follow = DockDownloadFollow()
        #expect(follow.delay(after: [partial(size: 1, age: 600)], at: now) == nil)
        #expect(follow.delay(after: [partial(size: 2, age: 600)], at: now) == .seconds(1))
        #expect(follow.delay(after: [partial(size: 2, age: 600)], at: now) == .seconds(2))
        #expect(follow.delay(after: [partial(size: 3, age: 600)], at: now) == .seconds(1))
        #expect(follow.delay(after: [partial(size: 3, age: 600)], at: now.addingTimeInterval(121)) == nil)
    }

    @Test func aSafariPackageTakesTheSizeAndDateOfWhatIsInside() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: "gw-part-\(UUID().uuidString)")
        let package = folder.appending(path: "film.mp4.download")
        try manager.createDirectory(at: package, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        try Data(repeating: 1, count: 10).write(to: package.appending(path: "film.mp4"))
        try manager.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: package.path)
        let file = try #require(DockFolderReader().read(folder.path(percentEncoded: false)).first)
        #expect(file.size == 10)
        #expect(abs(file.modified.timeIntervalSinceNow) < 60)
    }
}

struct DockPointerNeedTests {
    private let one = [DockRevealDisplay(id: 1, frame: .zero)]

    @Test func oneDisplayWithAnAlwaysVisibleDockNeedsNoMonitor() {
        #expect(!DockAutoHide.needsPointer(autoHides: false, displays: one, separateSpaces: true))
    }

    @Test func autoHideFullScreenAndASecondDisplayNeedIt() {
        let fullScreen = [DockRevealDisplay(id: 1, frame: .zero, isFullScreen: true)]
        let two = one + [DockRevealDisplay(id: 2, frame: .zero)]
        #expect(DockAutoHide.needsPointer(autoHides: true, displays: one, separateSpaces: true))
        #expect(DockAutoHide.needsPointer(autoHides: false, displays: fullScreen, separateSpaces: true))
        #expect(DockAutoHide.needsPointer(autoHides: false, displays: two, separateSpaces: true))
        // Without separate Spaces the Dock stays on the main display.
        #expect(!DockAutoHide.needsPointer(autoHides: false, displays: two, separateSpaces: false))
    }
}

struct DockReviewSmallFixTests {
    @Test func leavingTheSharedActionsCopiesThem() {
        var shared = DockCardOptions()
        shared.opensCardOnClick = true
        shared.timerMinutes = 7
        var own = DockCardOptions()
        own.setUsesSharedSettings(false, shared: shared)
        #expect(!own.usesSharedSettings)
        #expect(own.opensCardOnClick)
        #expect(own.timerMinutes == 7)
        // Setting it again must not overwrite the card's own choice.
        own.timerMinutes = 3
        own.setUsesSharedSettings(false, shared: shared)
        #expect(own.timerMinutes == 3)
    }

    @Test func aHungAppIsAskedAgainOnlyAFewTimes() {
        #expect(DockScanRetry.delay(afterTimeouts: 1) == .seconds(2))
        #expect(DockScanRetry.delay(afterTimeouts: 3) == .seconds(30))
        #expect(DockScanRetry.delay(afterTimeouts: 4) == nil)
    }

    @Test func aRefusedRestartIsTriedOnceMore() {
        let dock = RefusingDock(refusals: 1)
        #expect(DockTakeover(store: dock).restoreRetrying())
        #expect(dock.original == nil)
        let stubborn = RefusingDock(refusals: 2)
        #expect(!DockTakeover(store: stubborn).restoreRetrying())
        #expect(stubborn.original != nil)
    }
}

/// A system Dock that refuses to restart a number of times.
private final class RefusingDock: DockPreferencesStore {
    var original: DockHideSettings? = DockHideSettings(autoHides: false)
    private var refusals: Int

    init(refusals: Int) {
        self.refusals = refusals
    }

    func read() -> DockHideSettings { .hidden }
    func write(_: DockHideSettings) -> Bool { true }
    func setOwner(_: Int32?) {}

    func restart() -> Bool {
        refusals -= 1
        return refusals < 0
    }
}
