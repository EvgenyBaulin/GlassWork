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
    @State private var draggedPair: String?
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
        SettingsGroup(loc("What to show")) {
            if settings.pairs.isEmpty {
                SettingsRow(loc("No pairs yet."), caption: loc("Add one below to see it in the menu bar."))
            }
            KeyboardNavigationRows(Array(settings.pairs.enumerated()), id: \.element) { index, pair in
                if index > 0 {
                    SettingsDivider()
                }
                SettingsRow(settings.title(for: pair), caption: caption(of: pair)) {
                    HStack(spacing: 4) {
                        barButton(isOn: settings.shownPair == pair) { settings.barPair = pair }
                        iconButton("chevron.up", help: loc("Move up"), isDisabled: index == 0) {
                            settings.move(pair, by: -1)
                        }
                        iconButton(
                            "chevron.down", help: loc("Move down"),
                            isDisabled: index == settings.pairs.count - 1
                        ) { settings.move(pair, by: 1) }
                        SettingsPopUp(
                            [(-1, loc("Decimals as for all")), (0, loc("Decimals: auto"))]
                                + RatesSettings.decimalChoices.map { ($0, "\($0)") },
                            selection: Binding(get: { settings.pairDecimals[pair.id] ?? -1 }, set: {
                                if $0 == -1 {
                                    settings.pairDecimals.removeValue(forKey: pair.id)
                                } else {
                                    settings.pairDecimals[pair.id] = $0
                                }
                            })
                        )
                        iconButton("minus.circle", help: loc("Remove")) { settings.remove(pair) }
                    }
                }
                .onDrag { draggedPair = pair.id; return NSItemProvider(object: pair.id as NSString) }
                .dropDestination(for: String.self) { ids, _ in
                    guard let id = ids.first,
                          let source = settings.pairs.firstIndex(where: { $0.id == id }),
                          let target = settings.pairs.firstIndex(of: pair) else { return false }
                    settings.move(from: IndexSet(integer: source), to: target > source ? target + 1 : target)
                    draggedPair = nil
                    return true
                }
            }
        }
    }

    private func caption(of pair: RatePair) -> String {
        let name = pair.source.map(Self.name) ?? loc("No service has this pair")
        guard let known = snapshot.quote(for: pair) else { return name }
        let value = Format.exchangeRate(known.value, digits: settings.digits(for: pair), locale: locale)
        return "\(name) · \(value)"
    }

    /// Which pair the menu bar shows: a choice in words, as the icon alone did not say what it does.
    private func barButton(isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(loc("In the menu bar"))
                .font(.system(size: 11.5, weight: .medium))
                .fixedSize()
                .foregroundStyle(isOn ? Color.white : Color.primary.opacity(0.75))
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(
                    isOn ? AnyShapeStyle(SetupStyle.selection) : AnyShapeStyle(PageStyle.button),
                    in: .rect(cornerRadius: 8)
                )
                .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func iconButton(
        _ symbol: String,
        help: String,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(isDisabled ? 0.3 : 0.75))
                .frame(width: 26, height: 24)
                .background(PageStyle.button, in: .rect(cornerRadius: 8))
                .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: Add

    private var candidate: RatePair {
        RatePair(base: settings.baseCurrency, quote: quote)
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
            SettingsRow(loc("From which currency → to which"), caption: addCaption, systemImage: "plus.circle") {
                HStack(spacing: 8) {
                    SettingsPopUp(Self.currencyChoices, selection: $settings.baseCurrency)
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
        SettingsGroup(loc("Appearance")) {
            SettingsRow(loc("Day change")) {
                SettingsPopUp(RateChangeMode.allCases.map { ($0, $0.settingsTitle) }, selection: $settings.changeMode)
            }
            SettingsDivider()
            SettingsRow(
                loc("Sparkline period"),
                caption: loc("Monthly history is not available from the current sources.")
            ) {
                SettingsPopUp(
                    RateHistoryPeriod.allCases.map { ($0, $0.settingsTitle) },
                    selection: $settings.sparklinePeriod
                )
            }
            SettingsDivider()
            SettingsToggleRow(loc("Show currency flags"), isOn: $settings.showsFlags)
            SettingsDivider()
            SettingsToggleRow(
                loc("One colour, no green and red"),
                caption: loc("For the day’s change in the menu bar"),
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
                    caption: "\(Self.detail(source)) · \(Self.every(source))",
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
        case .frankfurter: loc("Major currencies")
        case .coinGecko: loc("Bitcoin and Ether")
        }
    }

    static func every(_ source: RateSource) -> String {
        let minutes = Int(source.refreshInterval / 60)
        return loc("updated every \(minutes) min")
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

extension RateChangeMode {
    var settingsTitle: String {
        switch self {
        case .automatic: loc("Percent and amount")
        case .percent: loc("In percent")
        case .absolute: loc("In currency")
        case .hidden: loc("Do not show")
        }
    }
}

extension RateHistoryPeriod {
    var settingsTitle: String {
        switch self {
        case .available: loc("Available history")
        case .day: loc("1 day")
        case .week: loc("1 week")
        }
    }
}
