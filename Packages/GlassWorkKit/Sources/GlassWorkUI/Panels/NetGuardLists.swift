import GlassWorkCore
import NetGuardCore
import SwiftUI

/// One field to add a site or a list to the rules: a pasted address, a host, `geosite:name`, or a bare
/// list name. Used in the VPN panel and at the top of the rule editor in Settings.
struct QuickAddRow: View {
    let knownLists: Set<String>
    let existingRules: String
    let add: (String) -> Void
    var compact = false
    @State private var text: String
    @State private var message: String?

    init(
        knownLists: Set<String>,
        existingRules: String,
        compact: Bool = false,
        initialText: String = "",
        initialMessage: String? = nil,
        add: @escaping (String) -> Void
    ) {
        self.knownLists = knownLists
        self.existingRules = existingRules
        self.compact = compact
        self.add = add
        _text = State(initialValue: initialText)
        _message = State(initialValue: initialMessage)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TextField(loc("Add a site or list"), text: $text)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(compact ? .small : .regular)
                    .onSubmit(submit)
                    .onChange(of: text) { message = nil }
                Button(loc("Add"), action: submit)
                    .controlSize(compact ? .small : .regular)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.orange.asText)
            }
        }
    }

    private func submit() {
        switch QuickAdd.resolve(text, knownLists: knownLists, existingRules: existingRules) {
        case let .add(rule):
            add(rule)
            text = ""
            message = nil
        case let .duplicate(rule):
            let name = RuleEntry.entries(in: rule).first.map { NetGuardText.entry($0.kind) } ?? rule
            message = loc("“\(name)” is already added")
        case .invalid:
            message = loc("Enter a site address or the name of a list")
        }
    }
}

/// One row of the list picker.
struct SiteListRowModel: Identifiable, Equatable {
    var name: String
    var isOn: Bool
    /// Rules the downloaded list expands to; nil when it has not been downloaded.
    var entryCount: Int?
    var checkedAt: Date?
    var failed = false

    var id: String {
        name
    }
}

/// Searchable list of the available site lists; each row switches `geosite:<name>` in the rules.
struct SiteListPicker: View {
    let rows: [SiteListRowModel]
    var now = Date()
    let toggle: (String) -> Void
    let done: () -> Void
    @State private var search: String

    static let displayLimit = 200

    init(
        rows: [SiteListRowModel],
        now: Date = Date(),
        initialSearch: String = "",
        toggle: @escaping (String) -> Void,
        done: @escaping () -> Void
    ) {
        self.rows = rows
        self.now = now
        self.toggle = toggle
        self.done = done
        _search = State(initialValue: initialSearch)
    }

    private var matches: [SiteListRowModel] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let found = query.isEmpty ? rows : rows.filter { $0.name.contains(query) }
        // Lists in use first, then the rest alphabetically.
        return found.sorted { ($0.isOn ? 0 : 1, $0.name) < ($1.isOn ? 0 : 1, $1.name) }
    }

    var body: some View {
        let shown = matches
        VStack(alignment: .leading, spacing: 10) {
            Text(loc("Site Lists")).font(.headline)
            TextField(loc("Search lists"), text: $search)
                .textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    KeyboardNavigationRows(shown.prefix(Self.displayLimit), activate: { toggle($0.name) }) { row in
                        HStack(spacing: 8) {
                            Toggle(isOn: Binding(get: { row.isOn }, set: { _ in toggle(row.name) })) {
                                Text(row.name).font(.system(size: 12, design: .monospaced))
                            }
                            Spacer()
                            Text(detail(row))
                                .font(.system(size: 11))
                                .foregroundStyle(row.failed ? Palette.orange.asText : .secondary)
                        }
                    }
                    if shown.count > Self.displayLimit {
                        Text(loc("Showing the first 200 of \(shown.count) lists. Type to narrow down."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button(loc("Done"), action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 440, height: 420)
        .keyboardListNavigation(searchField: true, onEscape: done)
    }

    private func detail(_ row: SiteListRowModel) -> String {
        guard let count = row.entryCount else {
            return row.failed ? loc("Couldn’t download") : (row.isOn ? loc("Not downloaded yet") : "")
        }
        guard let checkedAt = row.checkedAt else { return loc("Sites: \(count)") }
        return loc("Sites: \(count) · \(NetGuardText.updated(checkedAt, now: now))")
    }
}

/// "Lists update every [interval] · updated … ago · Update Now".
struct SiteListsFooter: View {
    var minutes: Int
    var lastUpdate: Date?
    var isRefreshing = false
    /// Lists the rules use that have not been downloaded.
    var missing = 0
    var now = Date()
    var setMinutes: (Int) -> Void = { _ in }
    var updateNow: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(loc("Lists update every"), selection: Binding(get: { minutes }, set: setMinutes)) {
                ForEach(GuardSettings.listRefreshChoices, id: \.self) { choice in
                    Text(NetGuardText.interval(choice)).tag(choice)
                }
            }
            HStack {
                Text(lastUpdate.map { NetGuardText.updated($0, now: now) } ?? loc("Not updated yet"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(loc("Update Now"), action: updateNow)
                    .controlSize(.small)
                    .disabled(isRefreshing)
            }
            if missing > 0 {
                Text(loc("Lists not downloaded yet: \(missing). Their sites are not included."))
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.orange.asText)
            }
        }
    }
}

extension NetGuardText {
    static func interval(_ minutes: Int) -> String {
        switch minutes {
        case 1: loc("1 minute")
        case 5: loc("5 minutes")
        case 30: loc("30 minutes")
        case 60: loc("1 hour")
        case 720: loc("12 hours")
        case 1440: loc("24 hours")
        default: loc("\(minutes) minutes")
        }
    }

    static func updated(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 {
            return loc("Updated just now")
        }
        let relative = RelativeDateTimeFormatter().localizedString(for: date, relativeTo: now)
        return loc("Updated \(relative)")
    }
}
