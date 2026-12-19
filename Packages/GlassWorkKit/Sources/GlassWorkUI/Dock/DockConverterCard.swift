import GlassWorkCore
import SwiftUI

/// The Converter card of the Dock: units of temperature, length and weight, and currencies from the saved rates.
struct ConverterPanel: View {
    @Environment(\.panelActions) private var actions
    let rates: RatesStore
    @State private var input = "1"

    var body: some View {
        ConverterCard(
            selection: ConverterSelection(options: actions.moduleOptions(.converter)),
            input: $input,
            quotes: rates.snapshot.quotes,
            updatedAt: rates.snapshot.updatedAt,
            onChange: { selection in
                actions.updateState { settings in
                    settings.update(.converter) { selection.write(to: &$0.options) }
                }
            }
        )
    }
}

struct ConverterCard: View {
    let selection: ConverterSelection
    @Binding var input: String
    var quotes: [RateQuote] = []
    var updatedAt: Date?
    var locale = Locale.current
    var timeZone = TimeZone.current
    var onChange: (ConverterSelection) -> Void = { _ in }

    private struct Chip {
        let category: ConverterCategory
        let x: Double
        let width: Double
    }

    private static let chips = [
        Chip(category: .temperature, x: 15, width: 46), Chip(category: .length, x: 67, width: 53),
        Chip(category: .weight, x: 127, width: 53), Chip(category: .currency, x: 189, width: 65),
    ]

    private static func name(_ category: ConverterCategory) -> String {
        switch category {
        case .temperature: loc("Temp")
        case .length: loc("Length")
        case .weight: loc("Weight")
        case .currency: loc("Currency")
        }
    }

    private var current: ConverterSelection {
        selection.resolved(currencies: CurrencyRates.codes(quotes))
    }

    private var output: String {
        let units = current
        guard let value = UnitConverter.parse(input),
              let converted = UnitConverter.convert(
                  value, from: units.from, to: units.target, category: units.category, quotes: quotes
              )
        else { return "—" }
        return UnitConverter.format(converted, locale: locale)
    }

    private var unitIDs: [String] {
        current.category == .currency ? CurrencyRates.codes(quotes) : current.category.unitIDs
    }

    var body: some View {
        DockUtilityCard(module: .converter, height: 216) {
            ForEach(Self.chips, id: \.category) { chip in
                chipView(chip.category, width: chip.width).placed(chip.x, 49)
            }
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                ZStack(alignment: .leading) {
                    Text(input.isEmpty ? "0" : input).font(valueFont).hidden()
                    TextField("0", text: $input).textFieldStyle(.plain).font(valueFont)
                }
                .fixedSize(horizontal: true, vertical: false)
                unitMenu(current.from, isSource: true)
            }
            .frame(width: 124, alignment: .leading)
            .placed(15, 87)
            Button { onChange(current.swapped()) } label: {
                DockGlyphView(glyph: .swap, box: 20).foregroundStyle(module.tint)
            }
            .buttonStyle(.plain)
            .placed(139, 95)
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text(output).font(valueFont).lineLimit(1).minimumScaleFactor(0.5)
                unitMenu(current.target, isSource: false)
            }
            .frame(width: 124, alignment: .leading)
            .placed(179, 87)
            footer
        }
    }

    private var module: ModuleID {
        .converter
    }

    private var valueFont: Font {
        .system(size: 30, weight: .heavy, design: .rounded)
    }

    private func chipView(_ category: ConverterCategory, width: Double) -> some View {
        let isSelected = category == selection.category
        return Button { onChange(selection.choosing(category)) } label: {
            Text(Self.name(category))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isSelected ? Color.white : DockUtilityInk.soft)
                .padding(.horizontal, 8)
                .frame(minWidth: width, minHeight: 22)
                .fixedSize()
                .background(isSelected ? DockUtilityButton.selectionBlue : DockUtilityInk.chip, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private func unitMenu(_ id: String, isSource: Bool) -> some View {
        Menu {
            ForEach(unitIDs, id: \.self) { unit in
                Button(UnitConverter.symbol(unit)) {
                    var changed = current
                    if isSource { changed.from = unit } else { changed.target = unit }
                    onChange(changed)
                }
            }
        } label: {
            Text(UnitConverter.symbol(id)).font(.system(size: 14)).foregroundStyle(DockUtilityInk.secondary)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder
    private var footer: some View {
        let units = current
        if let quote = CurrencyRates.footerQuote(from: units.from, to: units.target, quotes: quotes) {
            Text.arrows(CurrencyRates.line(for: quote, locale: locale))
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(DockUtilityInk.secondary)
                .lineLimit(1)
                .placed(15, 149)
            DockCardCaption(text: sourceLine).placed(15, 171)
        } else {
            DockCardCaption(text: loc("No saved rates yet")).placed(15, 171)
        }
    }

    private var sourceLine: String {
        let sources = CurrencyRates.sources(quotes)
        guard let updatedAt else { return loc("Rates: \(sources)") }
        let time = updatedAt.formatted(
            Date.FormatStyle(locale: locale, timeZone: timeZone)
                .hour(.twoDigits(amPM: .abbreviated))
                .minute(.twoDigits)
        )
        return loc("Rates: \(sources), updated \(time)")
    }
}
