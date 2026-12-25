import GlassWorkCore
import SwiftUI

extension RateSource {
    var title: String {
        switch self {
        case .cbr: loc("CBR")
        case .frankfurter: loc("ECB")
        case .coinGecko: "CoinGecko"
        }
    }
}

/// Every configured pair with its day change and chart, or the list of pairs.
struct RatesPanel: View {
    let store: RatesStore
    @State private var isEditing = false
    @State private var hovered: RatePair?

    var body: some View {
        PanelFrame(
            module: .rates,
            subtitle: subtitle,
            footerTitle: isEditing ? loc("Done") : loc("Edit pairs"),
            footerAction: { isEditing.toggle() }
        ) {
            if isEditing {
                RatePairsEditor(store: store)
            } else {
                banner
                pairs
            }
        }
    }

    private var subtitle: String {
        guard let date = store.snapshot.updatedAt else { return "" }
        return loc("Updated \(date.timeText)")
    }

    @ViewBuilder
    private var banner: some View {
        if store.isStale {
            let date = store.snapshot.updatedAt?.formatted(.dateTime.weekday().day().month().hour().minute().regional)
            PanelBanner(
                symbol: "icloud.slash",
                title: loc("You’re offline"),
                message: date.map { loc("Rates from \($0)") } ?? loc("No saved rates yet"),
                actionTitle: loc("Retry"),
                action: retry
            )
        } else if !store.failedSources.isEmpty {
            PanelBanner(
                symbol: "exclamationmark.triangle",
                title: failureTitle,
                message: loc("Will retry in 5 min"),
                actionTitle: loc("Retry"),
                action: retry
            )
        }
    }

    private var failureTitle: String {
        let names = store.failedSources.map(\.title).sorted()
        return names.count == 1
            ? loc("\(names[0]) is not responding")
            : loc("Not responding: \(names.joined(separator: ", "))")
    }

    @ViewBuilder
    private var pairs: some View {
        if store.snapshot.quotes.isEmpty, store.status == .loading || store.status == .idle {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 40)
        } else {
            // Rows reach past the content edge by their padding, so their text lines up with the rest of the panel.
            VStack(spacing: 4) {
                KeyboardNavigationRows(Array(store.settings.pairs.enumerated()), id: \.element.id) { index, pair in
                    let isShown = store.settings.shownPair == pair
                    RateRow(
                        pair: pair,
                        quote: store.snapshot.quote(for: pair),
                        isStale: store.isStale,
                        isUnavailable: store.isUnavailable(pair),
                        isShown: isShown,
                        digits: store.settings.digits(for: pair),
                        settings: store.settings
                    )
                    .background(.white.opacity(isShown ? 0.08 : 0), in: .rect(cornerRadius: 10))
                    .overlay(alignment: .top) {
                        if index > 0 {
                            Rectangle().fill(.white.opacity(0.08)).frame(height: 1).padding(.horizontal, 6)
                                .offset(y: -4)
                        }
                    }
                    .onHover { hovered = $0 ? pair : hovered == pair ? nil : hovered }
                    .zIndex(hovered == pair ? 1 : 0)
                }
            }
            .padding(.horizontal, -6)
            .padding(.vertical, -6)
        }
    }

    private func retry() {
        Task { await store.retry() }
    }
}

/// One pair: name and source, a chart that answers to the cursor, the value and its day change.
struct RateRow: View {
    let pair: RatePair
    let quote: RateQuote?
    var isStale = false
    var isUnavailable = false
    /// The pair the menu bar shows, marked with a pin.
    var isShown = false
    var initialHover: Date?
    /// Fixed decimals from Settings; nil is automatic.
    var digits: Int?
    var settings = RatesSettings()

    private var isOld: Bool {
        isStale || isUnavailable
    }

    private var tint: Color {
        guard let quote, !isStale else { return Palette.gray }
        return quote.isUp ? Palette.green : Palette.red
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(settings.title(for: pair)).font(.system(size: 13, weight: .semibold))
                    if isShown {
                        PanelGlyph(kind: .pin, box: 12).help(loc("Shown in the menu bar"))
                    }
                }
                Text(pair.source?.title ?? "—").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .frame(width: 110, alignment: .leading)
            middle.frame(width: 84).padding(.top, 2)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(isUnavailable ? "—" : quote.map { Format.exchangeRate($0.value, digits: digits) } ?? "—")
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                change
            }
        }
        .frame(height: 36, alignment: .top)
        .opacity(isStale ? 0.7 : 1)
        .padding(.vertical, 6)
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private var middle: some View {
        if isUnavailable {
            Text(loc("Source unavailable")).font(.system(size: 11)).foregroundStyle(Palette.orange.asText).lineLimit(1)
        } else if let quote, settings.history(of: quote).count > 1 {
            InteractiveChart(
                series: [series(quote), changeSeries(quote)],
                domain: ItemContent.padded(settings.history(of: quote).map(\.value)),
                height: 30,
                tooltipDate: .dateTime.day().month(),
                initialHover: initialHover
            )
        } else {
            // Keeps the columns in place for a pair that has only one value so far.
            Color.clear.frame(height: 30)
        }
    }

    @ViewBuilder
    private var change: some View {
        if settings.changeMode == .hidden {
            EmptyView()
        } else if let quote, !isOld {
            HStack(spacing: 3) {
                Image(systemName: quote.isUp ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(changeText(quote))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(tint.asText)
                    .lineLimit(1)
            }
        } else {
            Text("—").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func changeText(_ quote: RateQuote) -> String {
        settings.changeText(quote, compact: false) ?? ""
    }

    /// Change against the previous day, in the readout only. The first day has none.
    private func changeSeries(_ quote: RateQuote) -> ChartSeries {
        ChartSeries(
            id: "\(pair.id).change",
            title: loc("vs prev. day"),
            color: tint,
            points: quote.dayChanges,
            isPlotted: false,
            format: { $0.isNaN ? "—" : Format.signedPercent($0) }
        )
    }

    private func series(_ quote: RateQuote) -> ChartSeries {
        var history = History<Double>(capacity: max(settings.history(of: quote).count, 1))
        for point in settings.history(of: quote) {
            history.append(point.value, at: point.date)
        }
        return ChartSeries(
            id: pair.id,
            title: pair.id,
            color: tint,
            points: history.points,
            format: { Format.exchangeRate($0, digits: digits) }
        )
    }
}

/// Reorder, remove and add pairs, and choose the one in the menu bar.
struct RatePairsEditor: View {
    let store: RatesStore
    @State private var text = ""
    @Environment(\.panelActions) private var actions

    private static let rowHeight: CGFloat = 26

    private var typed: RatePair? {
        RatePair(parsing: text)
    }

    private var canAdd: Bool {
        guard let typed else { return false }
        return typed.source != nil && !store.settings.pairs.contains(typed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelSection(title: loc("Pairs · drag to reorder"), caption: loc("In menu bar")) {
                List {
                    ForEach(store.settings.pairs) { pair in
                        row(pair)
                            .keyboardNavigationItem(
                                pair.id,
                                activate: { actions.updateSettings { $0.rates.barPair = pair } }
                            )
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    .onMove(perform: move)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(height: min(CGFloat(store.settings.pairs.count) * Self.rowHeight, 182))
            }
            PanelSection(title: loc("Add a pair")) {
                HStack {
                    TextField("GBP/RUB", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(add)
                    Button(loc("Add"), action: add)
                        .buttonStyle(.borderedProminent)
                        .disabled(!canAdd)
                }
                validation
            }
        }
    }

    @ViewBuilder
    private var validation: some View {
        if let typed, !text.isEmpty {
            if store.settings.pairs.contains(typed) {
                Text(loc("Already in the list")).foregroundStyle(.secondary).font(.system(size: 11))
            } else if let source = typed.source {
                Text("✓ \(typed.id) · \(source.title)").foregroundStyle(Palette.green.asText).font(.system(size: 11))
            } else {
                Text(loc("No source publishes this pair")).foregroundStyle(Palette.orange.asText)
                    .font(.system(size: 11))
            }
        } else {
            Text(loc("Fiat: CBR, ECB · Crypto: CoinGecko")).foregroundStyle(.tertiary).font(.system(size: 11))
        }
    }

    private func row(_ pair: RatePair) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal").font(.system(size: 11)).foregroundStyle(.tertiary)
            Text(store.settings.title(for: pair)).font(.system(size: 13, weight: .semibold))
            Text(pair.source?.title ?? "—").font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Button {
                actions.updateSettings { $0.rates.barPair = pair }
            } label: {
                let isShown = store.settings.shownPair == pair
                Image(systemName: isShown ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isShown ? Palette.blue : .secondary)
            }
            .buttonStyle(.plain)
            .help(loc("Show in the menu bar"))
            Button {
                actions.updateSettings { $0.rates.pairs.removeAll { $0 == pair } }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(loc("Remove"))
        }
    }

    private func add() {
        guard canAdd, let typed else { return }
        actions.updateSettings { $0.rates.pairs.append(typed) }
        text = ""
    }

    private func move(from source: IndexSet, to destination: Int) {
        actions.updateSettings { $0.rates.pairs.move(fromOffsets: source, toOffset: destination) }
    }
}
