import GlassWorkCore
import SwiftUI

/// The Rates page: which pairs to show and in what order, which one goes in the menu bar, how the numbers read,
/// and which services answer for them.
struct RatesSettingsContent: View {
    @Binding var settings: RatesSettings
    var snapshot = RatesSnapshot()
    /// Services that did not answer last time.
    var failed: Set<RateSource> = []
    var locale = Locale.current
    var timeZone = TimeZone.current
    @State private var base = "USD"
    @State private var quote = "EUR"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            pairs
            add
            display
            sources
            Text(footnote)
                .font(.system(size: 11))
                .foregroundStyle(PageStyle.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footnote: String {
        loc(
            """
            Each pair is priced by the one service that publishes it. \
            Rates are fetched while the Rates module is in the menu bar or its panel is open.
            """
        )
    }

    // MARK: Pairs

    private var pairs: some View {
        SettingsGroup(loc("Pairs")) {
            if settings.pairs.isEmpty {
                SettingsRow(loc("No pairs yet."), caption: loc("Add one below to see it in the menu bar."))
            }
            KeyboardNavigationRows(Array(settings.pairs.enumerated()), id: \.element) { index, pair in
                if index > 0 {
                    SettingsDivider()
                }
                SettingsRow(pair.id, caption: caption(of: pair)) {
                    HStack(spacing: 4) {
                        iconButton(
                            "menubar.rectangle", help: loc("Show in the menu bar"),
                            isOn: settings.shownPair == pair
                        ) { settings.barPair = pair }
                        iconButton("chevron.up", help: loc("Move up"), isDisabled: index == 0) {
                            settings.move(pair, by: -1)
                        }
                        iconButton(
                            "chevron.down", help: loc("Move down"),
                            isDisabled: index == settings.pairs.count - 1
                        ) { settings.move(pair, by: 1) }
                        iconButton("minus.circle", help: loc("Remove")) { settings.remove(pair) }
                    }
                }
            }
        }
    }

    private func caption(of pair: RatePair) -> String {
        let name = pair.source.map(Self.name) ?? loc("No service has this pair")
        guard let known = snapshot.quote(for: pair) else { return name }
        let value = Format.exchangeRate(known.value, digits: settings.decimalPlaces, locale: locale)
        return "\(name) · \(value)"
    }

    private func iconButton(
        _ symbol: String,
        help: String,
        isOn: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isOn ? Color.white : Color.primary.opacity(isDisabled ? 0.3 : 0.75))
                .frame(width: 26, height: 24)
                .background(
                    isOn ? AnyShapeStyle(SetupStyle.selection) : AnyShapeStyle(PageStyle.button),
                    in: .rect(cornerRadius: 8)
                )
                .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(help)
    }

    // MARK: Add

    private var candidate: RatePair {
        RatePair(base: base, quote: quote)
    }

    private var canAdd: Bool {
        candidate.source != nil && !settings.pairs.contains(candidate)
    }

    private var addCaption: String? {
        if candidate.source == nil {
            return loc("No service has this pair")
        }
        return settings.pairs.contains(candidate) ? loc("Already on the list") : nil
    }

    private var add: some View {
        SettingsGroup(loc("Add a pair")) {
            SettingsRow(loc("Pair"), caption: addCaption, systemImage: "plus.circle") {
                HStack(spacing: 8) {
                    SettingsPopUp(Self.currencyChoices, selection: $base)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11))
                        .foregroundStyle(PageStyle.caption)
                    SettingsPopUp(Self.currencyChoices, selection: $quote)
                    SettingsButton(loc("Add"), kind: .primary) { settings.add(candidate) }
                        .disabled(!canAdd)
                        .opacity(canAdd ? 1 : 0.4)
                }
            }
        }
    }

    private static var currencyChoices: [(value: String, title: String)] {
        RateSource.currencies.map { ($0, $0) }
    }

    // MARK: Display

    private var display: some View {
        SettingsGroup(loc("Display")) {
            SettingsToggleRow(
                loc("Monochrome day change in the menu bar"),
                caption: loc("Draws the change in the bar's own colour instead of green and red"),
                isOn: $settings.isMonochrome,
                systemImage: "circle.lefthalf.filled"
            )
            SettingsDivider()
            SettingsRow(
                loc("Decimal places"),
                caption: loc("Auto drops them from big numbers"),
                systemImage: "textformat.123"
            ) {
                SettingsPopUp(
                    [(0, loc("Auto"))] + RatesSettings.decimalChoices.map { ($0, "\($0)") },
                    selection: Binding(
                        get: { settings.decimalPlaces ?? 0 },
                        set: { settings.decimalPlaces = $0 == 0 ? nil : $0 }
                    )
                )
            }
        }
    }

    // MARK: Sources

    private var sources: some View {
        SettingsGroup(loc("Sources")) {
            KeyboardNavigationRows(Array(RateSource.allCases.enumerated()), id: \.element) { index, source in
                if index > 0 {
                    SettingsDivider()
                }
                let count = settings.pairs.filter { $0.source == source }.count
                SettingsRow(
                    Self.name(source),
                    caption: "\(Self.detail(source)) · \(loc("Pairs: \(count)")) · \(Self.every(source))",
                    systemImage: Self.symbol(source)
                ) {
                    status(of: source, count: count)
                }
            }
        }
    }

    @ViewBuilder
    private func status(of source: RateSource, count: Int) -> some View {
        if count == 0 {
            Text(loc("Not used")).font(.system(size: 12)).foregroundStyle(PageStyle.caption)
        } else if failed.contains(source) {
            Text(loc("Not answering")).font(.system(size: 12)).foregroundStyle(PageStyle.red)
        } else {
            Text(loc("Working")).font(.system(size: 12)).foregroundStyle(PageStyle.green)
        }
    }

    static func name(_ source: RateSource) -> String {
        switch source {
        case .cbr: loc("Bank of Russia")
        case .frankfurter: loc("European Central Bank")
        case .coinGecko: loc("CoinGecko")
        }
    }

    static func detail(_ source: RateSource) -> String {
        switch source {
        case .cbr: loc("Rubles, set once a day")
        case .frankfurter: loc("Major currencies, via Frankfurter")
        case .coinGecko: loc("Bitcoin and Ether")
        }
    }

    static func every(_ source: RateSource) -> String {
        let minutes = Int(source.refreshInterval / 60)
        return loc("Every \(minutes) min")
    }

    private static func symbol(_ source: RateSource) -> String {
        switch source {
        case .cbr: "rublesign.circle"
        case .frankfurter: "eurosign.circle"
        case .coinGecko: "bitcoinsign.circle"
        }
    }
}

/// The page in the app: the pairs and options from the settings, the values and service health from the store.
public struct RatesSettingsPane: View {
    private let store: SettingsStore
    private let rates: RatesStore

    public init(store: SettingsStore, rates: RatesStore) {
        self.store = store
        self.rates = rates
    }

    public var body: some View {
        SettingsPageScroll {
            RatesSettingsContent(
                settings: Binding(
                    get: { store.settings.rates },
                    set: { value in store.update { $0.rates = value } }
                ),
                snapshot: rates.snapshot,
                failed: rates.failedSources
            )
        }
    }
}
