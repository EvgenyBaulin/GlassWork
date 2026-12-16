import AppKit
import GlassWorkCore
import SwiftUI

/// A solid blue button of the design: 13 semibold, 14 across, 6 down, radius 10. A label only; the view around it
/// is the link, because a button does nothing inside a system widget.
private struct UpNextButton: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(SetupStyle.selection, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// The medium widget while a call is about to begin or has begun: the call on a card, with a big Join.
struct UpNextCallStarting: View {
    let entry: AgendaEntry
    let sections: AgendaSections
    let format: UpNextFormat
    let ink: UpNextInk

    var body: some View {
        let event = entry.event
        ZStack(alignment: .topLeading) {
            UpNextDayMark(sections: sections, format: format, ink: ink)
            let others = sections.today.remaining.count - 1
            if others > 0 {
                Text(loc("\(others) more today"))
                    .font(.system(size: 11))
                    .foregroundStyle(ink.caption)
                    .placed(x: 16, y: 146, width: 120)
            }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 14)
                    .fill(ink.highlight)
                    .frame(width: 214, height: 142)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(hex: event.calendarColor))
                    .frame(width: 3, height: 52)
                    .offset(x: 12, y: 12)
                Text(event.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ink.strong)
                    .placed(x: 22, y: 10, width: 184)
                Text(status)
                    .font(.system(size: 12))
                    .foregroundStyle(ink.accent)
                    .placed(x: 22, y: 30, width: 184)
                Text(format.timeRange(event.start, event.end))
                    .font(.system(size: 12))
                    .foregroundStyle(ink.normal)
                    .placed(x: 22, y: 48, width: 184)
                Image("UpNextVideo", bundle: .module)
                    .frame(width: 18, height: 18)
                    .offset(x: 12, y: 100)
                UpNextButton(label: loc("Join call"))
                    .offset(x: 122, y: 96)
            }
            .frame(width: 214, height: 142, alignment: .topLeading)
            .opening(entry.joinURL)
            .offset(x: 142, y: 14)
        }
    }

    private var status: String {
        let event = entry.event
        let gap = event.start.timeIntervalSince(format.now)
        if gap > 0 {
            return loc("Starts in \(format.duration(AgendaDuration(gap)))")
        }
        return loc("Now · started \(format.duration(AgendaDuration(-gap))) ago")
    }
}

/// The medium widget without access to Calendar, with the button that leads to the place to allow it.
struct UpNextNeedsPermission: View {
    let sections: AgendaSections
    let format: UpNextFormat
    let ink: UpNextInk

    /// The design sets the explanation on 16 pt lines; the system font's own line is shorter.
    private static let lineSpacing = 16 - NSFont.systemFont(ofSize: 12).boundingRectForFont.height

    var body: some View {
        ZStack(alignment: .topLeading) {
            UpNextDayMark(sections: sections, format: format, ink: ink)
            ZStack(alignment: .topLeading) {
                Text(loc("See your next events"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ink.strong)
                    .placed(x: 0, y: 0)
                Text(loc("GlassWork needs access to Calendar. Events never leave this Mac."))
                    .font(.system(size: 12))
                    .lineSpacing(Self.lineSpacing)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(ink.normal)
                    .frame(width: 198, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: 22)
                UpNextButton(label: loc("Allow Access"))
                    .offset(y: 96)
            }
            .frame(width: 198, height: 124, alignment: .topLeading)
            .opening(WidgetLink.url(for: .module(.calendar)))
            .offset(x: 150, y: 22)
        }
    }
}

/// The other sizes without access to Calendar, which the design does not draw: the message of the other widgets.
struct UpNextNeedsPermissionBrief: View {
    let ink: UpNextInk

    var body: some View {
        WidgetEmptyState(
            symbol: "lock.fill",
            title: loc("See your next events"),
            detail: loc("Allow Calendar access in GlassWork."),
            tint: ink.accent
        )
        .foregroundStyle(ink.strong)
        .opening(WidgetLink.url(for: .module(.calendar)))
    }
}
