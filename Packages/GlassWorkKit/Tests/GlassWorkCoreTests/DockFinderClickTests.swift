import Foundation
@testable import GlassWorkCore
import Testing

struct DockFinderClickTests {
    @Test(arguments: ["PfLo", "PfHm", "PfAF", "PfCm", "PfIC", "unknown"])
    func existingWindowsOnlyActivateFinder(target: String) {
        #expect(DockFinderClick.resolve(
            hasWindows: true, newWindowTarget: target, newWindowTargetPath: "file:///Users/example/Projects/"
        ) == .activate)
    }

    @Test func noWindowsOpensTheCustomFolderFromFinderPreferences() {
        #expect(DockFinderClick.resolve(
            hasWindows: false, newWindowTarget: "PfLo", newWindowTargetPath: "file:///Users/example/My%20Projects/"
        ) == .openFolder(URL(fileURLWithPath: "/Users/example/My Projects", isDirectory: true)))
    }

    @Test(arguments: ["PfHm", "PfDe", "PfDo", "PfAF", "PfCm", "PfIC", "unknown"])
    func otherTargetsAreLeftToFindersOwnReopenHandling(target: String) {
        #expect(DockFinderClick.resolve(
            hasWindows: false, newWindowTarget: target, newWindowTargetPath: "file:///stale/custom/path/"
        ) == .reopen)
    }

    @Test func missingPreferencesAreLeftToFinder() {
        #expect(DockFinderClick.resolve(hasWindows: false, newWindowTarget: nil, newWindowTargetPath: nil) == .reopen)
        #expect(DockFinderClick.resolve(hasWindows: true, newWindowTarget: nil, newWindowTargetPath: nil) == .activate)
    }

    @Test(arguments: ["", "relative/path", "https://example.com/", "file://remote/Share", "file:relative"])
    func invalidCustomFoldersDoNotChooseAFallbackFolder(path: String) {
        #expect(DockFinderClick.resolve(
            hasWindows: false, newWindowTarget: "PfLo", newWindowTargetPath: path
        ) == .reopen)
    }

    @Test func aMissingCustomPathIsLeftToFinder() {
        #expect(DockFinderClick.resolve(
            hasWindows: false, newWindowTarget: "PfLo", newWindowTargetPath: nil
        ) == .reopen)
    }

    @Test func aLocalhostURLWithAMissingFolderRemainsFindersDecisionToOpen() throws {
        #expect(try DockFinderClick.resolve(
            hasWindows: false, newWindowTarget: "PfLo", newWindowTargetPath: "file://localhost/missing/Projects/"
        ) == .openFolder(#require(URL(string: "file://localhost/missing/Projects/")?.standardizedFileURL)))
    }

    @Test func aPathWithoutATargetDoesNotOverrideFindersDefault() {
        #expect(DockFinderClick.resolve(
            hasWindows: false, newWindowTarget: nil, newWindowTargetPath: "file:///stale/folder/"
        ) == .reopen)
    }
}
