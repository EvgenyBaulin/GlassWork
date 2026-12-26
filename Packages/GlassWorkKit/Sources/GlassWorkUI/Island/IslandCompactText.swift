import Foundation
import GlassWorkCore

/// The words of the compact island.
extension IslandPresentation {
    /// The left wing's words: the main text, which is kept whole, and a title shown only where there is room.
    /// A calendar event alone already has its time on the right, so its title stands on the left instead. A
    /// meeting still to come shows no title beside its time.
    func compactLeadingText(isAlone: Bool) -> (text: String, detail: String?) {
        let meeting: AgendaEvent
        let isRunning: Bool
        switch event.detail {
        case let .meeting(next): (meeting, isRunning) = (next, false)
        case let .inProgress(current): (meeting, isRunning) = (current, true)
        default: return (compactLabel, nil)
        }
        let title = Self.short(meeting.title)
        guard !title.isEmpty else { return (compactLabel, nil) }
        if isAlone, compactValue == compactLabel {
            return (title, nil)
        }
        return (compactLabel, isRunning ? title : nil)
    }

    /// The first whole words of a title, with "…" when some are left out.
    static func short(_ title: String, limit: Int = 16) -> String {
        guard title.count > limit else { return title }
        var words = ""
        for word in title.split(separator: " ") {
            let next = words.isEmpty ? String(word) : "\(words) \(word)"
            guard next.count < limit else { break }
            words = next
        }
        return (words.isEmpty ? String(title.prefix(limit - 1)) : words) + "…"
    }

    /// Minutes until the end, counted up so that the last one never reads as zero.
    func timeLeft(_ seconds: TimeInterval) -> String {
        let total = max(Int((seconds / 60).rounded(.up)), 1)
        let duration = if total < 60 {
            loc("\(total) min")
        } else if total % 60 == 0 {
            loc("\(total / 60) h")
        } else {
            loc("\(total / 60) h \(total % 60) min")
        }
        return loc("island.left", english: "\(duration) left")
    }
}
