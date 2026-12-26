import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

/// Every kind of value a widget writes follows the app's language, not the language of the Mac's region.
@MainActor
struct WidgetLanguageFormatTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var cyrillic: String {
        "[А-Яа-я]"
    }

    private func isRussian(_ text: String) -> Bool {
        text.range(of: cyrillic, options: .regularExpression) != nil
            && text.range(of: "[A-Za-z]", options: .regularExpression) == nil
    }

    private func russian(_ body: () -> Void) {
        WidgetMatrix.inLanguage(.russian, body)
    }

    @Test func datesAreRussian() {
        russian {
            let styles: [Date.FormatStyle] = [
                .dateTime.weekday(.abbreviated).month(.abbreviated).day(),
                .dateTime.weekday(.wide).month(.wide).day(),
                .dateTime.month(.wide),
                .dateTime.weekday(.narrow),
                Date.FormatStyle(date: .abbreviated, time: .omitted),
            ]
            for style in styles {
                let text = now.formatted(style.inAppLanguage)
                // Russian writes a year as "2027 г.", so digits, spaces and dots are all that is left over.
                #expect(isRussian(text), "\(text)")
            }
            #expect(isRussian(WidgetDuration.weekday(now)))
            #expect(isRussian(TodoLabels.due(now.addingTimeInterval(40 * 86400), now: now)))
            #expect(isRussian(TodoLabels.due(now.addingTimeInterval(3 * 86400), now: now)))
        }
    }

    /// CI's SwiftPM build does not compile the String Catalog, so these strings exist only locally.
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil),
        arguments: [0.0, 30, -1]
    )
    func theLastMinuteReadsJustNow(secondsAgo: Double) {
        russian {
            let text = DeveloperText.relative(now.addingTimeInterval(-secondsAgo), to: now, style: .short)
            #expect(text == "только что")
        }
        WidgetMatrix.inLanguage(.english) {
            #expect(DeveloperText.relative(now.addingTimeInterval(-secondsAgo), to: now) == "just now")
        }
    }

    @Test func olderTimesAreRussian() {
        russian {
            let ages: [TimeInterval] = [90, 7200, 259_200]
            for seconds in ages {
                let text = DeveloperText.relative(now.addingTimeInterval(-seconds), to: now)
                #expect(isRussian(text), "\(text)")
            }
        }
    }

    /// CI's SwiftPM build does not compile the String Catalog, so these strings exist only locally.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
    func numbersUseRussianSeparators() {
        russian {
            #expect(Format.percent(0.234, style: .precise) == "23,4%")
            #expect(Format.size(6_200_000_000) == "6,2 GB")
            #expect(Format.bytes(1_230_000_000, style: .precise) == "1,23 GB")
            // A Russian thousands separator is a no-break space.
            #expect(Format.groupedRPM(2375).filter(\.isNumber) == "2375")
            #expect(!Format.groupedRPM(2375).contains(","))
            #expect(Format.exchangeRate(81.42) == "81,42")
            #expect(AISpendText.number(2.5) == "2,5")
            #expect(isRussian(LocalizedFormat.duration(3 * 3600 + 120)))
        }
    }
}
