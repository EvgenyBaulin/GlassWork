import GlassWorkCore
import SwiftUI

/// The Endpoints card of the Dock: the addresses being watched, with the last day of each. It shows what the
/// app's checks already found; opening the card starts none of its own.
struct EndpointsPanel: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions

    var body: some View {
        let activity = monitor.activity
        TimelineView(.everyMinute) { context in
            EndpointsCard(
                model: DockEndpointsModel(
                    endpoints: activity.watchedEndpoints,
                    stats: activity.endpointStats(at: context.date),
                    checks: activity.endpointChecks,
                    isOffline: activity.endpointsOffline
                ),
                now: context.date,
                onCheckNow: {
                    Task { await activity.check(activity.watchedEndpoints, force: true) }
                },
                onOpenSettings: { actions.openSettings(.endpoints) }
            )
        }
    }
}

struct EndpointsCard: View {
    let model: DockEndpointsModel
    var now = Date()
    var onCheckNow: () -> Void = {}
    var onOpenSettings: () -> Void = {}

    var body: some View {
        if model.total == 0 {
            empty
        } else if model.isOffline {
            offline
        } else {
            list
        }
    }

    private var empty: some View {
        DockUtilityCard(module: .endpoints, height: 160) {
            DevNotice(
                glyph: .globe,
                title: loc("No addresses to watch"),
                message: loc("Add the addresses to check in Settings.")
            )
            DockUtilityButton(title: loc("Open Settings"), width: 288, action: onOpenSettings).placed(15, 115)
        }
    }

    private var offline: some View {
        DockUtilityCard(module: .endpoints, height: 200) {
            DevNotice(
                glyph: .globe,
                title: loc("Paused — no connection"),
                message: model.lastCheck.map { loc("Last results from \(DevSince.label($0, now: now)).") }
                    ?? loc("No results yet.")
            )
            DevHistogram(
                bars: model.overall(last: DockEndpointsModel.offlineBars),
                size: CGSize(width: 288, height: 28),
                gap: 3,
                corner: 2,
                monochrome: .primary
            )
            .opacity(0.3)
            .placed(15, 115)
            DockUtilityButton(title: loc("Check now"), width: 288, action: onCheckNow).placed(15, 155)
        }
    }

    private var list: some View {
        DockUtilityCard(
            module: .endpoints,
            height: Double(92 + 48 * model.rows.count),
            titleTint: model.downCount > 0 ? Palette.red : nil
        ) {
            note
            ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                let y = Double(53 + 48 * index)
                DevDot(tint: Self.tint(row.isUp)).placed(15, y + 5)
                DevRowText(title: row.name, detail: detail(row))
                    .frame(width: 190, alignment: .leading)
                    .keyboardNavigationItem(row.id)
                    .placed(31, y)
                DevHistogram(
                    bars: row.bars,
                    size: CGSize(width: 80, height: 22),
                    gap: 2,
                    corner: 2
                )
                .placed(223, y + 4)
            }
        }
    }

    @ViewBuilder
    private var note: some View {
        if model.upCount + model.downCount == 0 {
            DevHeaderNote(text: loc("checking…"), tint: DockUtilityInk.tertiary)
        } else if model.downCount > 0 {
            DevHeaderNote(
                text: loc("\(model.upCount)/\(model.total) up · \(model.downCount) down"),
                tint: Palette.red
            )
        } else {
            DevHeaderNote(text: loc("\(model.upCount)/\(model.total) up"), tint: Palette.green)
        }
    }

    static func tint(_ isUp: Bool?) -> Color {
        switch isUp {
        case true: Palette.green
        case false: Palette.red
        default: Palette.gray
        }
    }

    private func detail(_ row: DockEndpointsModel.Row) -> String {
        guard let isUp = row.isUp else { return loc("Waiting for the first check") }
        let status = row.status.map(String.init) ?? loc("No answer")
        guard let since = row.since else { return "\(status) · \(isUp ? loc("Reachable") : loc("Unreachable"))" }
        let time = DevSince.label(since, now: now)
        return "\(status) · \(isUp ? loc("Up since \(time)") : loc("Down since \(time)"))"
    }
}
