import GlassWorkCore
import SwiftUI

/// Download and upload speeds with a mirrored graph; connection details on the larger sizes.
///
/// Positions are the widget's own: the content area starts 16 pt in, and the layout notes below use coordinates
/// measured from the widget's corner, so `place` takes those and removes the margin.
struct NetworkWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    var chartHover: Date?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetSlack) private var slack

    private var ink: WidgetInk { WidgetInk(scheme: scheme) }
    private var rule: Color { scheme == .dark ? ink.divider : ink.plate }

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")

    private var details: WidgetNetwork { snapshot.networkDetails ?? WidgetNetwork() }
    private var display: HardwareDisplayOptions { snapshot.displayOptions(.network) }
    private var usesBits: Bool { details.usesBits ?? (display.values.choice(
        ItemOption.rateUnit,
        default: RateUnit.bytes
    ) == .bits) }
    private var direction: NetworkDirection { display.values.choice(ItemOption.networkDirection, default: .both) }
    private var graphStart: String { loc("\(Int((display.period ?? 300) / 60)) min ago") }
    private var isCompact: Bool { size == .small || size == .medium }

    var body: some View {
        if snapshot.network?.isOffline == true {
            NetworkOfflineWidget(size: size, snapshot: snapshot)
        } else {
            ZStack(alignment: .topLeading) {
                if isCompact {
                    compactHeader
                } else {
                    NetworkLargeHeader(
                        note: linkTitle, right: size == .extraLarge ? 364 + half : 348 + wider
                    )
                }
                switch size {
                case .small: small
                case .medium: medium
                case .large: large
                case .extraLarge: extraLarge
                }
            }
        }
    }

    // MARK: Sizes

    // The coordinates are the design's. What a widget has more or less room than that is `slack`: the graph takes
    // it up, and what sits below or to the right of the graph moves with it.

    /// The change of width, and half of it for the two columns of the extra large size.
    private var wider: CGFloat { slack.width }
    private var half: CGFloat { slack.width / 2 }

    /// The change of height, held to what a graph can lose before it stops being one.
    private func graph(_ height: CGFloat, least: CGFloat) -> CGFloat {
        max(height + slack.height, least)
    }

    /// How far what sits below the graph moves: as far as the graph changed.
    private func shift(_ height: CGFloat, least: CGFloat) -> CGFloat {
        graph(height, least: least) - height
    }

    @ViewBuilder
    private var small: some View {
        figure(.download, x: 16, y: 32, number: 30, arrowY: 41)
        figure(.upload, x: 16, y: 72, number: 30, arrowY: 81)
        chart(details.minute, height: graph(34, least: 14), bars: 13).place(16, 122, width: 138 + wider)
    }

    @ViewBuilder
    private var medium: some View {
        let lift = shift(124, least: 60)
        figure(.download, x: 16, y: 40, number: 30, arrowY: 49)
        figure(.upload, x: 16, y: 90, number: 30, arrowY: 99)
        chart(details.minute, height: graph(124, least: 60), bars: 16).place(
            178 + wider / 2,
            18,
            width: 170 + wider / 2
        )
        axis(loc("1 min"), loc("Now"), left: 178 + wider / 2, right: 348 + wider, y: 140 + lift)
    }

    @ViewBuilder
    private var large: some View {
        let lift = shift(120, least: 60)
        caption(loc("Download"), x: 16, y: 58)
        figure(.download, x: 16, y: 74, number: 30, arrowY: 83)
        caption(loc("Upload"), x: 190 + half, y: 58)
        figure(.upload, x: 190 + half, y: 74, number: 30, arrowY: 83)
        chart(details.longer, height: graph(120, least: 60), bars: 31).place(16, 124, width: 332 + wider)
        axis(graphStart, loc("Now"), left: 16, right: 348 + wider, y: 250 + lift)
        Rectangle().fill(rule).frame(height: 1).place(16, 272 + lift, width: 332 + wider)
        fact(loc("Local IP"), details.localIP ?? "—", x: 16, y: 284 + lift, width: 332 + wider)
        fact(loc("Today"), todayText, x: 16, y: 310 + lift, width: 332 + wider)
        fact(loc("Peak today"), peakText, x: 16, y: 336 + lift, width: 332 + wider)
    }

    @ViewBuilder
    private var extraLarge: some View {
        let lift = shift(190, least: 80)
        Rectangle().fill(rule).frame(width: 1, height: 350 + slack.height).place(380 + half, 16)
        caption(loc("Download"), x: 16, y: 58)
        figure(.download, x: 16, y: 74, number: 34, arrowY: 84.2)
        caption(loc("Upload"), x: 196 + half / 2, y: 58)
        figure(.upload, x: 196 + half / 2, y: 74, number: 34, arrowY: 84.2)
        chart(details.longer, height: graph(190, least: 80), bars: 33).place(16, 130, width: 348 + half)
        axis(graphStart, loc("Now"), left: 16, right: 364 + half, y: 330 + lift)
        Text(
            usesBits
                ? loc("Bits per second. Settings can switch to bytes.")
                : loc("Bytes per second. Settings can switch to bits.")
        )
        .font(.system(size: 11)).foregroundStyle(ink.faint).place(16, 350 + lift)
        caption(loc("Connection"), x: 398 + half, y: 22)
        if let apps = details.apps {
            ForEach(Array(connectionRows.enumerated()), id: \.offset) { index, row in
                fact(row.title, row.value, x: 398 + half, y: 42 + CGFloat(index) * 24, width: 346 + half)
            }
            Rectangle().fill(rule).frame(height: 1).place(398 + half, 170, width: 346 + half)
            caption(loc("Using the network now"), x: 398 + half, y: 182)
            if apps.isEmpty {
                Text(loc("Nothing is using the network"))
                    .font(.system(size: 12)).foregroundStyle(ink.normal).place(398 + half, 205)
            }
            ForEach(Array(apps.prefix(3).enumerated()), id: \.offset) { index, app in
                appRow(app, x: 398 + half, y: 204 + CGFloat(index) * 42, width: 346 + half)
            }
        } else {
            // Until two reads of the apps can be compared, the Connection rows take the room of the apps block:
            // they keep the design's first position and are spread 44 pt apart instead of 24.
            ForEach(Array(connectionRows.enumerated()), id: \.offset) { index, row in
                fact(row.title, row.value, x: 398 + half, y: 42 + CGFloat(index) * 44, width: 346 + half)
            }
        }
        Text(loc("No public IP lookup: this widget never contacts a server."))
            .font(.system(size: 11)).foregroundStyle(ink.faint).place(398 + half, 342 + slack.height, width: 346 + half)
    }

    // MARK: Parts

    private enum Direction { case download, upload }

    @ViewBuilder
    private var compactHeader: some View {
        Image("NetworkHeaderGlyph", bundle: .module).widgetAccentable().place(16 + 1.52, 14 + 1.52)
        Text(loc("Network").uppercased())
            .font(.system(size: 11, weight: .semibold)).tracking(0.44)
            .foregroundStyle(networkHeaderTint(scheme)).widgetAccentable().place(34, 13)
    }

    private func caption(_ title: String, x: CGFloat, y: CGFloat) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10.5, weight: .semibold)).tracking(0.63)
            .foregroundStyle(ink.strong.opacity(0x8C / 255)).place(x, y)
    }

    private func figure(
        _ direction: Direction, x: CGFloat, y: CGFloat, number: CGFloat, arrowY: CGFloat
    ) -> some View {
        let value = direction == .download ? snapshot.network?.download : snapshot.network?.upload
        let parts = Format.rateParts(value ?? 0, bits: usesBits)
        return ZStack(alignment: .topLeading) {
            Image(systemName: direction == .download ? "arrow.down" : "arrow.up")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ink.strong)
                .widgetAccentable().place(x, arrowY)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(parts.value)
                    .font(.system(size: number, weight: .heavy, design: .rounded)).monospacedDigit()
                    .foregroundStyle(ink.strong)
                    .frame(height: number + 5)
                Text(parts.unit).font(.system(size: 12)).foregroundStyle(ink.normal)
            }
            .lineLimit(1).place(x + 18, y)
        }
        .opacity(
            (direction == .download && self.direction == .upload) ||
                (direction == .upload && self.direction == .download) ? 0 : 1
        )
    }

    private func fact(_ title: String, _ value: String, x: CGFloat, y: CGFloat, width: CGFloat) -> some View {
        HStack {
            Text(title).foregroundStyle(ink.normal)
            Spacer(minLength: 8)
            Text.arrows(value).fontWeight(.medium).monospacedDigit().foregroundStyle(ink.strong)
        }
        .font(.system(size: 12)).lineLimit(1).place(x, y, width: width)
    }

    /// The design's "App icon placeholder": a 24 pt tile with the app's initial, then the name, the speed and a bar
    /// for the app's share of all traffic.
    private func appRow(_ app: AppTraffic, x: CGFloat, y: CGFloat, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Text(verbatim: String(app.name.prefix(1)).uppercased())
                .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .widgetSolid(Self.appTint(app.name), in: .rect(cornerRadius: 6))
                .place(x, y)
            HStack {
                Text(verbatim: app.name).font(.system(size: 13, weight: .medium)).foregroundStyle(ink.strong)
                Spacer(minLength: 8)
                Text(appRate(app.rate)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(ink.strong)
            }
            .lineLimit(1).place(x + 34, y + 1, width: width - 34)
            ThinBar(
                value: app.share, tint: Palette.teal,
                readout: [HoverRow(
                    title: app.name,
                    value: "\(appRate(app.rate)) · \(Int((app.share * 100).rounded()))%",
                    color: Palette.teal
                )]
            )
            .place(x + 34, y + 22, width: width - 34)
        }
    }

    /// "2.8 MB/s", "240 KB/s": the figures' rounding, so a row reads like the speeds above it.
    private func appRate(_ value: Double) -> String {
        let parts = Format.rateParts(value, bits: usesBits)
        return "\(parts.value) \(parts.unit)"
    }

    /// The design's tile colours, picked by the name so an app keeps its colour when the order changes.
    static func appTint(_ name: String) -> Color {
        let tints = [Palette.pink, Palette.blue, Palette.purple]
        let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return tints[sum % tints.count]
    }

    private func axis(_ start: String, _ end: String, left: CGFloat, right: CGFloat, y: CGFloat) -> some View {
        HStack {
            Text(start)
            Spacer(minLength: 0)
            Text(end)
        }
        .font(.system(size: 10)).foregroundStyle(ink.faint).place(left, y, width: right - left)
    }

    /// The design draws one bar every 10.6 pt, 7.5 pt wide, with both directions on one scale.
    @ViewBuilder private func chart(_ history: WidgetRateHistory, height: CGFloat, bars: Int) -> some View {
        if display.showsHistory {
            InteractiveChart(
                series: [
                    ChartSeries(
                        id: "download", title: loc("Download"), color: Palette.teal,
                        points: direction == .upload ? [] : Self.bucketed(history.download, count: bars),
                        format: rateText
                    ),
                    ChartSeries(
                        id: "upload", title: loc("Upload"), color: Palette.blue,
                        points: direction == .download ? [] : Self.bucketed(history.upload, count: bars),
                        format: rateText
                    ),
                ],
                mirrored: true,
                height: height,
                style: .bars(width: 7.5),
                sharedScale: true,
                initialHover: chartHover
            )
        }
    }

    /// At most `count` points, evenly spaced from the first reading to the last: consecutive readings are averaged,
    /// so every bar stands for the same stretch of time and none overlaps its neighbour.
    static func bucketed(_ points: [History<Double>.Point], count: Int) -> [History<Double>.Point] {
        guard count > 1, points.count > count, let first = points.first?.date, let last = points.last?.date else {
            return points
        }
        let step = last.timeIntervalSince(first) / Double(count - 1)
        return (0 ..< count).map { index in
            let group = points[(index * points.count / count) ..< ((index + 1) * points.count / count)]
            return History<Double>.Point(
                date: first.addingTimeInterval(step * Double(index)),
                value: group.map(\.value).reduce(0, +) / Double(group.count)
            )
        }
    }

    private func rateText(_ value: Double) -> String {
        usesBits ? Format.bitRate(value, style: .precise) : Format.rate(value, style: .precise)
    }

    private var connectionRows: [(title: String, value: String)] {
        [
            (loc("Interface"), interfaceText), (loc("Local IP"), details.localIP ?? "—"),
            (loc("Router"), details.router ?? "—"), (loc("Today"), todayText), (loc("Peak today"), peakText),
        ]
    }

    private var linkTitle: String {
        switch details.link {
        case .wifi: [loc("Wi-Fi"), details.interface].compactMap(\.self).joined(separator: " · ")
        case .ethernet: [loc("Ethernet"), details.interface].compactMap(\.self).joined(separator: " · ")
        case .other, nil: details.interface ?? ""
        }
    }

    private var interfaceText: String {
        guard let interface = details.interface else { return "—" }
        switch details.link {
        case .wifi: return "\(loc("Wi-Fi")) (\(interface))"
        case .ethernet: return "\(loc("Ethernet")) (\(interface))"
        case .other, nil: return interface
        }
    }

    private var todayText: String {
        snapshot.networkUsesSelectedInterface == true ? loc("Not available for this interface") : NetworkWidget
            .totals(details.today)
    }

    private var peakText: String {
        snapshot.networkUsesSelectedInterface == true ? "—" : "↓ \(usesBits ? Format.bitRate(details.today.peakDownload, style: .precise) : Format.rate(details.today.peakDownload, style: .precise))"
    }

    static func totals(_ day: NetworkDay) -> String {
        "↓ \(Format.size(Double(day.received))) · ↑ \(Format.size(Double(day.sent)))"
    }
}

/// Tile, title and the connection on the right, as the large sizes open.
struct NetworkLargeHeader: View {
    let note: String
    /// Where the right-hand note ends, measured from the widget's corner.
    let right: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image("NetworkTileGlyph", bundle: .module)
                .frame(width: 28, height: 28)
                .widgetSolid(Palette.teal, in: .rect(cornerRadius: 7))
                .place(16, 16)
            Text(loc("Network")).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WidgetInk(scheme: scheme).strong).place(54, 21)
            Text(note).font(.system(size: 12)).foregroundStyle(WidgetInk(scheme: scheme).normal).lineLimit(1)
                .place(right - 260, 23, width: 260, alignment: .trailing)
        }
    }
}

/// The heading colour of the small sizes: the accent on dark glass, its deeper shade on light.
func networkHeaderTint(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Palette.teal : Color(hex: "#0F766E")
}

extension View {
    /// Puts a view at `x`, `y` measured from the widget's corner. The content area starts 16 pt in.
    func place(
        _ x: CGFloat, _ y: CGFloat, width: CGFloat? = nil, alignment: Alignment = .leading
    ) -> some View {
        frame(width: width, alignment: alignment).fixedSize(horizontal: width == nil, vertical: true)
            .offset(x: x - 16, y: y - 16)
    }
}

/// No route out: a centred notice, and a tap opens the Network pane of System Settings on the larger sizes.
struct NetworkOfflineWidget: View {
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    @Environment(\.colorScheme) private var scheme

    @Environment(\.widgetSlack) private var slack
    private var isCompact: Bool { size == .small || size == .medium }
    private var width: CGFloat { (size == .extraLarge ? 760 : size == .small ? 170 : 364) + slack.width }
    private var today: NetworkDay? {
        guard let day = snapshot.networkDetails?.today, day.received > 0 || day.sent > 0 else { return nil }
        return day
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isCompact {
                Image("NetworkHeaderGlyph", bundle: .module).widgetAccentable().place(16 + 1.52, 14 + 1.52)
                Text(loc("Network").uppercased())
                    .font(.system(size: 11, weight: .semibold)).tracking(0.44)
                    .foregroundStyle(networkHeaderTint(scheme)).widgetAccentable().place(34, 13)
            } else {
                NetworkLargeHeader(note: loc("Offline"), right: width - 16)
            }
            notice
        }
    }

    /// Where the pieces sit, from the widget's corner.
    private struct Layout {
        let circle: CGFloat
        let circleY: CGFloat
        let titleY: CGFloat
        let detailY: CGFloat
        let titleSize: CGFloat
        let detailSize: CGFloat
        let line: CGFloat
        let box: CGFloat
    }

    private var layout: Layout {
        switch size {
        case .small:
            Layout(
                circle: 34,
                circleY: 61,
                titleY: 103,
                detailY: 123,
                titleSize: 13,
                detailSize: 11,
                line: 14,
                box: 146
            )
        case .medium:
            Layout(
                circle: 34,
                circleY: 34,
                titleY: 76,
                detailY: 96,
                titleSize: 13,
                detailSize: 11,
                line: 14,
                box: 300
            )
        case .large, .extraLarge:
            Layout(
                circle: 52,
                circleY: 126,
                titleY: 190,
                detailY: 213,
                titleSize: 16,
                detailSize: 13,
                line: 18,
                box: 300
            )
        }
    }

    @ViewBuilder
    private var notice: some View {
        if size == .small {
            message
        } else if let url = NetworkWidget.settingsURL {
            Link(destination: url) { message }.buttonStyle(.plain)
        }
    }

    private var message: some View {
        let layout = layout
        let center = width / 2
        return ZStack(alignment: .topLeading) {
            Image(layout.circle == 34 ? "NetworkOfflineSmall" : "NetworkOfflineLarge", bundle: .module)
                .frame(width: layout.circle, height: layout.circle)
                .background(Palette.orange.opacity(0x2E / 255), in: .circle)
                .widgetAccentable()
                .place(center - layout.circle / 2, layout.circleY)
            Text(isCompact ? loc("Offline") : loc("You’re offline"))
                .font(.system(size: layout.titleSize, weight: .semibold))
                .foregroundStyle(WidgetInk(scheme: scheme).strong)
                .place(center - 170, layout.titleY, width: 340, alignment: .center)
            Text(detailText)
                .font(.system(size: layout.detailSize)).foregroundStyle(WidgetInk(scheme: scheme).normal)
                .lineSpacing(layout.line - layout.detailSize * 1.2)
                .multilineTextAlignment(.center)
                .place(center - layout.box / 2, layout.detailY, width: layout.box, alignment: .center)
        }
        // The pieces are wider than the content area, so they hang from its left edge rather than its middle.
        .frame(width: width - 32, alignment: .topLeading)
    }

    private var detailText: String {
        switch size {
        case .small: loc("No network connection")
        case .medium: loc("No network connection. Speeds resume when you reconnect.")
        case .large, .extraLarge:
            if let today {
                loc("Wi-Fi and Ethernet are not connected. Today’s totals are kept: \(NetworkWidget.totals(today)).")
            } else {
                loc("Wi-Fi and Ethernet are not connected.")
            }
        }
    }
}
