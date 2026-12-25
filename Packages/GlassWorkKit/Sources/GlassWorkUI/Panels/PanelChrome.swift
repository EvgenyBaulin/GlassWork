import GlassWorkCore
import SwiftUI

/// Liquid Glass tinted so text stays readable over bright wallpapers.
public struct PanelGlass: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public func body(content: Content) -> some View {
        let tint = scheme == .dark
            ? Color(red: 0.11, green: 0.10, blue: 0.165).opacity(0.55)
            : Color.white.opacity(0.7)
        // The glass casts a soft shadow of its own. The window is exactly as big as the glass, so that shadow was cut
        // square at the window's edge and showed in the corners as a thin dark rectangle around the rounded panel.
        content
            .glassEffect(.regular.tint(tint), in: .rect(cornerRadius: 16))
            .clipShape(.rect(cornerRadius: 16))
    }
}

/// What panels can ask the app to do.
@MainActor
public struct PanelActions {
    public var openSettings: (ModuleID) -> Void
    public var detach: (ModuleID) -> Void
    /// Puts a floating window back under its menu bar item.
    public var attach: (ModuleID) -> Void
    public var openApp: (String) -> Void
    public var openURL: (URL) -> Void
    /// The flag asks for Force Quit. Every Quit button in the app ends up here.
    public var quit: (QuitTarget, Bool) -> Void
    public var showInFinder: (String) -> Void
    /// Changes settings from a panel, the same way the Settings window does.
    public var updateSettings: ((inout AppSettings) -> Void) -> Void
    /// Changes settings that are state, not choices (a counter's value): kept out of undo and redo.
    public var updateState: ((inout AppSettings) -> Void) -> Void
    /// Puts an entry back on the pasteboard. The flag asks for plain text.
    public var useClipboardEntry: (ClipboardEntry, Bool) -> Void
    /// Shows a larger picture of the chosen clipboard image beside the panel; nil hides it.
    public var previewClipboardImage: (ClipboardImagePreviewTarget?) -> Void
    /// Only checks. Asking macOS for access is left to the switch in Settings.
    public var isPasteAllowed: () -> Bool
    public var openFanCurves: () -> Void
    /// The options a module has in Settings, for the panels that follow them.
    public var moduleOptions: (ModuleID) -> [String: String]
    /// Brings the main window to one of its sections.
    public var openMainSection: (MainSection) -> Void

    public init(
        openSettings: @escaping (ModuleID) -> Void = { _ in },
        detach: @escaping (ModuleID) -> Void = { _ in },
        attach: @escaping (ModuleID) -> Void = { _ in },
        openApp: @escaping (String) -> Void = { _ in },
        openURL: @escaping (URL) -> Void = { _ in },
        quit: @escaping (QuitTarget, Bool) -> Void = { _, _ in },
        showInFinder: @escaping (String) -> Void = { _ in },
        updateSettings: @escaping ((inout AppSettings) -> Void) -> Void = { _ in },
        updateState: @escaping ((inout AppSettings) -> Void) -> Void = { _ in },
        useClipboardEntry: @escaping (ClipboardEntry, Bool) -> Void = { _, _ in },
        previewClipboardImage: @escaping (ClipboardImagePreviewTarget?) -> Void = { _ in },
        isPasteAllowed: @escaping () -> Bool = { false },
        openFanCurves: @escaping () -> Void = {},
        moduleOptions: @escaping (ModuleID) -> [String: String] = { _ in [:] },
        openMainSection: @escaping (MainSection) -> Void = { _ in }
    ) {
        self.openSettings = openSettings
        self.detach = detach
        self.attach = attach
        self.openApp = openApp
        self.openURL = openURL
        self.quit = quit
        self.showInFinder = showInFinder
        self.updateSettings = updateSettings
        self.updateState = updateState
        self.useClipboardEntry = useClipboardEntry
        self.previewClipboardImage = previewClipboardImage
        self.isPasteAllowed = isPasteAllowed
        self.openFanCurves = openFanCurves
        self.moduleOptions = moduleOptions
        self.openMainSection = openMainSection
    }
}

public extension EnvironmentValues {
    @Entry var panelActions: PanelActions = MainActor.assumeIsolated { PanelActions() }
    /// True inside a floating window, which can be resized and put back under the menu bar.
    @Entry var panelDetached = false
    /// The tallest the panel may be on this screen. Nil leaves it at its natural height (floating windows, tests).
    @Entry var panelMaxHeight: Double?
}

/// Asks its one child for its size within `limit` tall, so a `ViewThatFits` inside can choose between the plain
/// and the scrolling form. Without a limit the child gets whatever is offered.
struct CappedHeight: Layout {
    var limit: Double?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        guard let limit else { return child.sizeThatFits(proposal) }
        return child.sizeThatFits(ProposedViewSize(width: proposal.width, height: min(proposal.height ?? limit, limit)))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

/// Keeps a panel or card on its screen: as tall as it is while that fits `limit`, otherwise `limit` tall with the
/// content scrolling. Panels with a header and footer of their own (`PanelFrame`) scroll only the middle.
public struct PanelFit: ViewModifier {
    private let limit: Double?

    public init(limit: Double?) {
        self.limit = limit
    }

    public func body(content: Content) -> some View {
        if let limit {
            CappedHeight(limit: limit) {
                ViewThatFits(in: .vertical) {
                    content.fixedSize(horizontal: false, vertical: true)
                    ScrollView { content }.scrollBounceBehavior(.basedOnSize)
                }
            }
            .environment(\.panelMaxHeight, limit)
        } else {
            content
        }
    }
}

/// Header, content and footer every module panel shares.
struct PanelFrame<Content: View>: View {
    let module: ModuleID
    let subtitle: String
    var footerTitle: String?
    var footerAction: (() -> Void)?
    @ViewBuilder let content: Content
    @Environment(\.panelActions) private var actions
    @Environment(\.panelDetached) private var detached
    @Environment(\.panelMaxHeight) private var maxHeight
    @Environment(\.keyboardInitialIndex) private var keyboardInitialIndex

    var body: some View {
        Group {
            if let maxHeight {
                CappedHeight(limit: maxHeight) {
                    ViewThatFits(in: .vertical) {
                        column(scrolls: false).fixedSize(horizontal: false, vertical: true)
                        column(scrolls: true)
                    }
                }
            } else {
                column(scrolls: false)
            }
        }
        .keyboardListNavigation(
            columns: module == .shelf ? 4 : 1,
            horizontal: module == .shelf,
            searchField: module == .clipboard,
            initialIndex: keyboardInitialIndex ?? (module == .clipboard ? 0 : nil)
        )
    }

    private func column(scrolls: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            if scrolls {
                ScrollView {
                    content.frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                content
            }
            Divider()
            footer
        }
        .padding(16)
        // A floating window can be resized, so the panel follows its width; under the menu bar it is fixed.
        .frame(width: detached ? nil : 340, alignment: .leading)
        .frame(maxWidth: detached ? .infinity : nil, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 8) {
            ModuleIcon(module, size: 24)
            Text(module.title).font(.system(size: 14, weight: .semibold))
            Spacer()
            Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            Button {
                if detached {
                    actions.attach(module)
                } else {
                    actions.detach(module)
                }
            } label: {
                Image(systemName: detached ? "pin.slash" : "pin")
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(0.1), in: .rect(cornerRadius: 6))
                    .contentShape(.rect(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(detached ? loc("Put back under the menu bar item") : loc("Keep open in a floating window"))
        }
    }

    private var footer: some View {
        HStack {
            if let footerTitle, let footerAction {
                Button(footerTitle, action: footerAction)
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer()
            // "Settings" alone would read the same as the system-settings link on the left.
            Button(loc("Module settings…")) { actions.openSettings(module) }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
        .font(.system(size: 12))
    }
}

/// Bold heading inside a panel, with an optional caption on the right.
struct PanelSection<Content: View>: View {
    let title: String
    var caption: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer()
                if let caption {
                    Text(caption).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            content
        }
    }
}

/// Label on the left, value on the right.
struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.system(size: 12))
    }
}

/// Very large figure that opens a panel.
struct BigFigure: View {
    let text: String
    var size: CGFloat = 32
    var weight: Font.Weight = .bold

    var body: some View {
        Text.arrows(text)
            .font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
    }
}

/// 1 min / 1 h / 24 h switcher that drives a panel's charts.
struct RangePicker: View {
    @Binding var range: TieredHistory.Range

    var body: some View {
        SetupSegments(options: [.minute, .hour, .day], selection: $range, label: loc("Range")) { range in
            switch range {
            case .minute: loc("1 min")
            case .hour: loc("1 h")
            case .day: loc("24 h")
            }
        }
    }
}

/// Top processes list with each one's CPU and memory. Right-click offers Quit and Force Quit with confirmation.
struct TopProcesses: View {
    enum Sort { case cpu, memory }

    let processes: [ProcessUsage]
    let sort: Sort
    var limit = 5
    @Environment(\.panelActions) private var actions
    @State private var pending: PendingQuit?

    private struct PendingQuit: Identifiable {
        let process: ProcessUsage
        let force: Bool
        var id: Int32 {
            process.pid
        }
    }

    private var top: [ProcessUsage] {
        let sorted = processes.sorted {
            sort == .cpu ? $0.cpu > $1.cpu : $0.memory > $1.memory
        }
        return Array(sorted.prefix(limit))
    }

    var body: some View {
        VStack(spacing: 0) {
            KeyboardNavigationRows(top) { process in
                row(process).contextMenu { menu(process) }
            }
        }
        .confirmationDialog(
            pending.map { title($0) } ?? "",
            isPresented: Binding(get: { pending != nil }, set: {
                if !$0 {
                    pending = nil
                }
            }),
            presenting: pending
        ) { item in
            Button(item.force ? loc("Force Quit") : loc("Quit"), role: item.force ? .destructive : nil) {
                actions.quit(item.process.target, item.force)
            }
            Button(loc("Cancel"), role: .cancel) {}
        }
    }

    private func title(_ item: PendingQuit) -> String {
        item.force ? loc("Force Quit “\(item.process.name)”?") : loc("Quit “\(item.process.name)”?")
    }

    /// Rows are 22 pt apart; the CPU column ends 74 pt before the memory column's right edge.
    private func row(_ process: ProcessUsage) -> some View {
        HStack(spacing: 0) {
            Text(process.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Group {
                Text(String(format: "%.1f%%", process.cpu))
                Text(DiskText.size(Double(process.memory))).frame(width: 74, alignment: .trailing)
            }
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(.secondary)
        }
        .font(.system(size: 12))
        .frame(height: 22, alignment: .top)
        .contentShape(.rect)
    }

    @ViewBuilder
    private func menu(_ process: ProcessUsage) -> some View {
        let isProtected = QuitPolicy.isProtected(process.target)
        Button(loc("Quit")) { pending = PendingQuit(process: process, force: false) }
            .disabled(isProtected)
        Button(loc("Force Quit")) { pending = PendingQuit(process: process, force: true) }
            .disabled(isProtected)
    }
}
