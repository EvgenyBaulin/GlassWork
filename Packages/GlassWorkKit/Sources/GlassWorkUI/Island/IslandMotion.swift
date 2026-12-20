import SwiftUI

enum IslandSurfaceKind: Hashable {
    case idle, peek, compact, expanded, drop
}

enum IslandMotion {
    static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.12) : .spring(response: 0.42, dampingFraction: 0.86)
    }

    static var contentTransition: AnyTransition {
        .modifier(active: IslandContentVisibility(progress: 0), identity: IslandContentVisibility(progress: 1))
    }

    /// The card is fully transparent after the first 40 percent of its departure.
    static func contentOpacity(progress: Double) -> Double {
        min(max((progress - 0.6) / 0.4, 0), 1)
    }
}

private struct IslandContentVisibility: ViewModifier, Animatable {
    nonisolated var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(IslandMotion.contentOpacity(progress: progress))
            .blur(radius: 3 * (1 - min(max(progress, 0), 1)))
            .scaleEffect(0.96 + 0.04 * min(max(progress, 0), 1), anchor: .top)
    }
}

/// Keep the surface's identity when its clock stops, including expanded-to-idle collapses.
struct IslandTimelineSchedule: TimelineSchedule {
    var isActive: Bool

    func entries(from startDate: Date, mode: Mode) -> AnySequence<Date> {
        if isActive {
            AnySequence(PeriodicTimelineSchedule(from: startDate, by: 1).entries(from: startDate, mode: mode))
        } else {
            AnySequence([startDate])
        }
    }
}
