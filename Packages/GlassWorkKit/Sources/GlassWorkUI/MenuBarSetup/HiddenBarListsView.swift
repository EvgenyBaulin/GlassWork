import AppKit
import GlassWorkCore
import SwiftUI

/// Menu Bar → Hidden Bar: every item of the menu bar in three lists. Dragging a row to another list, or its
/// menu, moves the item in the real menu bar, macOS items and other apps' items too.
public struct HiddenBarListsView: View {
    @Bindable private var model: HiddenBarModel
    @Binding private var isHidingOn: Bool

    public init(model: HiddenBarModel, isHidingOn: Binding<Bool>) {
        self.model = model
        _isHidingOn = isHidingOn
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HidingSwitchCard(isOn: $isHidingOn)
                // Off, there is nothing to list or to allow, only what the switch would bring.
                if isHidingOn {
                    lists
                } else {
                    Text(loc("Turn this on to choose which icons are always visible and which are hidden."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var lists: some View {
        Text(loc("""
        Drag icons between columns, or right-click one. This covers macOS icons and other apps too.
        """))
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        if !model.hasAccessibility || !model.hasScreenRecording {
            permissions
        }
        HStack(alignment: .top, spacing: 10) {
            list(.visible, title: loc("Menu bar"))
            list(.hidden, title: loc("Hidden icons column"))
            list(.alwaysHidden, title: loc("Always hidden items"))
        }
        .disabled(!model.hasAccessibility)
        footer
    }

    // MARK: Lists

    private func list(_ section: MenuBarSection, title: String) -> some View {
        let items = model.items(in: section)
        let isOff = section == .alwaysHidden && !model.hasAlwaysHidden
        return GroupBox {
            VStack(alignment: .leading, spacing: 0) {
                if section == .alwaysHidden, !isOff {
                    Text(loc("Not shown even when hidden icons are open. Hold ⌥ while opening them to see these."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(6)
                }
                if isOff {
                    placeholder(loc("Off. Icons here stay hidden even when the hidden icons are open.")) {
                        Button(loc("Turn On")) { model.actions.turnOnAlwaysHidden() }
                    }
                } else if items.isEmpty {
                    placeholder(emptyText) { EmptyView() }
                } else {
                    KeyboardNavigationRows(items, activate: { model.actions.press($0) }) { row($0) }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
            .contentShape(.rect)
            .dropDestination(for: String.self) { ids, _ in
                guard !isOff else { return false }
                let moving = ids.compactMap(model.item).filter { $0.isMovable && $0.section != section }
                moving.forEach { model.actions.move($0, section) }
                return !moving.isEmpty
            }
        } label: {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if !isOff {
                    Text(items.count, format: .number)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyText: String {
        if !model.hasAccessibility {
            return loc("Needs Accessibility")
        }
        return model.isLoading ? loc("Reading the menu bar…") : loc("Drop items here")
    }

    private func placeholder(_ text: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            action()
        }
        .padding(6)
    }

    private func row(_ item: HiddenBarItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.isMovable ? "line.3.horizontal" : "lock.fill")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 12)
            HiddenBarAppIcon(image: model.icon(item), size: 16)
            Text(item.name)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Text(owner(item))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .opacity(model.busyItem == item.id ? 0.4 : 1)
        .contentShape(.rect)
        .contextMenu { HiddenBarItemMenu(item: item, model: model) }
        .modifier(DraggableItem(item: item))
        .help(item.isMovable ? item.name : loc("macOS keeps this item in the menu bar"))
    }

    private func owner(_ item: HiddenBarItem) -> String {
        guard item.isMovable else { return loc("Fixed") }
        switch item.owner {
        case .macOS: return loc("macOS")
        case .glassWork: return "GlassWork"
        case .app: return item.entry.appName
        }
    }

    // MARK: Footer and permissions

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(loc("Hide Everything Left of GlassWork")) { model.actions.hideEverything() }
                    .disabled(!model.hasAccessibility || HiddenBarItems.isEverythingHidden(model.items))
                Button(loc("Show hidden items")) { model.actions.showBar() }
                Spacer()
                if model.isLoading {
                    ProgressView().controlSize(.small)
                }
                Button {
                    model.actions.refresh()
                } label: {
                    Label(loc("Refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(!model.hasAccessibility || model.isLoading)
            }
            if let reason = hideEverythingDisabledReason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let message = model.message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(loc("The clock and Control Center cannot be moved: macOS keeps them."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Why "Hide Everything Left of GlassWork" is greyed out.
    private var hideEverythingDisabledReason: String? {
        if !model.hasAccessibility {
            return loc("These buttons need Accessibility: allow it above.")
        }
        return HiddenBarItems.isEverythingHidden(model.items) ? loc("Everything on the left is already hidden.") : nil
    }

    private var permissions: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                permission(
                    .accessibility,
                    symbol: "hand.raised",
                    title: loc("Accessibility"),
                    note: loc("Needed to list, open and move menu bar items."),
                    isGranted: model.hasAccessibility
                )
                Divider()
                permission(
                    .screenRecording,
                    symbol: "rectangle.dashed.badge.record",
                    title: loc("Screen Recording"),
                    note: loc("Optional. Shows pictures of the items; without it they show their app's icon and name."),
                    isGranted: model.hasScreenRecording
                )
            }
            .padding(4)
        } label: {
            Text(loc("Permissions")).font(.headline)
        }
    }

    private func permission(
        _ permission: Permission,
        symbol: String,
        title: String,
        note: String,
        isGranted: Bool
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if isGranted {
                Label(loc("Granted"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            } else {
                Button(loc("Open System Settings")) { model.actions.openPermission(permission) }
            }
        }
    }
}

/// Only items that can move are dragged; the clock and Control Center are not.
private struct DraggableItem: ViewModifier {
    let item: HiddenBarItem

    func body(content: Content) -> some View {
        if item.isMovable {
            content.draggable(item.id)
        } else {
            content
        }
    }
}
