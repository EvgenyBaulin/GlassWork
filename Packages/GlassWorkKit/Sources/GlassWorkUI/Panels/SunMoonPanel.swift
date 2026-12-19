import GlassWorkCore
import SwiftUI

struct SunMoonPanel: View {
    let monitor: SystemMonitor
    /// Set by tests, which need the same sky on every run.
    var moment: Date?
    @Environment(\.panelActions) private var actions

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let now = moment ?? Date()
        let place = monitor.sunPlace
        PanelFrame(module: .sunMoon, subtitle: place.map(title) ?? "") {
            VStack(alignment: .leading, spacing: 0) {
                if let place {
                    sun(place, now: now)
                } else {
                    PanelMessage(
                        symbol: "mappin.slash",
                        title: loc("No city yet"),
                        detail: loc("Add a city in Weather to see sunrise and sunset.")
                    )
                    Button(loc("Weather Settings…")) { actions.openSettings(.weather) }
                        .frame(maxWidth: .infinity)
                }
                EverydayDivider().padding(.top, 16).padding(.bottom, 21)
                moon(now: now)
            }
        }
    }

    private func title(_ place: WeatherPlace) -> String {
        place.isCurrentLocation ? loc("Current location") : place.name
    }

    /// The day's arc with the sun on it, how long the day is against yesterday, and sunrise and sunset under it.
    @ViewBuilder
    private func sun(_ place: WeatherPlace, now: Date) -> some View {
        let ink = EverydayInk(scheme: scheme)
        let times = Astronomy.sunTimes(on: now, latitude: place.latitude, longitude: place.longitude)
        let yesterday = Astronomy.sunTimes(
            on: now.addingTimeInterval(-86400), latitude: place.latitude, longitude: place.longitude
        )
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                DaylightArc(progress: Self.progress(times, now: now))
                VStack(spacing: 2) {
                    if let daylight = times.daylight {
                        Text(loc("Daylight \(Self.lengthText(daylight))"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ink.strong)
                        if let before = yesterday.daylight {
                            Text(Self.changeText(daylight - before))
                                .font(.system(size: 11))
                                .foregroundStyle(ink.caption)
                        }
                    }
                }
                .lineLimit(1)
                .padding(.top, 78)
            }
            .frame(height: 120)
            HStack(spacing: 0) {
                EverydayGlyph(
                    name: "SunMoonSunrise",
                    width: 13.3333,
                    height: 13.6667,
                    box: 16,
                    shift: CGSize(width: 0, height: 0.1667)
                )
                Text(text(times.sunrise)).padding(.leading, 4)
                Spacer(minLength: 8)
                EverydayGlyph(
                    name: "SunMoonSunset",
                    width: 13.3333,
                    height: 13.6667,
                    box: 16,
                    shift: CGSize(width: 0, height: 0.1667)
                )
                Text(text(times.sunset)).padding(.leading, 7)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(ink.strong)
            .frame(height: 16)
        }
    }

    /// The share of the day gone, 0 before sunrise and 1 after sunset.
    static func progress(_ times: SunTimes, now: Date) -> Double? {
        guard let rise = times.sunrise, let set = times.sunset, set > rise else { return nil }
        return min(max(now.timeIntervalSince(rise) / set.timeIntervalSince(rise), 0), 1)
    }

    /// "9 h 06 m".
    static func lengthText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return loc("\(minutes / 60) h \(String(format: "%02d", minutes % 60)) m")
    }

    /// "3 min shorter than yesterday".
    static func changeText(_ seconds: TimeInterval) -> String {
        let minutes = Int((abs(seconds) / 60).rounded())
        if minutes == 0 {
            return loc("As long as yesterday")
        }
        return seconds < 0 ? loc("\(minutes) min shorter than yesterday") : loc("\(minutes) min longer than yesterday")
    }

    /// The phase drawn as it looks, its name, how much is lit, and when the next full moon is.
    private func moon(now: Date) -> some View {
        let ink = EverydayInk(scheme: scheme)
        let phase = Astronomy.moonPhase(at: now)
        let full = Astronomy.nextFullMoon(after: now)
        let days = Calendar.current.dateComponents(
            [.day], from: Calendar.current.startOfDay(for: now), to: Calendar.current.startOfDay(for: full)
        ).day ?? 0
        let day = full.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).regional)
        let when = days == 0
            ? loc("Full moon today")
            : CountedText.choose(
                days,
                singular: loc("Full moon in 1 day · \(day)"),
                plural: loc("Full moon in \(days) days · \(day)")
            )
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                MoonDisc(age: Astronomy.moonAge(at: now)).frame(width: 52, height: 52).padding(.top, 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(phase.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(ink.strong)
                    Text(loc("\(Format.percent(Astronomy.moonIllumination(at: now))) illuminated"))
                        .font(.system(size: 11))
                        .foregroundStyle(ink.normal)
                }
                .lineLimit(1)
            }
            Text(when)
                .font(.system(size: 11))
                .foregroundStyle(ink.caption)
                .lineLimit(1)
                .padding(.top, 8)
        }
    }

    private func text(_ date: Date?) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened).regional
        style.timeZone = monitor.sunZone
        return date?.formatted(style) ?? "—"
    }
}

extension MoonPhase {
    var title: String {
        switch self {
        case .new: loc("New moon")
        case .waxingCrescent: loc("Waxing crescent")
        case .firstQuarter: loc("First quarter")
        case .waxingGibbous: loc("Waxing gibbous")
        case .full: loc("Full moon")
        case .waningGibbous: loc("Waning gibbous")
        case .lastQuarter: loc("Last quarter")
        case .waningCrescent: loc("Waning crescent")
        }
    }
}

/// The sun's path over the day, drawn as in the design: a dotted half ellipse over the horizon, the part already
/// travelled in orange, and the sun where it is now.
struct DaylightArc: View {
    /// Share of the day gone; nil on a day without sunrise or sunset.
    let progress: Double?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = EverydayInk(scheme: scheme)
        GeometryReader { geometry in
            let width = geometry.size.width
            let center = CGPoint(x: width / 2, y: 110)
            let radiusX = width / 2 - 20
            let radiusY: CGFloat = 62
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 110.5))
                    path.addLine(to: CGPoint(x: width, y: 110.5))
                }
                .stroke(ink.strong.opacity(0.3), lineWidth: 1)
                Self.ellipse(center: center, radiusX: radiusX, radiusY: radiusY, to: 1)
                    .stroke(ink.strong.opacity(0.22), style: StrokeStyle(lineWidth: 2, dash: [1, 3]))
                // Only while the sun is up: before sunrise and after sunset the path stays dotted.
                if let progress, progress > 0, progress < 1 {
                    let angle = Double.pi * (1 - progress)
                    let sun = CGPoint(x: center.x + radiusX * cos(angle), y: center.y - radiusY * sin(angle))
                    Self.ellipse(center: center, radiusX: radiusX, radiusY: radiusY, to: progress)
                        .stroke(Palette.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    Circle().fill(Palette.orange.opacity(0.25)).frame(width: 24, height: 24).position(sun)
                    Circle().fill(Palette.yellow).frame(width: 14, height: 14).position(sun)
                }
            }
        }
    }

    /// The upper half of an ellipse from the left end, as far as `share` of the way, as a polyline.
    static func ellipse(center: CGPoint, radiusX: CGFloat, radiusY: CGFloat, to share: Double) -> Path {
        Path { path in
            let steps = 96
            for step in 0 ... steps {
                let angle = Double.pi * (1 - share * Double(step) / Double(steps))
                let point = CGPoint(x: center.x + radiusX * cos(angle), y: center.y - radiusY * sin(angle))
                if step == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
        }
    }
}

/// The moon as it looks at an age of the cycle: a pale disc with the unlit part shaded over it.
struct MoonDisc: View {
    /// Share of the lunar cycle: 0 new, 0.5 full.
    let age: Double

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: "#ECEAF5"))
            MoonShadow(age: age).fill(Color(hex: "#2A2740").opacity(0.85))
        }
        .clipShape(Circle())
    }
}

/// The unlit part of the moon. Waxing, the right side is lit; waning, the left.
struct MoonShadow: Shape {
    let age: Double

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let lit = (1 - cos(age * 2 * .pi)) / 2
        // The terminator is a half ellipse whose width follows how much is lit.
        let terminator = radius * abs(1 - 2 * lit)
        let waxing = age < 0.5
        // The shadow's outer edge is the half of the rim on its side.
        let shadowOnLeft = waxing
        var path = Path()
        let steps = 64
        for step in 0 ... steps {
            let angle = -Double.pi / 2 + Double.pi * Double(step) / Double(steps)
            let x = center.x + (shadowOnLeft ? -1 : 1) * radius * cos(angle)
            let point = CGPoint(x: x, y: center.y + radius * sin(angle))
            if step == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        // Back up along the terminator: it bulges into the lit side while less than half is lit.
        let bulgesIntoLit = lit < 0.5
        for step in 0 ... steps {
            let angle = Double.pi / 2 - Double.pi * Double(step) / Double(steps)
            let side: CGFloat = (shadowOnLeft ? -1 : 1) * (bulgesIntoLit ? -1 : 1)
            let point = CGPoint(x: center.x + side * terminator * cos(angle), y: center.y + radius * sin(angle))
            path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}
