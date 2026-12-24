import GlassWorkCore
import SwiftUI

/// Dates to count down to, soonest first, each with a ring of the wait behind it, and a row that adds one.
struct CountdownPanel: View {
    let monitor: SystemMonitor
    /// Fixed by tests; the panel reads the clock itself.
    var fixedNow: Date?
    @State private var title = ""
    @State private var date: Date
    @State private var isPickingDate = false
    @State private var editing: ImportantDate.ID?
    @Environment(\.colorScheme) private var scheme

    init(monitor: SystemMonitor, fixedNow: Date? = nil) {
        self.monitor = monitor
        self.fixedNow = fixedNow
        _date = State(initialValue: (fixedNow ?? Date()).addingTimeInterval(86400 * 7))
    }

    var body: some View {
        let store = monitor.everyday
        let now = fixedNow ?? Date()
        let dates = store.data.sortedDates(from: now)
        let count = dates.count
        PanelFrame(
            module: .countdown,
            subtitle: CountedText.choose(count, singular: loc("1 date"), plural: loc("\(count) dates"))
        ) {
            VStack(alignment: .leading, spacing: 0) {
                KeyboardNavigationRows(
                    Array(dates.enumerated()),
                    id: \.element.id,
                    activate: { editing = $0.element.id }
                ) { index, item in
                    if index > 0 {
                        EverydayDivider(isRow: true).padding(.bottom, 5)
                    }
                    Group {
                        if editing == item.id {
                            editor(item, store: store)
                        } else {
                            row(item, isFirst: index == 0, now: now, store: store)
                        }
                    }
                    .padding(.bottom, index == count - 1 ? 16 : 10)
                }
                EverydayDivider().padding(.bottom, 11)
                EverydayCaps(title: loc("Add a date")).padding(.bottom, 6)
                addRow(store, now: now)
            }
        }
    }

    private func row(_ item: ImportantDate, isFirst: Bool, now: Date, store: EverydayStore) -> some View {
        let ink = EverydayInk(scheme: scheme)
        let left = item.daysLeft(from: now)
        let passed = left < 0
        return HStack(spacing: 10) {
            RingGauge(
                value: item.elapsedShare(at: now),
                tint: passed ? Palette.green : Palette.purple,
                lineWidth: 3.5
            )
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.strong)
                Text(Self.dateText(item.nextOccurrence(from: now), now: now))
                    .font(.system(size: 11))
                    .foregroundStyle(ink.normal)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Text(Self.daysText(left))
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(passed ? ink.caption : isFirst ? Palette.purple.asText : ink.strong)
                .lineLimit(1)
        }
        .frame(height: 32)
        .contentShape(.rect)
        .contextMenu {
            Button(loc("Edit")) { editing = item.id }
            Button(loc("Remove"), role: .destructive) {
                store.update { $0.dates.removeAll { $0.id == item.id } }
            }
        }
    }

    /// "12 days", "1 day", "Today", or how long ago a one-off date went by.
    static func daysText(_ left: Int) -> String {
        if left == 0 {
            return loc("Today")
        }
        if left < 0 {
            return CountedText.choose(-left, singular: loc("1 day ago"), plural: loc("\(-left) days ago"))
        }
        return CountedText.choose(left, singular: loc("1 day"), plural: loc("\(left) days"))
    }

    /// "Sat 14 Nov", with the year when it is not this one.
    static func dateText(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        var style = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated)
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) {
            style = style.year()
        }
        return date.formatted(style.regional)
    }

    private func addRow(_ store: EverydayStore, now: Date) -> some View {
        let ink = EverydayInk(scheme: scheme)
        return HStack(spacing: 6) {
            TextField("", text: $title, prompt: Text(loc("Name")).foregroundStyle(ink.faint))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 9)
                .frame(height: 30)
                .background(field(ink))
                .onSubmit { add(store, now: now) }
            Button {
                isPickingDate = true
            } label: {
                HStack(spacing: 6) {
                    EverydayGlyph(
                        name: "CountdownCalendar", width: 11.6667, height: 11.6667, box: 14, color: ink.strong
                    )
                    Text(date.formatted(Date.FormatStyle().day().month(.abbreviated).regional))
                        .font(.system(size: 12))
                        .foregroundStyle(ink.strong)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 8)
                .frame(width: 94, height: 30)
                .background(field(ink))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isPickingDate) {
                DatePicker("", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(10)
            }
            Button(loc("Add")) { add(store, now: now) }
                .buttonStyle(EverydayButtonStyle())
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func field(_ ink: EverydayInk) -> some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(ink.fill)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ink.strong.opacity(0x1A / 255), lineWidth: 1))
    }

    private func add(_ store: EverydayStore, now: Date) {
        let name = title.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.update { $0.dates.append(ImportantDate(title: name, date: date, added: now)) }
        title = ""
    }

    private func repeatPicker(_ selection: Binding<DateRepeat>) -> some View {
        Picker(loc("Repeat"), selection: selection) {
            Text(loc("No repeat")).tag(DateRepeat.none)
            Text(loc("Yearly")).tag(DateRepeat.yearly)
            Text(loc("Monthly")).tag(DateRepeat.monthly)
        }
        .pickerStyle(.menu)
    }

    private func editor(_ item: ImportantDate, store: EverydayStore) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(loc("Title"), text: field(item, store, \.title)).textFieldStyle(.roundedBorder)
            DatePicker(loc("Date"), selection: field(item, store, \.date), displayedComponents: .date)
            repeatPicker(field(item, store, \.repeats))
            Button(loc("Done")) { editing = nil }
        }
    }

    private func field<Value>(
        _ item: ImportantDate,
        _ store: EverydayStore,
        _ path: WritableKeyPath<ImportantDate, Value>
    ) -> Binding<Value> {
        Binding(
            get: { store.data.dates.first { $0.id == item.id }?[keyPath: path] ?? item[keyPath: path] },
            set: { value in
                store.update { data in
                    if let index = data.dates.firstIndex(where: { $0.id == item.id }) {
                        data.dates[index][keyPath: path] = value
                    }
                }
            }
        )
    }
}
