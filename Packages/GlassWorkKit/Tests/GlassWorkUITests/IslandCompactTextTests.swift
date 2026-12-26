import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

@MainActor
struct IslandCompactTextTests {
    @Test(arguments: [
        ("Design review", "Design review"),
        ("Help Petr Lukyanchenko with the grant", "Help Petr…"),
        ("Internationalisation", "Internationalis…"),
    ])
    func shortTitles(title: String, expected: String) {
        #expect(IslandPresentation.short(title) == expected)
    }

    @Test(arguments: [(30.0, "1 min left"), (161, "3 min left"), (3600, "1 h left"), (3900, "1 h 5 min left")])
    func meetingInProgressShowsTheTimeLeft(seconds: Double, expected: String) {
        AppLocalization.$override.withValue(.english) {
            let meeting = AgendaEvent(
                id: "a", title: "Class", start: islandNow.addingTimeInterval(-60),
                end: islandNow.addingTimeInterval(seconds)
            )
            let event = IslandEvent(id: "a", kind: .inProgress, since: islandNow, detail: .inProgress(meeting))
            let presentation = IslandPresentation(event: event, now: islandNow)
            #expect(presentation.compactValue == expected)
            #expect(presentation.compactLeadingText(isAlone: true).text == "Class")
            #expect(presentation.compactLeadingText(isAlone: false).text == expected)
            #expect(presentation.compactLeadingText(isAlone: false).detail == "Class")
        }
    }
}
