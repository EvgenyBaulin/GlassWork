import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

struct LocalizedFormatTests {
    @Test func zeroBytesAreANumberInBothLanguages() {
        #expect(LocalizedFormat.bytes(0, locale: Locale(identifier: "en_US")) == "0 kB")
        #expect(LocalizedFormat.bytes(0, locale: Locale(identifier: "ru_RU")).hasPrefix("0 "))
        #expect(!LocalizedFormat.bytes(0, locale: Locale(identifier: "en_US")).contains("Zero"))
    }

    @Test func sizesUseTheAppLanguageUnits() {
        let russian = LocalizedFormat.bytes(182_000_000_000, locale: Locale(identifier: "ru_RU"))
        #expect(russian.contains("ГБ"))
        // A Russian region writes the decimal with a comma. Spaces are non-breaking, so only the parts are checked.
        let memory = LocalizedFormat.bytes(3_100_000_000, locale: Locale(identifier: "ru_RU"))
        #expect(memory.hasPrefix("3,1") && memory.hasSuffix("ГБ"))
        #expect(LocalizedFormat.bytes(182_000_000_000, locale: Locale(identifier: "en_US")).contains("GB"))
    }

    @Test func listsJoinWithTheLanguagesOwnWord() {
        #expect(LocalizedFormat
            .list(["нагрев", "место на диске"], locale: Locale(identifier: "ru_RU")) == "нагрев и место на диске")
        #expect(LocalizedFormat
            .list(["heat", "disk space"], locale: Locale(identifier: "en_US")) == "heat and disk space")
    }

    @Test func aMomentAheadOfTheClockIsNotInTheFuture() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let russian = LocalizedFormat.relative(now.addingTimeInterval(1), to: now, locale: Locale(identifier: "ru_RU"))
        let english = LocalizedFormat.relative(now.addingTimeInterval(1), to: now, locale: Locale(identifier: "en_US"))
        #expect(russian == "сейчас")
        #expect(english == "now")
    }

    @Test func relativeTimeUsesTheGivenLanguage() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let russian = LocalizedFormat.relative(
            now.addingTimeInterval(-3 * 3600),
            to: now,
            locale: Locale(identifier: "ru_RU")
        )
        #expect(russian.contains("назад"))
    }

    @Test func datesUseTheGivenLanguage() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let russian = LocalizedFormat.date(date, template: "EEEE", locale: Locale(identifier: "ru_RU"))
        let english = LocalizedFormat.date(date, template: "EEEE", locale: Locale(identifier: "en_US"))
        #expect(russian != english)
        #expect(russian.range(of: "[А-Яа-я]", options: .regularExpression) != nil)
    }
}

/// Words from the string catalog: only where the toolchain compiles the catalog into languages.
@Suite(.enabled(if: AppLocalization.available.contains("ru")))
@MainActor
struct LocalizedByteCountTests {
    @Test func preciseSizesFollowTheLanguage() {
        AppLocalization.$override.withValue(.russian) {
            #expect(LocalizedFormat.bytes(512, style: .precise) == "512,0 Б")
            #expect(LocalizedFormat.bytes(1500, style: .precise) == "1,50 КБ")
            #expect(LocalizedFormat.bytes(48_300_000, style: .precise) == "48,3 МБ")
            #expect(LocalizedFormat.bytes(1_250_000_000, style: .precise) == "1,25 ГБ")
            #expect(LocalizedFormat.bytes(1_210_000_000_000, style: .precise) == "1,21 ТБ")
            #expect(LocalizedFormat.bytes(4_200_000_000, style: .compact) == "4,2Г")
            #expect(LocalizedFormat.size(6_200_000_000) == "6,2 ГБ")
            // Memory stays in binary units.
            #expect(MemoryText.bytes(3 * 1 << 29) == "1,5 ГБ")
        }
        AppLocalization.$override.withValue(.english) {
            #expect(LocalizedFormat.bytes(1_250_000_000, style: .precise) == "1.25 GB")
            #expect(LocalizedFormat.bytes(4_200_000_000, style: .compact) == "4.2G")
            #expect(MemoryText.bytes(3 * 1 << 29) == "1.5 GB")
        }
    }
}

/// Words from the string catalog, as above.
@Suite(.enabled(if: AppLocalization.available.contains("ru")))
struct LocalizedDurationTests {
    @Test func durationsFollowTheLanguage() {
        let interval: TimeInterval = 86400 + 14 * 3600 + 5
        AppLocalization.$override.withValue(.russian) {
            #expect(LocalizedFormat.duration(interval) == "1 д 14 ч")
            #expect(LocalizedFormat.duration(3 * 3600 + 120) == "3 ч 2 мин")
            #expect(LocalizedFormat.duration(300) == "5 мин")
            #expect(LocalizedFormat.duration(12) == "12 с")
        }
        AppLocalization.$override.withValue(.english) {
            #expect(LocalizedFormat.duration(interval) == "1d 14h")
            #expect(LocalizedFormat.duration(12) == "12s")
        }
    }
}

struct MacHealthPlanTests {
    @Test func theDesignHeightShowsEverything() {
        let plan = MacHealthLargePlan.make(height: MacHealthLargePlan.designHeight, checks: 5)
        #expect(plan.showsSummary && plan.showsUptime && plan.rows == 5)
        #expect(plan.rowHeight == MacHealthLargePlan.rowRange.upperBound)
    }

    @Test func lessRoomGivesUpPartsBeforeRows() {
        let some = MacHealthLargePlan.make(height: 290, checks: 5)
        #expect(!some.showsSummary && some.showsUptime && some.rows == 5)
        let less = MacHealthLargePlan.make(height: 240, checks: 5)
        #expect(!less.showsSummary && !less.showsUptime && less.rows == 5)
        let least = MacHealthLargePlan.make(height: 150, checks: 5)
        #expect(least.rows < 5 && least.rows >= 1)
    }

    @Test(arguments: [120.0, 150, 180, 210, 240, 270, 300, 322, 350, 400])
    func whatIsShownAlwaysFits(height: Double) {
        let plan = MacHealthLargePlan.make(height: CGFloat(height), checks: 5)
        let fixed: CGFloat = 75 + (plan.showsSummary ? 19 : 0) + (plan.showsUptime ? 50 : 0)
        let used = fixed + CGFloat(plan.rows) * plan.rowHeight
        // One row is always kept, however low the widget.
        #expect(used <= CGFloat(height) || plan.rows == 1)
    }

    @Test func extraLargeShrinksTheChartThenDropsTheSuggestion() {
        let design = MacHealthExtraLargePlan.make(height: 350, checks: 6)
        #expect(design.chartHeight == 70 && design.showsSuggestion && design.rowHeight == 52)
        let low = MacHealthExtraLargePlan.make(height: 328, checks: 6)
        #expect(low.chartHeight < 70 && low.showsSuggestion)
        let lowest = MacHealthExtraLargePlan.make(height: 250, checks: 6)
        #expect(!lowest.showsSuggestion)
    }
}
