import Foundation
@testable import GlassWorkCore
import Testing

struct SettingsOverlayEdgeTests {
    @Test func recursiveOverlayPreservesUnknownValuesAndReplacesKnownShapes() throws {
        let old: [String: Any] = [
            "future": ["null": NSNull(), "array": [1, 2]],
            "nested": ["kept": true, "changed": 1],
            "shape": ["old": true],
        ]
        let merged = SettingsFile.overlay(["nested": ["changed": 2], "shape": [3, 4]], on: old)
        let nested = try #require(merged["nested"] as? [String: Any])
        #expect(nested["kept"] as? Bool == true)
        #expect(nested["changed"] as? Int == 2)
        #expect(merged["shape"] as? [Int] == [3, 4])
        #expect(try NSDictionary(dictionary: #require(merged["future"] as? [String: Any]))
            == NSDictionary(dictionary: #require(old["future"] as? [String: Any])))
        #expect(NSDictionary(dictionary: SettingsFile.overlay([:], on: old)) == NSDictionary(dictionary: old))
        #expect(SettingsFile.overlay([:], on: [:]).isEmpty)
    }

    @Test func dockRowsMatchCanonicalIDsAndRemoveDeletedRows() throws {
        let lower = "00000000-0000-4000-8000-0000000000ab"
        let upper = lower.uppercased()
        let old: [String: Any] = ["schedule": [
            ["id": lower, "future": ["enabled": true], "minute": 10],
            ["id": "removed", "future": 9],
        ], "launchCounts": ["synthetic-app": 9]]
        let merged = SettingsDockOverlay.overlay(
            ["schedule": [["id": upper, "minute": 20]], "launchCounts": [:]], on: old
        )
        let rows = try #require(merged["schedule"] as? [[String: Any]])
        #expect(rows.count == 1)
        #expect(rows.first?["minute"] as? Int == 20)
        #expect(rows.first?["future"] as? [String: Bool] == ["enabled": true])
        #expect((merged["launchCounts"] as? [String: Int])?.isEmpty == true)
    }

    @Test func repeatedRoundTripsKeepUnknownNestedSettingsAndFutureDockItems() throws {
        let directory = temporaryFolder()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        let json = """
        {"futureRoot":{"null":null,"list":[1,{"flag":true}]},
         "fans":{"futureFan":{"mode":"future"},"customRPM":1200},
         "dock":{"items":[{"futureTile":{"_0":{"level":7}}}]}}
        """
        try Data(json.utf8).write(to: file.url)
        for value in [2000.0, 3000.0] {
            var settings = try #require(try file.load())
            settings.fans.customRPM = value
            try file.save(settings)
            let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file.url))
                as? [String: Any])
            let future = try #require(object["futureRoot"] as? [String: Any])
            #expect(future["null"] is NSNull)
            #expect((future["list"] as? [Any])?.count == 2)
            let fans = try #require(object["fans"] as? [String: Any])
            #expect(fans["futureFan"] as? [String: String] == ["mode": "future"])
            #expect(fans["customRPM"] as? Double == value)
            let dock = try #require(object["dock"] as? [String: Any])
            let rows = try #require(dock["items"] as? [[String: Any]])
            #expect(rows.filter { $0["futureTile"] != nil }.count == 1)
            let tile = try #require(rows.first { $0["futureTile"] != nil }?["futureTile"] as? [String: Any])
            #expect(tile["_0"] as? [String: Int] == ["level": 7])
        }
    }

    @Test func malformedJSONIsReportedAndAnExplicitSaveReplacesIt() throws {
        let directory = temporaryFolder()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        #expect(try file.load() == nil)
        try Data("{".utf8).write(to: file.url)
        #expect(throws: (any Error).self) { try file.load() }
        try file.save(AppSettings())
        #expect(try file.load() == AppSettings())
    }
}
