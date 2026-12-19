import AppKit
import SwiftUI

struct KeyboardRowID: Hashable {
    let list: String
    let value: AnyHashable
}

struct KeyboardRow: Equatable {
    let id: KeyboardRowID
    var activate: (() -> Void)?
    var columns: Int?
    private let revision = UUID()

    /// Refresh actions even when a live reading keeps the same row identities.
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.revision == rhs.revision }

    /// Keep the first match, including an actionless row, just as the preference ordering does.
    static func actionsByValue(_ rows: [Self]) -> [AnyHashable: () -> Void] {
        var seen = Set<AnyHashable>()
        var actions: [AnyHashable: () -> Void] = [:]
        for row in rows where seen.insert(row.id.value).inserted {
            actions[row.id.value] = row.activate
        }
        return actions
    }
}

struct KeyboardRowsPreference: PreferenceKey {
    static var defaultValue: [KeyboardRow] { [] }
    static func reduce(value: inout [KeyboardRow], nextValue: () -> [KeyboardRow]) {
        value += nextValue()
    }
}

@MainActor @Observable
final class KeyboardRowHighlight {
    var isSelected = false
}

@MainActor @Observable
final class KeyboardNavigationState {
    var selection: KeyboardRowID? {
        didSet {
            guard oldValue != selection else { return }
            highlightedID = selection
            if let oldValue { highlights[oldValue]?.isSelected = false }
            if let selection { highlights[selection]?.isSelected = true }
        }
    }

    var scrollRevision = 0
    @ObservationIgnored var rows: [KeyboardRow] = []
    @ObservationIgnored var initialIndex: Int?
    @ObservationIgnored private var highlights: [KeyboardRowID: KeyboardRowHighlight] = [:]
    /// Creating a row highlight must not subscribe that row to the list's shared selection.
    @ObservationIgnored private var highlightedID: KeyboardRowID?

    func highlight(for id: KeyboardRowID) -> KeyboardRowHighlight {
        if let highlight = highlights[id] { return highlight }
        let highlight = KeyboardRowHighlight()
        highlight.isSelected = highlightedID == id
        highlights[id] = highlight
        return highlight
    }

    func update(_ new: [KeyboardRow]) {
        let ids = new.map(\.id)
        let next: KeyboardRowID? = if rows.isEmpty, selection == nil {
            initialIndex.flatMap { KeyboardSelection.clamped($0, count: ids.count) }.map { ids[$0] }
        } else {
            KeyboardSelection.reconciled(selection, old: rows.map(\.id), new: ids)
        }
        if selection != next {
            selection = next
            if next != nil { scrollRevision += 1 }
        }
        rows = new
        let retained = Set(ids)
        highlights = highlights.filter { retained.contains($0.key) }
    }

    func move(_ step: Int) -> Bool {
        guard let index = KeyboardSelection.moved(
            rows.firstIndex { $0.id == selection }, by: step, count: rows.count
        ) else { return false }
        if selection != rows[index].id { selection = rows[index].id }
        scrollRevision += 1
        return true
    }

    func moveVertically(_ direction: Int, columns: Int) -> Bool {
        let stride = rows.first(where: { $0.id == selection })?.columns ?? columns
        return move(direction * max(1, stride))
    }

    func activate() -> Bool {
        guard let row = rows.first(where: { $0.id == selection }) else { return false }
        row.activate?()
        return true
    }
}

extension EnvironmentValues {
    @Entry var keyboardNavigation: KeyboardNavigationState?
    @Entry var keyboardInitialIndex: Int?
}

/// Registers the complete ordering, including rows not yet materialized by a lazy stack or grid.
public struct KeyboardNavigationRows<Data: RandomAccessCollection, ID: Hashable, Row: View>: View {
    let data: Data
    let key: KeyPath<Data.Element, ID>
    let namespace: String
    var activate: ((Data.Element) -> Void)?
    var columns: Int?
    @ViewBuilder let row: (Data.Element) -> Row
    @Environment(\.isEnabled) private var isEnabled

    public init(
        _ data: Data, id: KeyPath<Data.Element, ID>,
        file: String = #fileID, line: Int = #line,
        activate: ((Data.Element) -> Void)? = nil, columns: Int? = nil,
        @ViewBuilder content: @escaping (Data.Element) -> Row
    ) {
        self.data = data
        key = id
        namespace = "\(file):\(line)"
        self.activate = activate
        self.columns = columns
        row = content
    }

    public var body: some View {
        ForEach(data, id: key) { element in
            row(element)
                .modifier(KeyboardNavigationRow(id: rowID(element)))
                .id(rowID(element))
        }
        .transformPreference(KeyboardRowsPreference.self) { children in
            let registered = children
            let actions = activate == nil ? KeyboardRow.actionsByValue(registered) : [:]
            children = isEnabled ? Array(data.enumerated()).map { index, element in
                let id = rowID(element)
                let matched = actions[id.value]
                let inherited = matched ?? (registered.count == data.count ? registered[index].activate : nil)
                return KeyboardRow(
                    id: id, activate: activate.map { action in { action(element) } } ?? inherited, columns: columns
                )
            } : []
        }
    }

    private func rowID(_ element: Data.Element) -> KeyboardRowID {
        KeyboardRowID(list: namespace, value: AnyHashable(element[keyPath: key]))
    }
}

public extension KeyboardNavigationRows where Data.Element: Identifiable, ID == Data.Element.ID {
    init(
        _ data: Data, file: String = #fileID, line: Int = #line,
        activate: ((Data.Element) -> Void)? = nil, columns: Int? = nil,
        @ViewBuilder content: @escaping (Data.Element) -> Row
    ) {
        self.init(data, id: \.id, file: file, line: line, activate: activate, columns: columns, content: content)
    }
}

private struct KeyboardNavigationRow: ViewModifier {
    let id: KeyboardRowID
    @Environment(\.keyboardNavigation) private var navigation
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .modifier(KeyboardRowSelection(highlight: navigation?.highlight(for: id)))
            .onHover { inside in
                if inside, isEnabled, navigation?.selection != id { navigation?.selection = id }
            }
    }
}

private struct KeyboardRowSelection: ViewModifier {
    let highlight: KeyboardRowHighlight?

    func body(content: Content) -> some View {
        content
            .background(
                highlight?.isSelected == true ? Color.accentColor.opacity(0.18) : .clear,
                in: .rect(cornerRadius: 8)
            )
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(highlight?.isSelected == true ? .isSelected : [])
    }
}

/// One navigation scope per panel or Settings page. Text input keeps its normal responder.
struct KeyboardListNavigation: ViewModifier {
    var columns = 1
    var horizontal = false
    var searchField = false
    var capturesWindowKeys = true
    var initialIndex: Int?
    var onEscape: (() -> Void)?
    var selection: Binding<AnyHashable?>?
    @State private var navigation = KeyboardNavigationState()
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .environment(\.keyboardNavigation, navigation)
                .focusable()
                .focusEffectDisabled()
                .focused($focused)
                .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .escape]) { press in
                    guard press.modifiers.isEmpty || press.modifiers == .option,
                          let key = KeyboardNavigationKey(key: press.key) else { return .ignored }
                    let handled = input.handle(
                        key, editing: NSApp.keyWindow?.firstResponder is NSTextView,
                        option: press.modifiers == .option
                    )
                    return handled ? .handled : .ignored
                }
                .background { keyReader }
                .onPreferenceChange(KeyboardRowsPreference.self) { rows in
                    MainActor.assumeIsolated {
                        navigation.initialIndex = initialIndex
                        if navigation.rows.isEmpty, let value = selection?.wrappedValue,
                           let row = rows.first(where: { $0.id.value == value })
                        {
                            navigation.selection = row.id
                            navigation.scrollRevision += 1
                        }
                        navigation.update(rows)
                    }
                }
                .onChange(of: navigation.selection) { _, selected in
                    if let selection, selection.wrappedValue != selected?.value {
                        selection.wrappedValue = selected?.value
                    }
                }
                .onChange(of: navigation.scrollRevision) {
                    if let selected = navigation.selection { proxy.scrollTo(selected) }
                }
                .onChange(of: selection?.wrappedValue) { _, value in
                    if let row = navigation.rows.first(where: { $0.id.value == value }) {
                        if navigation.selection != row.id {
                            navigation.selection = row.id
                            navigation.scrollRevision += 1
                        }
                    }
                }
                .onAppear {
                    navigation.initialIndex = initialIndex
                    if capturesWindowKeys, !searchField { focused = true }
                }
        }
        // A nested panel owns its rows; they must not also register with its enclosing Hub.
        .transformPreference(KeyboardRowsPreference.self) { $0 = [] }
    }

    private var keyReader: some View {
        KeyboardPanelKeys(
            enabled: capturesWindowKeys, searchField: searchField, navigation: navigation,
            columns: columns, horizontal: horizontal, onEscape: onEscape, onFocus: { focused = true }
        )
    }

    private var input: KeyboardNavigationInput {
        KeyboardNavigationInput(
            navigation: navigation, columns: columns, horizontal: horizontal,
            searchField: searchField, onEscape: onEscape
        )
    }
}

public extension View {
    func keyboardListNavigation(
        columns: Int = 1, horizontal: Bool = false, searchField: Bool = false,
        capturesWindowKeys: Bool = true, initialIndex: Int? = nil,
        selection: Binding<AnyHashable?>? = nil, onEscape: (() -> Void)? = nil
    ) -> some View {
        modifier(KeyboardListNavigation(
            columns: columns, horizontal: horizontal, searchField: searchField,
            capturesWindowKeys: capturesWindowKeys, initialIndex: initialIndex, onEscape: onEscape, selection: selection
        ))
    }
}

public extension View {
    func keyboardNavigationItem(
        _ id: some Hashable, file: String = #fileID, line: Int = #line, activate: (() -> Void)? = nil
    ) -> some View {
        let key = KeyboardRowID(list: "\(file):\(line)", value: AnyHashable(id))
        return modifier(KeyboardNavigationItem(id: key, activate: activate))
    }
}

private struct KeyboardNavigationItem: ViewModifier {
    let id: KeyboardRowID
    let activate: (() -> Void)?
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .modifier(KeyboardNavigationRow(id: id))
            .id(id)
            .transformPreference(KeyboardRowsPreference.self) { rows in
                let primary = activate ?? rows.first(where: { $0.activate != nil })?.activate
                rows = isEnabled ? [KeyboardRow(id: id, activate: primary)] : []
            }
    }
}
