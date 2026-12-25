import GlassWorkCore
import SwiftUI

/// The face of a GitHub, Endpoints, Simulators or Timestamp tile, read from the app's stores.
struct DockDeveloperTileFace: View {
    let module: ModuleID
    let size: CGFloat
    let monitor: SystemMonitor

    var body: some View {
        switch module {
        case .github:
            GitHubTileFace(
                model: DockGitHubModel(github: monitor.activity.github, access: monitor.activity.githubAccess),
                size: size
            )
        case .endpoints:
            EndpointsTileFace(
                model: DockEndpointsModel(
                    endpoints: monitor.activity.watchedEndpoints,
                    stats: monitor.activity.endpointStats(),
                    checks: monitor.activity.endpointChecks,
                    isOffline: monitor.activity.endpointsOffline
                ),
                size: size
            )
        case .simulators: SimulatorsTileFace(state: monitor.simulators.state, size: size)
        default:
            // The digits move every second; once a minute is enough for a tile, and costs nothing when it is closed.
            TimelineView(.everyMinute) { context in
                TimestampTileFace(date: context.date, size: size)
            }
        }
    }
}

/// The red badge a tile wears when its source cannot be read: the face is dimmed under it.
struct DockTileBadge: View {
    let unit: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10 * unit).fill(Palette.red)
            DevGlyphView(glyph: .warn, box: 12 * unit)
                .foregroundStyle(.white)
                .frame(width: 12 * unit, height: 12 * unit)
        }
        .frame(width: 20 * unit, height: 20 * unit)
        .offset(x: 40 * unit, y: -6 * unit)
    }
}

private extension View {
    /// A tile whose source cannot be read: dimmed, with the badge.
    func dimmed(_ isDimmed: Bool, unit: CGFloat) -> some View {
        opacity(isDimmed ? 0.4 : 1)
            .overlay(alignment: .topLeading) {
                if isDimmed { DockTileBadge(unit: unit) }
            }
    }
}

struct GitHubTileFace: View {
    let model: DockGitHubModel
    let size: CGFloat

    private var unit: CGFloat {
        size / 56
    }

    var body: some View {
        ZStack(alignment: .top) {
            DevGlyphView(glyph: .pullRequest, box: 16 * unit)
                .foregroundStyle(Palette.purple)
                .padding(.top, 5 * unit)
            Text(model.hasProblem ? "–" : "\(model.reviewCount)")
                .font(.system(size: 14 * unit, weight: .heavy, design: .rounded))
                .padding(.top, 22 * unit)
            Text(loc("to review"))
                .font(.system(size: 7.5 * unit))
                .foregroundStyle(model.reviewCount > 0 ? Palette.orange.asText : DockUtilityInk.secondary)
                .padding(.top, 40 * unit)
        }
        .frame(width: size, height: size, alignment: .top)
        .dimmed(model.hasProblem, unit: unit)
    }
}

struct EndpointsTileFace: View {
    let model: DockEndpointsModel
    let size: CGFloat

    private var unit: CGFloat {
        size / 56
    }

    var body: some View {
        ZStack(alignment: .top) {
            Text("\(model.upCount)/\(model.total)")
                .font(.system(size: 15 * unit, weight: .heavy, design: .rounded))
                .padding(.top, 5 * unit)
            DevHistogram(
                bars: model.overall(last: 8),
                size: CGSize(width: 36 * unit, height: 11 * unit),
                gap: 1.5 * unit,
                corner: 1.594 * unit
            )
            .padding(.top, 27 * unit)
            if model.downCount > 0 {
                Text(loc("\(model.downCount) down"))
                    .font(.system(size: 7.5 * unit, weight: .semibold))
                    .foregroundStyle(Palette.red.asText)
                    .padding(.top, 41 * unit)
            } else {
                Text(loc("all up"))
                    .font(.system(size: 7.5 * unit, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 4 * unit)
                    .foregroundStyle(model.total == 0 ? DockUtilityInk.secondary : Palette.green.asText)
                    .padding(.top, 41 * unit)
            }
        }
        .frame(width: size, height: size, alignment: .top)
        .dimmed(model.isOffline, unit: unit)
    }
}

struct SimulatorsTileFace: View {
    let state: SimulatorState
    let size: CGFloat

    private var unit: CGFloat {
        size / 56
    }

    private var hasProblem: Bool {
        switch state {
        case .toolsMissing, .failed: true
        default: false
        }
    }

    private var booted: Int {
        if case let .devices(devices) = state { devices.count { $0.isBooted } } else { 0 }
    }

    private var caption: String {
        switch state {
        case .unknown: "…"
        case .toolsMissing: loc("no Xcode")
        case .failed: loc("error")
        case .devices: bootedCaption
        }
    }

    private var bootedCaption: String {
        if booted == 0 {
            return loc("none booted")
        }
        return loc("\(booted) booted")
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            DevGlyphView(glyph: .phone, box: 18 * unit)
                .padding(.leading, 18 * unit)
                .padding(.top, 6 * unit)
            if booted > 0 {
                Circle().fill(Palette.green).frame(width: 6 * unit, height: 6 * unit)
                    .padding(.leading, 33 * unit)
                    .padding(.top, 6 * unit)
            }
            Text(caption)
                .font(.system(size: 8 * unit))
                .foregroundStyle(DockUtilityInk.secondary)
                .frame(width: size, alignment: .center)
                .padding(.top, 33 * unit)
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .dimmed(hasProblem, unit: unit)
    }
}

struct TimestampTileFace: View {
    let date: Date
    let size: CGFloat

    private var unit: CGFloat {
        size / 56
    }

    var body: some View {
        let lines = TimestampTool.tileLines(date)
        ZStack(alignment: .top) {
            Text("unix")
                .font(.system(size: 8 * unit))
                .foregroundStyle(DockUtilityInk.secondary)
                .padding(.top, 6 * unit)
            Text(lines.head)
                .font(.system(size: 12 * unit, weight: .bold, design: .monospaced))
                .padding(.top, 18 * unit)
            Text(lines.tail)
                .font(.system(size: 9 * unit, weight: .medium, design: .monospaced))
                .foregroundStyle(DockUtilityInk.secondary)
                .padding(.top, 33 * unit)
        }
        .frame(width: size, height: size, alignment: .top)
    }
}
