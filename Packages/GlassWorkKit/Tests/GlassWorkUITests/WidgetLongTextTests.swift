import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

/// Widgets that write what a person or a service typed, with all of it far too long. Each must cut the text short
/// and stay inside its container. Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct WidgetLongTextTests {
    nonisolated static let kinds: [WidgetKind] = [
        .activity, .battery, .storage, .topApps, .upNext, .endsIn, .todo, .note, .timer, .countdown,
        .commands, .endpoints, .githubReviews, .githubActions, .contributions, .github, .todayAtAGlance,
        .git, .devServers, .containers, .devices, .diskActivity, .weather,
        .digitalClock, .modularClock, .clock, .numeralsClock, .minimalClock, .flipClock, .skyClock, .dayAndNight,
        .daylight, .wordOfDay, .screenTime, .screenTimeWeek, .categories, .appTime, .mostUsed, .focusTime,
        .nowPlaying, .lyrics, .photoFrame, .onThisDay, .birthdays,
    ]

    @Test(arguments: kinds)
    func everySize(kind: WidgetKind) {
        for size in WidgetSize.allCases {
            WidgetMatrix.snapshot(
                kind, size, WidgetLongTextSamples.snapshot(for: kind),
                language: .russian,
                dark: true,
                named: "\(kind)-\(size.rawValue)",
                testName: "long"
            )
        }
    }

    /// Widgets that do cut something off today, as `kind-size`. The test fails once one of them fits again, so the
    /// entry cannot outlive the fault.
    static let knownLongTextFaults: Set<String> = [
        "github-large", "github-extraLarge", "modularClock-large", "wordOfDay-large",
    ]

    /// The same with the ordinary sample: the layout is measured in Russian, whose words are longer.
    static let knownRussianFaults: Set<String> = ["modularClock-large"]

    @Test(arguments: kinds)
    func nothingIsCutOff(kind: WidgetKind) throws {
        try expectFit(kind, WidgetLongTextSamples.snapshot(for: kind), known: Self.knownLongTextFaults)
    }

    @Test(arguments: WidgetMatrix.kinds)
    func russianIsNotCutOff(kind: WidgetKind) throws {
        try expectFit(kind, WidgetFitSamples.snapshot(for: kind), known: Self.knownRussianFaults)
    }

    private func expectFit(_ kind: WidgetKind, _ data: WidgetSnapshot, known: Set<String>) throws {
        for size in WidgetSize.allCases {
            let design = try #require(WidgetFitTests.containers(for: size).first { $0.name == "design" })
            let face = WidgetFace(kind: kind, size: size, snapshot: data, now: sampleNow, showsSeconds: false)
            var overflow: WidgetFitTests.Overflow?
            WidgetMatrix.inLanguage(.russian) {
                overflow = WidgetFitTests.overflow(of: face, name: "ru-\(kind)-\(size.rawValue)", in: design)
            }
            let found = try #require(overflow)
            let name = "\(kind)-\(size.rawValue)"
            if known.contains(name) {
                #expect(found.isClipped, "\(name) fits now: drop it from the list")
            } else {
                #expect(!found.isClipped, "\(name): \(found.text)")
            }
        }
    }
}
