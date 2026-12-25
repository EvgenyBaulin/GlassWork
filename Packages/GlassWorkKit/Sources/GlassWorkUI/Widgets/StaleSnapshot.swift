import GlassWorkCore
import SwiftUI

/// When the data a widget shows is old enough to say so.
public enum SnapshotAge {
    public static let staleAfter: TimeInterval = 30 * 60

    public static func isStale(_ snapshotDate: Date, at now: Date) -> Bool {
        now.timeIntervalSince(snapshotDate) > staleAfter
    }

    /// "Updated 45 min ago", "Updated 2 hr ago" or "Updated 3 d ago".
    public static func text(_ snapshotDate: Date, at now: Date) -> String {
        let minutes = max(Int(now.timeIntervalSince(snapshotDate) / 60), 0)
        switch minutes {
        case ..<60: return loc("Updated \(minutes) min ago")
        case ..<1440: return loc("Updated \(minutes / 60) hr ago")
        default: return loc("Updated \(minutes / 1440) d ago")
        }
    }
}

public extension WidgetKind {
    /// Whether the widget draws what the app collected. Clocks and calendars compute everything themselves, and
    /// Weather and Rates already show their own age.
    var showsSnapshotAge: Bool {
        switch self {
        case .digitalClock, .modularClock, .calendarMonth, .yearInDots, .moon, .clock, .numeralsClock,
             .minimalClock, .flipClock, .weekend, .progress, .weather, .rates:
            false
        default:
            true
        }
    }
}

/// Fades a widget whose data is old and says how old, in a pill 40 pt above the bottom edge, as the design has it.
/// A centred empty state would run into the pill there, so with one the pill sits on the bottom edge instead.
struct StaleSnapshotModifier: ViewModifier {
    let snapshotDate: Date
    let now: Date
    let size: WidgetSize

    private func pill(isEmpty: Bool) -> some View {
        Text(SnapshotAge.text(snapshotDate, at: now))
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Palette.orange.asText)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Palette.orange.opacity(0x38 / 255), in: .rect(cornerRadius: 6))
            // The design counts from the widget's edge, WidgetKit leaves 16 pt around the content.
            .offset(y: isEmpty ? 0 : size.height - 40 - 22 - 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isEmpty ? .bottomLeading : .topLeading)
    }

    func body(content: Content) -> some View {
        if SnapshotAge.isStale(snapshotDate, at: now) {
            content
                .opacity(0.45)
                .overlayPreferenceValue(WidgetShowsEmptyStateKey.self) { isEmpty in
                    pill(isEmpty: isEmpty)
                }
        } else {
            content
        }
    }
}

public extension View {
    /// Marks the widget as out of date when `snapshotDate` is more than 30 minutes before `now`.
    func staleSnapshot(from snapshotDate: Date, at now: Date, size: WidgetSize) -> some View {
        modifier(StaleSnapshotModifier(snapshotDate: snapshotDate, now: now, size: size))
    }
}
