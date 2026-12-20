import AppIntents
import GlassWorkCore
import GlassWorkUI
import SwiftUI
import WidgetKit

struct WidgetOptionsImport: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [WidgetOptionsPackage.self] }
}

/// The same refresh window as static widgets; event transitions are extra entries within that window.
struct ConfiguredSnapshotProvider<Intent: SnapshotConfigurationIntent>: AppIntentTimelineProvider {
    let kind: WidgetKind

    func placeholder(in _: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: WidgetSnapshot(date: .now), isPlaceholder: true)
    }

    func snapshot(for configuration: Intent, in _: Context) async -> SnapshotEntry {
        let now = Date.now
        return SnapshotEntry(
            date: now,
            snapshot: read().map { configuration.selection.project($0, at: now, kind: kind) }
        )
    }

    func timeline(for configuration: Intent, in _: Context) async -> Timeline<SnapshotEntry> {
        let now = Date.now
        let source = read()
        let selected = source.map { configuration.selection.project($0, at: now, kind: kind) }
        let events = selected?.outlook ?? selected?.events ?? []
        let calendar = RegionalFormat.calendar
        let dates = WidgetInstanceTimeline.dates(now: now, events: events, calendar: calendar)
        WidgetRefreshLog().record(kind: kind.rawValue, dataDate: source?.date, at: now)
        let entries = dates.map { date in
            SnapshotEntry(
                date: date,
                snapshot: source.map { configuration.selection.project($0, at: date, kind: kind) }
            )
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func read() -> WidgetSnapshot? {
        let snapshot = SnapshotStore().read(WidgetSnapshot.self, for: WidgetSnapshot.key)
        Format.temperatureUnit = snapshot?.temperatureUnit ?? .system
        RegionalFormat.apply(snapshot?.regional ?? RegionalSettings())
        return snapshot
    }
}

@MainActor
func instanceConfiguration<Intent: SnapshotConfigurationIntent>(
    _ kind: WidgetKind, intent: Intent.Type
) -> some WidgetConfiguration {
    AppIntentConfiguration(
        kind: kind.rawValue,
        intent: intent,
        provider: ConfiguredSnapshotProvider<Intent>(kind: kind)
    ) {
        KindView(kind: kind, entry: $0)
    }
    .configurationDisplayName(kind.title)
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
}
