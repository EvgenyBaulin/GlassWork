import GlassWorkCore
import SwiftUI

/// Status of the sites and APIs being watched. Checks run in the app; this only shows what they found.
struct EndpointsWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    var initialHover: CGPoint?

    /// When the app wrote the snapshot, which is as current as the checks shown.
    private var now: Date {
        snapshot.date
    }

    private var endpoints: [Endpoint] {
        snapshot.endpoints
    }

    private var isOffline: Bool {
        snapshot.endpointsOffline == true
    }

    private func checks(_ endpoint: Endpoint) -> [EndpointCheck] {
        snapshot.endpointChecks[endpoint.id] ?? []
    }

    /// Nil until the first check: unknown is neither up nor down.
    private func isUp(_ endpoint: Endpoint) -> Bool? {
        checks(endpoint).last?.isUp(expected: endpoint.expectedStatus)
    }

    private var downCount: Int {
        endpoints.count { isUp($0) == false }
    }

    private var upCount: Int {
        endpoints.count { isUp($0) == true }
    }

    private var lastCheck: Date? {
        endpoints.compactMap { checks($0).last?.date }.max()
    }

    /// The one shown in detail: the first that is down, otherwise the first.
    private var selected: Endpoint? {
        endpoints.first { isUp($0) == false } ?? endpoints.first
    }

    private var header: some View {
        WidgetHeader(title: loc("Endpoints"), symbol: "dot.radiowaves.left.and.right", tint: Palette.teal)
    }

    var body: some View {
        if endpoints.isEmpty {
            WidgetEmptyState(
                symbol: "dot.radiowaves.left.and.right",
                title: loc("No endpoints"),
                detail: size == .small ? nil : loc("Add a URL in Settings."),
                tint: Palette.teal
            )
        } else if isOffline, size != .extraLarge {
            offline
        } else {
            switch size {
            case .small: small
            case .medium: medium
            case .large: large
            case .extraLarge: extraLarge
            }
        }
    }

    // MARK: Offline

    /// Checks are paused while this Mac has no connection; the last results stay, dimmed, and nothing is marked down.
    private var offline: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Image(systemName: "wifi.slash").font(.system(size: 22)).foregroundStyle(.secondary)
                Text(loc("Paused — no connection")).font(.system(size: 17, weight: .semibold))
            }
            if size != .small {
                Text(offlineDetail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                ForEach(endpoints.prefix(8)) { statusIcon($0, size: 16) }
            }
            .opacity(0.55)
            Spacer(minLength: 0)
        }
    }

    private var offlineDetail: String {
        let summary = "\(upCount)/\(endpoints.count)"
        guard let lastCheck else { return loc("Checks are paused until the Mac is back online.") }
        let time = lastCheck.formatted(date: .omitted, time: .shortened)
        return loc("Checks are paused until the Mac is back online. Last results: \(summary) up at \(time).")
    }

    // MARK: Sizes

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Text(verbatim: "\(upCount)/\(endpoints.count)").font(.widgetFigure(30))
            if downCount > 0 {
                Text(loc("\(downCount) down")).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.red.asText)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                ForEach(endpoints.prefix(8)) { statusIcon($0, size: 16) }
            }
        }
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                header
                Text(verbatim: "\(upCount)/\(endpoints.count)").font(.widgetFigure(40))
                if downCount > 0 {
                    Text(loc("\(downCount) down"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.red.asText)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ForEach(endpoints.prefix(5)) { statusIcon($0, size: 16) }
                }
            }
            .frame(width: 112, alignment: .leading)
            VStack(spacing: 7) {
                ForEach(endpoints.prefix(3)) { row($0, bars: 12, barWidth: 1.833, barGap: 2) }
                Spacer(minLength: 0)
            }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                header
                Spacer()
                if let lastCheck {
                    Text(loc("Checked \(lastCheck.formatted(date: .omitted, time: .shortened))"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "\(upCount)/\(endpoints.count)").font(.widgetFigure(40))
                Text(loc("up · \(downCount) down"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle((downCount > 0 ? Palette.red : Palette.green).asText)
            }
            Divider()
            ForEach(endpoints.prefix(5)) { row($0, bars: 12, barWidth: 3.5, barGap: 2) }
            Spacer(minLength: 0)
            if let interval = endpoints.first?.interval {
                Text(loc("Every \(Int(interval)) s · bars = last 12 response times"))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var extraLarge: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    header
                    Spacer()
                    Text(loc("\(upCount)/\(endpoints.count) up · \(downCount) down"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle((downCount > 0 ? Palette.red : Palette.green).asText)
                }
                ForEach(endpoints.prefix(5)) { endpoint in
                    row(endpoint, bars: 12, barWidth: 3.5, barGap: 2)
                        .padding(.horizontal, 8)
                        .frame(height: 50)
                        .background(
                            endpoint.id == selected?.id
                                ? (isUp(endpoint) == false
                                    ? AnyShapeStyle(Palette.red.opacity(0.12)) : AnyShapeStyle(.quaternary))
                                : AnyShapeStyle(.clear),
                            in: .rect(cornerRadius: 12)
                        )
                }
                Spacer(minLength: 0)
                if isOffline {
                    Text(loc("Paused — no connection"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else if let interval = endpoints.first?.interval {
                    let time = lastCheck.map { $0.formatted(date: .omitted, time: .standard) } ?? "—"
                    Text(loc("Checks every \(Int(interval)) s · last \(time)"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 364, alignment: .leading)
            Divider()
            if let selected {
                details(selected)
            }
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func statusIcon(_ endpoint: Endpoint, size: CGFloat) -> some View {
        switch isUp(endpoint) {
        case true: Image("StatusOk", bundle: .module).resizable().frame(width: size, height: size)
        case false: Image("StatusFail", bundle: .module).resizable().frame(width: size, height: size)
        default: Image(systemName: "circle.dotted").font(.system(size: size)).foregroundStyle(.secondary)
        }
    }

    private func name(_ endpoint: Endpoint) -> String {
        let host = endpoint.url.host() ?? endpoint.url.absoluteString
        let path = endpoint.url.path()
        return path == "/" || path.isEmpty ? host : host + path
    }

    private func row(_ endpoint: Endpoint, bars: Int, barWidth: CGFloat, barGap: CGFloat) -> some View {
        HStack(spacing: 8) {
            statusIcon(endpoint, size: 15)
            VStack(alignment: .leading, spacing: 1) {
                Text(name(endpoint)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(detail(endpoint))
                    .font(.system(size: 11))
                    .foregroundStyle(isUp(endpoint) == false ? Palette.red.asText : .secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            ResponseBars(
                checks: Array(checks(endpoint).suffix(bars)),
                expected: endpoint.expectedStatus,
                barWidth: barWidth,
                gap: barGap
            )
        }
    }

    /// `200 · Up since 8:12 AM · 182 ms`, or `503 · Down since 10:05 AM`.
    private func detail(_ endpoint: Endpoint) -> String {
        guard let last = checks(endpoint).last, let healthy = isUp(endpoint) else { return loc("Not checked yet") }
        var parts = [last.status.map(String.init) ?? loc("No answer")]
        if let since = snapshot.endpointStats?[endpoint.id]?.since {
            parts.append(Self.since(since, isUp: healthy, now: now))
        }
        if healthy, let milliseconds = last.milliseconds {
            parts.append("\(Int(milliseconds.rounded())) ms")
        }
        return parts.joined(separator: " · ")
    }

    static func since(_ date: Date, isUp: Bool, now: Date) -> String {
        if isUp, now.timeIntervalSince(date) >= 86400 {
            return loc("Up \(CompactDuration.localized(now.timeIntervalSince(date)))")
        }
        let time = date.formatted(date: .omitted, time: .shortened)
        return isUp ? loc("Up since \(time)") : loc("Down since \(time)")
    }

    // MARK: Details

    private func details(_ endpoint: Endpoint) -> some View {
        let stats = snapshot.endpointStats?[endpoint.id]
        let healthy = isUp(endpoint)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                statusIcon(endpoint, size: 18)
                Text(name(endpoint)).font(.system(size: 16, weight: .semibold)).lineLimit(1)
            }
            Text(stateLine(endpoint, stats: stats))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(healthy == false ? Palette.red.asText : .secondary)
                .lineLimit(1)
                .padding(.top, 10)
            HStack {
                Text(loc("Response time · 24 h").uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.44)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: "ms").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            .padding(.top, 14)
            DayBars(bars: stats?.bars ?? [], initialHover: initialHover)
                .frame(height: 70)
                .padding(.top, 8)
            HStack {
                Text(loc("24 h ago"))
                Spacer()
                Text(loc("now"))
            }
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
            .padding(.top, 4)
            chips(stats)
                .padding(.top, 14)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Link(destination: endpoint.url) { button(loc("Open"), tint: Palette.blue) }.buttonStyle(.plain)
                WidgetActionButton(action: .checkEndpoints) { button(loc("Check now"), tint: nil) }
                Spacer(minLength: 4)
                Text(loc("Expected \(endpoint.expectedStatus) · timeout \(Int(endpoint.timeout)) s"))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }

    private func stateLine(_ endpoint: Endpoint, stats: EndpointStats?) -> String {
        if isOffline { return loc("Paused — no connection") }
        guard let last = checks(endpoint).last, let healthy = isUp(endpoint) else { return loc("Not checked yet") }
        var line = last.status.map { "HTTP \($0)" } ?? loc("No answer")
        if let since = stats?.since {
            line += " · " + Self.since(since, isUp: healthy, now: now)
            if !healthy {
                line += " (\(CompactDuration.localized(now.timeIntervalSince(since))))"
            }
        }
        return line
    }

    private func chips(_ stats: EndpointStats?) -> some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                chip(loc("Uptime 24 h"), percent(stats?.uptimeDay), tint: uptimeTint(stats?.uptimeDay))
                chip(loc("Uptime 7 d"), percent(stats?.uptimeWeek), tint: uptimeTint(stats?.uptimeWeek))
            }
            GridRow {
                chip(loc("Average"), milliseconds(stats?.averageMilliseconds), tint: nil)
                chip(loc("p95"), milliseconds(stats?.p95Milliseconds), tint: nil)
            }
        }
    }

    /// Under 99% is worth a second look.
    private func uptimeTint(_ value: Double?) -> Color? {
        (value ?? 1) < 0.99 ? Palette.orange : nil
    }

    private func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0 * 100) } ?? "—"
    }

    private func milliseconds(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded())) ms" } ?? "—"
    }

    private func chip(_ title: String, _ value: String, tint: Color?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint.map { AnyShapeStyle($0.asText) } ?? AnyShapeStyle(.primary))
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12))
    }

    private func button(_ title: String, tint: Color?) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .widgetSolid(tint, in: .capsule)
    }
}

/// The last few response times of one endpoint, newest at the right. A failed check is a short red bar.
struct ResponseBars: View {
    let checks: [EndpointCheck]
    let expected: Int
    let barWidth: CGFloat
    let gap: CGFloat

    private static let height: CGFloat = 22

    var body: some View {
        let slowest = max(checks.compactMap(\.milliseconds).max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: gap) {
            ForEach(Array(checks.enumerated()), id: \.offset) { _, check in
                let healthy = check.isUp(expected: expected)
                let fraction = check.milliseconds.map { max($0 / slowest, 0.4) } ?? 0.4
                RoundedRectangle(cornerRadius: barWidth / 2)
                    .fill(healthy ? Palette.green : Palette.red)
                    .frame(width: barWidth, height: Self.height * fraction)
            }
        }
        .frame(height: Self.height, alignment: .bottom)
    }
}

/// The last 24 hours of one endpoint in half-hour bars. Hovering one shows its time and response.
struct DayBars: View {
    let bars: [EndpointStats.Bar]
    var initialHover: CGPoint?

    var body: some View {
        let slowest = max(bars.compactMap(\.milliseconds).max() ?? 1, 1)
        GeometryReader { proxy in
            let pitch = proxy.size.width / CGFloat(max(bars.count, 1))
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color(bar))
                        .frame(width: pitch - 2, height: height(bar, slowest: slowest, full: proxy.size.height))
                        .frame(width: pitch, alignment: .leading)
                        .opacity(bar.milliseconds == nil && !bar.isDown ? 0 : 1)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .hoverReadout(initialHover: initialHover) { point, size in
                guard !bars.isEmpty, point.x >= 0, point.x < size.width else { return nil }
                let index = min(Int(point.x / (size.width / CGFloat(bars.count))), bars.count - 1)
                let bar = bars[index]
                let hoursAgo = Double(bars.count - 1 - index) / 2
                return [HoverRow(
                    title: hoursAgo == 0 ? loc("now") : loc("\(hoursAgo.formatted()) h ago"),
                    value: bar.isDown ? loc("Down") : bar.milliseconds.map { "\(Int($0.rounded())) ms" } ?? "—",
                    color: color(bar)
                ).tooltipRow]
            }
        }
    }

    private func color(_ bar: EndpointStats.Bar) -> Color {
        if bar.isDown { return Palette.red }
        return bar.isSlow ? Palette.orange : Palette.green
    }

    private func height(_ bar: EndpointStats.Bar, slowest: Double, full: CGFloat) -> CGFloat {
        if bar.isDown { return full * 0.12 }
        return full * max((bar.milliseconds ?? 0) / slowest, 0.1)
    }
}
