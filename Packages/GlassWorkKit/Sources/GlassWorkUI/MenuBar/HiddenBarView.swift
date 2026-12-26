import AppKit
import GlassWorkCore
import SwiftUI

/// The Hidden Bar: a second bar under the menu bar with the items hidden left of ‹. A click opens an item's own
/// menu where the item is; dragging it up into the menu bar keeps it there; its menu moves it without dragging.
public struct HiddenBarView: View {
    @Bindable private var model: HiddenBarModel
    @State private var rows: [MenuBarSection: ClosedRange<Double>] = [:]

    private static let space = "hiddenBar"

    public init(model: HiddenBarModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.hasAccessibility {
                HStack(spacing: 2) {
                    row(.hidden)
                    controls
                }
                if model.showsAlwaysHidden, model.hasAlwaysHidden {
                    Divider().padding(.horizontal, 4)
                    HStack(spacing: 2) {
                        Image(systemName: "eye.slash")
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .help(loc("Always hidden"))
                        row(.alwaysHidden)
                    }
                }
                if let message = model.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }
            } else {
                needsAccess
            }
        }
        .padding(5)
        .coordinateSpace(.named(Self.space))
        .keyboardListNavigation(horizontal: true)
    }

    /// The bar's glass. Applied by the window that shows it: glass does not draw off screen.
    public static let cornerRadius: CGFloat = 12

    @ViewBuilder
    private func row(_ section: MenuBarSection) -> some View {
        if let width = model.maxRowWidth {
            ScrollView(.horizontal, showsIndicators: false) { tiles(section) }
                .frame(width: width)
        } else {
            tiles(section)
        }
    }

    private func tiles(_ section: MenuBarSection) -> some View {
        let items = model.items(in: section)
        return HStack(spacing: 2) {
            if items.isEmpty {
                Text(section == .hidden ? loc("No hidden items") : loc("No always-hidden items"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
            }
            KeyboardNavigationRows(items, activate: { model.actions.press($0) }) { item in
                HiddenBarTile(
                    item: item,
                    picture: model.picture(of: item),
                    icon: model.icon(item),
                    isBusy: model.busyItem == item.id,
                    rows: rows,
                    space: Self.space,
                    model: model
                )
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frame in
            rows[section] = Double(frame.minY) ... Double(frame.maxY)
        }
    }

    private var controls: some View {
        HStack(spacing: 2) {
            Divider().frame(height: 16).padding(.horizontal, 3)
            HiddenBarIconButton(symbol: "magnifyingglass", help: loc("Search menu bar items")) {
                model.actions.openSearch()
            }
            HiddenBarIconButton(symbol: "gearshape", help: loc("Hidden icon settings…")) {
                model.actions.openSettings()
            }
        }
    }

    private var needsAccess: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
            Text(loc("Allow Accessibility to list the hidden items."))
                .font(.callout)
            Button(loc("Open System Settings")) { model.actions.openPermission(.accessibility) }
                .controlSize(.small)
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
    }
}

/// One hidden item: its picture, or its app's icon and name.
private struct HiddenBarTile: View {
    let item: HiddenBarItem
    let picture: NSImage?
    let icon: NSImage?
    let isBusy: Bool
    let rows: [MenuBarSection: ClosedRange<Double>]
    let space: String
    let model: HiddenBarModel
    @State private var offset = CGSize.zero

    var body: some View {
        content
            .frame(height: 26)
            .padding(.horizontal, picture == nil ? 7 : 2)
            .background(
                offset != .zero ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear),
                in: .rect(cornerRadius: 7)
            )
            .opacity(isBusy ? 0.4 : 1)
            .offset(offset)
            .zIndex(offset == .zero ? 0 : 1)
            .contentShape(.rect(cornerRadius: 7))
            .onTapGesture { model.actions.press(item) }
            .gesture(drag)
            .contextMenu { HiddenBarItemMenu(item: item, model: model) }
            .help(item.entry.appName == item.name ? item.name : "\(item.name) · \(item.entry.appName)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.name)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.actions.press(item) }
    }

    @ViewBuilder
    private var content: some View {
        if let picture {
            Image(nsImage: picture)
                .resizable()
                .scaledToFit()
                .frame(height: 22)
        } else {
            HStack(spacing: 5) {
                HiddenBarAppIcon(image: icon, size: 16)
                Text(item.name)
                    .font(.callout)
                    .lineLimit(1)
                    .frame(maxWidth: 160, alignment: .leading)
                    .fixedSize()
            }
        }
    }

    /// Up past the bar's top edge keeps the item in the menu bar; onto the other row moves it there.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(space))
            .onChanged { value in
                guard item.isMovable else { return }
                offset = value.translation
            }
            .onEnded { value in
                offset = .zero
                guard item.isMovable,
                      let target = HiddenBarDragTarget.target(
                          from: item.section,
                          dropY: Double(value.location.y),
                          rows: model.hasAlwaysHidden && model.showsAlwaysHidden ? rows : [:]
                      )
                else { return }
                model.actions.move(item, target)
            }
    }
}

/// Right-click on an item: where it lives, without dragging.
struct HiddenBarItemMenu: View {
    let item: HiddenBarItem
    let model: HiddenBarModel

    var body: some View {
        if item.isMovable {
            Picker(selection: Binding(get: { item.section }, set: { model.actions.move(item, $0) })) {
                ForEach(model.sections, id: \.self) { section in
                    Text(HiddenBarModel.title(section)).tag(section)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
        } else {
            Text(loc("macOS keeps this item in the menu bar"))
        }
        if item.owner == .macOS {
            Divider()
            Button(loc("Hide \(item.name) in System Settings…")) { model.actions.openMenuBarSettings() }
        }
    }
}

/// The owning app's icon, or a neutral mark when the app has none.
struct HiddenBarAppIcon: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "app.dashed")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }
}

/// A plain glyph button that lights up under the pointer, as menu bar items do.
private struct HiddenBarIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .font(.body)
                .frame(width: 28, height: 26)
                .background(
                    isHovered ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear),
                    in: .rect(cornerRadius: 7)
                )
                .contentShape(.rect(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .onHover { inside in if isHovered != inside { isHovered = inside } }
        .help(help)
        .accessibilityLabel(help)
    }
}
