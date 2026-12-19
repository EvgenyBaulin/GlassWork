import GlassWorkCore
import SwiftUI

/// The Shortcuts card of the Dock: the user's shortcuts as buttons, run with a click.
struct ShortcutsPanel: View {
    @Environment(\.panelActions) private var actions
    @State private var state = ShortcutsState.loading
    @State private var running: String?
    @State private var note: ShortcutsCard.Note?
    private let client = ShortcutsClient()

    var body: some View {
        ShortcutsCard(
            state: state,
            running: running,
            note: note,
            onRun: run,
            onOpen: {
                if let url = URL(string: "shortcuts://") {
                    actions.openURL(url)
                }
            }
        )
        .task {
            state = await client.list()
        }
    }

    private func run(_ name: String) {
        guard running == nil else { return }
        running = name
        note = nil
        Task {
            let result = await client.run(name)
            running = nil
            switch result {
            case .done: note = .ran(name)
            case .failed: note = .failed(name)
            case .timedOut: note = .slow(name)
            }
        }
    }
}

struct ShortcutsCard: View {
    enum Note: Equatable {
        case ran(String), failed(String), slow(String)
    }

    let state: ShortcutsState
    var running: String?
    var note: Note?
    var onRun: (String) -> Void = { _ in }
    var onOpen: () -> Void = {}

    /// The button colours of the design, in its order.
    static let colours = [Palette.red, Palette.blue, Palette.green, Palette.orange, Palette.purple, Palette.teal]

    var body: some View {
        DockUtilityCard(module: .shortcuts, height: 216) {
            switch state {
            case .loading:
                Text(loc("Loading shortcuts…"))
                    .font(.system(size: 12))
                    .foregroundStyle(DockUtilityInk.tertiary)
                    .placed(15, 59)
            case let .ready(names):
                buttons(names)
            case .none:
                message(
                    loc("No shortcuts yet"),
                    detail: loc("Create one in the Shortcuts app"),
                    showsOpen: true
                )
            case .unavailable:
                message(loc("Shortcuts can’t be read"), detail: loc("The shortcuts tool did not answer"))
            }
        }
    }

    private func message(_ title: String, detail: String, showsOpen: Bool = false) -> some View {
        ZStack(alignment: .topLeading) {
            Text(title).font(.system(size: 14, weight: .semibold)).placed(15, 59)
            Text(detail).font(.system(size: 12)).foregroundStyle(DockUtilityInk.secondary).placed(15, 81)
            if showsOpen {
                DockUtilityButton(title: loc("Open Shortcuts"), width: 140, action: onOpen).placed(15, 109)
            }
        }
    }

    private func buttons(_ names: [String]) -> some View {
        let shown = Array(names.prefix(ShortcutsClient.shownCount))
        return ZStack(alignment: .topLeading) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, name in
                button(name, colour: Self.colours[index % Self.colours.count])
                    .keyboardNavigationItem(name, activate: { onRun(name) })
                    .placed(15 + 146 * Double(index % 2), 51 + 50 * Double(index / 2))
            }
            if let caption = footer(total: names.count, shown: shown.count) {
                DockCardCaption(text: caption).placed(15, 197)
            }
        }
    }

    private func footer(total: Int, shown: Int) -> String? {
        switch note {
        case let .ran(name): loc("Ran “\(name)”")
        case let .failed(name): loc("Couldn’t run “\(name)”")
        case let .slow(name): loc("“\(name)” is taking too long")
        case nil: total > shown ? loc("Showing \(shown) of \(total)") : nil
        }
    }

    private func button(_ name: String, colour: Color) -> some View {
        Button { onRun(name) } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10).fill(colour.opacity(0.85))
                if running == name {
                    ProgressView().controlSize(.small).colorScheme(.dark).placed(10, 11)
                } else {
                    DockGlyphView(glyph: .bolt).foregroundStyle(.white).placed(10, 11)
                }
                Text(name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(width: 102, alignment: .leading)
                    .placed(34, 13)
            }
            .frame(width: 140, height: 42, alignment: .topLeading)
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(running != nil)
    }
}
