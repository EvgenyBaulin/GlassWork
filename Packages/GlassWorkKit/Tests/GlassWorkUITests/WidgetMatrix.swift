import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI

/// The central table of widget snapshots. The matrix suite draws it and the guard checks it, so a new widget has to
/// be listed here and have its reference images before the tests pass.
enum WidgetMatrix {
    static let kinds: [WidgetKind] = [
        .activity, .battery, .macHealth, .storage, .temperature, .topApps, .network, .uptime,
        .screenTime, .commands, .endpoints, .githubReviews, .githubActions, .contributions,
        .digitalClock, .modularClock, .calendarMonth, .upNext, .endsIn, .todo, .note, .timer, .countdown,
        .yearInDots, .moon, .daylight,
        .clock, .numeralsClock, .minimalClock, .flipClock, .skyClock, .dayAndNight,
        .weekend, .progress, .stopwatch, .pomodoro, .focusTime, .wordOfDay,
        .fans, .weather, .rates, .git, .devServers, .containers, .aiUsage,
        .devices, .wifiSignal, .diskActivity, .timeMachine,
        .screenTimeWeek, .categories, .breaks, .appTime, .mostUsed,
        .nowPlaying, .lyrics,
        .github, .todayAtAGlance,
        .photoFrame, .onThisDay, .birthdays,
    ]

    /// One way of drawing a widget. Between them the variants cover both appearances and both languages, with data
    /// and before any has arrived.
    struct Variant: Sendable, CustomStringConvertible {
        let language: AppLanguage
        let dark: Bool
        let hasData: Bool

        var code: String {
            language == .russian ? "ru" : "en"
        }

        var description: String {
            "\(hasData ? "full" : "empty")-\(code)-\(dark ? "dark" : "light")"
        }
    }

    static let variants = [
        Variant(language: .english, dark: false, hasData: true),
        Variant(language: .russian, dark: true, hasData: true),
        Variant(language: .english, dark: true, hasData: false),
        Variant(language: .russian, dark: false, hasData: false),
    ]

    static func name(_ kind: WidgetKind, _ size: WidgetSize, _ variant: Variant) -> String {
        "\(kind)-\(size.rawValue)-\(variant)"
    }

    /// Draws `body` in one language: the catalog, and the dates and times too, which follow the regional settings
    /// of the process. `body` does not suspend, so no other drawing on the main actor sees the change.
    @MainActor
    static func inLanguage(_ language: AppLanguage, _ body: () -> Void) {
        let previous = RegionalFormat.settings
        var settings = previous
        settings.language = language
        RegionalFormat.apply(settings)
        defer { RegionalFormat.apply(previous) }
        AppLocalization.$override.withValue(language) { body() }
    }

    static func locale(_ language: AppLanguage) -> Locale {
        Locale(identifier: language == .russian ? "ru_RU" : "en_US")
    }

    /// One widget face in one language, snapshotted in the design size.
    @MainActor
    static func snapshot( // swiftlint:disable:this function_parameter_count
        _ kind: WidgetKind,
        _ size: WidgetSize,
        _ data: WidgetSnapshot,
        language: AppLanguage,
        dark: Bool,
        named name: String,
        file: StaticString = #filePath,
        testName: String,
        line: UInt = #line
    ) {
        inLanguage(language) {
            widgetSnapshot(
                WidgetFace(kind: kind, size: size, snapshot: data, now: sampleNow)
                    .environment(\.locale, locale(language)),
                size: size,
                dark: dark,
                named: name,
                file: file,
                testName: testName,
                line: line
            )
        }
    }
}
