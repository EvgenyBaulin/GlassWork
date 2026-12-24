import Foundation
@testable import GlassWorkCore
import Testing

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func session(_ bundleID: String?, playing: Bool = true) -> NowPlayingSession {
    var session = NowPlayingSession(track: NowPlayingTrack(title: "Song"), isPlaying: playing, elapsedAt: now)
    session.bundleID = bundleID
    return session
}

private func temporaryFile() -> SettingsFile {
    SettingsFile(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/settings.json"))
}

struct NowPlayingOptionTests {
    @Test func nothingStoredShowsEverything() {
        let options = NowPlayingOptions(options: [:])
        #expect(options == NowPlayingOptions())
        #expect(options.showsArtwork && options.showsSource && options.showsAlbum && options.showsProgress)
        #expect(options.showsRemaining && !options.hidesPausedItem)
        #expect(options.allows(session("com.apple.Music")) && options.allows(session(nil)))
    }

    @Test func storedValuesRoundTrip() throws {
        var options = NowPlayingOptions()
        options.excludedPlayers = ["a.b", "c.d"]
        options.textSize = .large
        options.showsAlbum = false
        let decoded = try JSONDecoder().decode(NowPlayingOptions.self, from: JSONEncoder().encode(options))
        #expect(decoded == options)
        var stored = options.values
        stored["other"] = "1"
        #expect(NowPlayingOptions.resetting(stored)["other"] == "1")
        #expect(NowPlayingOptions(options: NowPlayingOptions.resetting(options.values)) == NowPlayingOptions())
    }

    @Test func playerFilters() {
        var options = NowPlayingOptions()
        options.excludedPlayers = ["com.google.Chrome"]
        #expect(!options.allows(session("com.google.Chrome")))
        #expect(options.allows(session("com.apple.Music")))
        options.onlyPlayer = "com.spotify.client"
        #expect(!options.allows(session("com.apple.Music")))
        #expect(!options.allows(session(nil)))
        #expect(options.allows(session("com.spotify.client")))
    }

    @MainActor
    @Test func theStoreHidesAFilteredPlayerAndShowsItAgain() {
        let store = NowPlayingStore()
        var changes = 0
        store.onChange = { changes += 1 }
        store.apply(.session(session("com.google.Chrome")))
        #expect(store.session != nil && changes == 1)

        store.options.excludedPlayers = ["com.google.Chrome"]
        #expect(store.session == nil && store.widgetData == nil && store.reported != nil)
        #expect(changes == 2)
        store.apply(.session(session("com.google.Chrome", playing: false)))
        #expect(changes == 2)

        store.apply(.session(session("com.apple.Music")))
        #expect(store.session?.bundleID == "com.apple.Music")
        #expect(store.widgetData?.display == store.options)
    }

    @Test func anOlderSnapshotHasNoDisplayChoices() throws {
        let data = NowPlayingWidgetData(session: session("x"))
        let json = try JSONEncoder().encode(data)
        #expect(try JSONDecoder().decode(NowPlayingWidgetData.self, from: json).display == nil)
    }
}

struct ClipboardRuleTests {
    @Test func oldSettingsKeepTheirBehaviour() throws {
        let settings = try JSONDecoder().decode(ClipboardSettings.self, from: Data(#"{"retentionDays":7}"#.utf8))
        #expect(ClipboardKind.allCases.allSatisfy(settings.saves))
        #expect(settings.imageByteLimit == ClipboardReader.imageLimit)
        #expect(ClipboardKind.allCases.allSatisfy { settings.rule(for: $0) == ClipboardKindRule() })
    }

    @Test func choicesSurviveSaveAndReset() throws {
        let file = temporaryFile()
        var settings = AppSettings()
        settings.clipboard.setSaves(.image, false)
        settings.clipboard.imageByteLimit = 2_000_000
        settings.clipboard.kindRules["text"] = ClipboardKindRule(retentionDays: 1, limit: 10)
        try file.save(settings)
        #expect(try file.load()?.clipboard == settings.clipboard)

        settings.clipboard = settings.clipboard.restoringDefaults()
        try file.save(settings)
        #expect(try file.load()?.clipboard == ClipboardSettings())
    }

    @Test func aTypeKeepsItsOwnAgeAndCount() {
        func entry(_ kind: ClipboardKind, _ text: String, daysAgo: Double) -> ClipboardEntry {
            ClipboardEntry(
                kind: kind, text: text, byteCount: text.utf8.count, appName: nil,
                date: now.addingTimeInterval(-daysAgo * 86400), fingerprint: text
            )
        }
        var history = ClipboardHistory()
        history.insert(entry(.text, "old text", daysAgo: 3))
        history.insert(entry(.link, "https://a.example", daysAgo: 3))
        history.insert(entry(.link, "https://b.example", daysAgo: 0))
        history.insert(entry(.text, "new text", daysAgo: 0))

        history.prune(at: now, retentionDays: 30, rules: [
            "text": ClipboardKindRule(retentionDays: 1), "link": ClipboardKindRule(limit: 1),
        ])
        #expect(history.entries.map(\.text) == ["new text", "https://b.example"])
    }
}

struct KeepAwakeChoiceTests {
    @Test func defaultsOfferTheUsualLengths() {
        let rule = KeepAwakeRule(options: [:])
        #expect(rule.presets == [15, 60, 120, 300])
        #expect(rule.durationChoices == [0, 15, 60, 120, 300])
        #expect(rule.triggers.ignoredAgents.isEmpty && rule.triggers.downloadFolders.isEmpty)
    }

    @Test func ownLengthsAreSortedAndBounded() {
        #expect(KeepAwakeRule.presets(from: "90,5,90,0,9999,x") == [5, 90])
        #expect(KeepAwakeRule.presets(from: "") == [])
        #expect(KeepAwakeRule(options: [ItemOption.keepAwakeMinutes: "45"]).durationChoices.contains(45))
    }

    @Test func resetDropsOnlyKnownKeys() {
        let options = [
            "presets": "5", "whileScheduled": "true", "downloadFolders": "/a", "future": "1",
        ]
        #expect(KeepAwakeRule.resetting(options) == ["future": "1"])
    }

    @Test(arguments: [
        (9, 18, 2, 10, true), (9, 18, 2, 18, false), (9, 18, 1, 10, false),
        (22, 6, 6, 23, true), (22, 6, 7, 3, true), (22, 6, 7, 23, false), (0, 0, 2, 0, true),
    ])
    func schedule(start: Int, end: Int, weekday: Int, hour: Int, expected: Bool) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        // 3 January 2027 is a Sunday, so the day of the month is one more than the weekday.
        let date = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: weekday + 2, hour: hour)))
        #expect(KeepAwakeSchedule(startHour: start, endHour: end).contains(date, calendar: calendar) == expected)
    }

    @Test func theScheduleTurnsItOnAfterTheOtherConditions() {
        var triggers = KeepAwakeTriggers(enabled: [.schedule, .power])
        var conditions = KeepAwakeConditions(isOnPower: true)
        #expect(triggers.holding(conditions) == .power)
        conditions.isScheduled = true
        #expect(triggers.holding(conditions) == .scheduled)
        triggers.enabled = [.schedule]
        triggers.schedule.days = []
        #expect(triggers.isEmpty)
    }

    @Test func leftOutToolsDoNotCount() throws {
        let cargo = ProcessCommand(name: "cargo", words: ["cargo", "build"])
        #expect(BuildTools.isBuilding([cargo]))
        #expect(!BuildTools.isBuilding([cargo], ignoring: [.rust]))
        #expect(BuildToolGroup(of: ProcessCommand(name: "swiftc")) == .apple)

        let name = try #require(AIAgentProcesses.names.first)
        let agent = ProcessCommand(name: name, words: [name])
        #expect(AIAgentProcesses.isRunning([agent]))
        #expect(!AIAgentProcesses.isRunning([agent], ignoring: [name]))
    }
}
