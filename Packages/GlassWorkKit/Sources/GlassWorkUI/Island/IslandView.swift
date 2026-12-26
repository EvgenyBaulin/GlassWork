import AppKit
import GlassWorkCore
import SwiftUI

/// A top-aligned surface. The host positions its center on the screen's notch.
public struct IslandView: View {
    private let store: IslandStore
    private let geometry: IslandGeometry
    private let actions: IslandActions
    private let tracksHover: Bool
    private let appMenuMaxX: CGFloat?
    private let statusItemsMinX: CGFloat?
    /// Freezes time without changing production scheduling.
    var fixedNow: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.windowIsVisible) private var isVisible

    public init(
        store: IslandStore, geometry: IslandGeometry, actions: IslandActions = IslandActions(),
        appMenuMaxX: CGFloat? = nil, statusItemsMinX: CGFloat? = nil, tracksHover: Bool = true
    ) {
        self.store = store
        self.geometry = geometry
        self.actions = actions
        self.tracksHover = tracksHover
        self.appMenuMaxX = appMenuMaxX
        self.statusItemsMinX = statusItemsMinX
    }

    public var body: some View {
        Group {
            if let fixedNow {
                surface(now: fixedNow)
            } else {
                TimelineView(IslandTimelineSchedule(isActive: needsClock && isVisible)) { context in
                    surface(now: context.date)
                        .onChange(of: context.date) { _, date in store.tick(now: date) }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .onHover { inside in
            guard tracksHover else { return }
            if inside {
                store.lifecycle.pointerEntered(at: Date())
            } else {
                store.lifecycle.pointerExited(at: Date())
            }
        }
        .onExitCommand { store.lifecycle.escape() }
        .task(id: store.lifecycle.nextDeadline) {
            guard fixedNow == nil, let deadline = store.lifecycle.nextDeadline else { return }
            do {
                try await Task.sleep(for: .seconds(max(deadline.timeIntervalSinceNow, 0)))
                store.tick(now: Date())
            } catch {}
        }
    }

    private var needsClock: Bool {
        store.lifecycle.phase == .compact || store.lifecycle.phase == .expanded
    }

    /// Something is being dragged to the notch, files or a window, and its card replaces everything else.
    private var isDropping: Bool {
        store.dropPreview != nil || store.windowDrop != nil
    }

    private var surfaceKind: IslandSurfaceKind {
        if isDropping { return .drop }
        return switch store.lifecycle.phase {
        case .idle: .idle
        case .peek: .peek
        case .compact: .compact
        case .expanded: .expanded
        }
    }

    private func presentation(_ event: IslandEvent, now: Date) -> IslandPresentation {
        IslandPresentation(event: event, now: now, locale: locale, timeZone: timeZone)
    }

    @ViewBuilder
    private func surface(now: Date) -> some View {
        if reduceMotion {
            // Replace whole fixed-size surfaces so accessibility uses opacity only, without morphing.
            morphingSurface(now: now)
                .id(surfaceKind)
                .transition(.opacity)
                .animation(IslandMotion.animation(reduceMotion: true), value: surfaceKind)
        } else {
            morphingSurface(now: now)
                .animation(IslandMotion.animation(reduceMotion: false), value: surfaceKind)
        }
    }

    private func morphingSurface(now: Date) -> some View {
        let frame = surfaceFrame(now: now)
        let radius: CGFloat = switch surfaceKind {
        case .idle, .peek: 14
        case .compact: 16
        case .expanded: store.queue.events.isEmpty && !showsMiniWidgets ? 14 : 28
        case .drop: 28
        }
        return IslandShape(radius: radius).fill(.black)
            .frame(width: frame.width, height: frame.height)
            .overlay(alignment: .top) {
                Group {
                    if let preview = store.dropPreview {
                        dropZone(preview)
                            .fixedSize()
                            .transition(contentTransition)
                    } else if let drop = store.windowDrop {
                        windowZone(drop)
                            .fixedSize()
                            .transition(contentTransition)
                    } else {
                        phaseSurface(now: now, height: frame.height)
                    }
                }
                // Outgoing cards retain their original layout while the outline shrinks around them.
                .frame(width: frame.width, height: frame.height, alignment: .top)
                .clipShape(IslandShape(radius: radius))
            }
            .offset(x: frame.midX - geometry.notch.midX)
            .opacity(geometry.hasNotch || needsClock || isDropping ? 1 : 0)
    }

    private var contentTransition: AnyTransition {
        reduceMotion ? .opacity : IslandMotion.contentTransition
    }

    private func dropZone(_ preview: IslandDropPreview) -> some View {
        IslandShelfDropZone(preview: preview)
            .padding(.horizontal, 16)
            .padding(.top, geometry.notch.height + 12)
            .padding(.bottom, 16)
            .frame(width: expandedWidth)
            .accessibilityLabel(loc("GlassWork Island, \(loc("Drop to park on the Shelf"))"))
    }

    @ViewBuilder
    private func phaseSurface(now: Date, height: CGFloat) -> some View {
        switch store.lifecycle.phase {
        case .idle, .peek:
            let peek = store.lifecycle.phase == .peek
            Color.clear
                .frame(
                    width: peek ? geometry.peekFrame.width : geometry.notch.width,
                    height: peek ? geometry.peekFrame.height : geometry.notch.height
                )
                .contentShape(.rect)
                .onTapGesture { store.lifecycle.clicked() }
                .accessibilityLabel(loc("GlassWork Island"))
                .transition(contentTransition)
        case .compact:
            compact(now: now)
                .fixedSize()
                .transition(contentTransition)
        case .expanded:
            expanded(now: now, height: max(0, height - geometry.notch.height - 12 - footerHeight))
                .fixedSize()
                .transition(contentTransition)
        }
    }

    private func compact(now: Date) -> some View {
        let wings = store.queue.wings
        let left = wings.left.map { presentation($0, now: now) }
        let right = wings.right.map { presentation($0, now: now) }
        let layout = compactWings(now: now)
        return HStack(spacing: 0) {
            if let left {
                compactLeading(left, iconOnly: layout.isLeftIconOnly, isAlone: right == nil)
                    .frame(width: layout.left, alignment: .leading).clipped()
            }
            Color.clear.frame(width: geometry.notch.width)
            if let item = right ?? left {
                let moved = store.showsCompactLabels && layout.movesLabelRight
                    ? left?.compactLeadingText(isAlone: right == nil).text : nil
                compactTrailing(item, showsIcon: right != nil, moved: moved)
                    .frame(width: layout.right, height: geometry.notch.height, alignment: .leading)
                    .clipped()
                    .overlay(alignment: .bottom) {
                        if wings.hasMore {
                            Circle().fill(.white.opacity(0.6)).frame(width: 4, height: 4).offset(y: -2)
                        }
                    }
            }
        }
        .font(.system(size: 13))
        .frame(height: geometry.notch.height)
        .contentShape(.rect)
        .onTapGesture { store.lifecycle.clicked() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loc("GlassWork Island, \(left?.title ?? "")"))
        .accessibilityValue(
            [left?.compactValue, right?.title, right?.compactValue].compactMap(\.self)
                .joined(separator: ", ")
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { store.lifecycle.clicked() }
    }

    /// `moved` is the left wing's text when the menus leave it no room.
    private func compactTrailing(_ item: IslandPresentation, showsIcon: Bool, moved: String?) -> some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            if showsIcon {
                Image(systemName: item.symbol).foregroundStyle(item.tint)
            }
            if let moved, !moved.isEmpty {
                Text(moved).lineLimit(1)
            }
            Text(item.compactValue)
                .font(.system(size: 13, weight: .medium, design: item.design(ofValue: item.compactValue)))
                .foregroundStyle(item.tint).lineLimit(1)
                .layoutPriority(1)
        }
        .padding(.trailing, 15)
    }

    private func compactLeading(_ item: IslandPresentation, iconOnly: Bool, isAlone: Bool) -> some View {
        let words = item.compactLeadingText(isAlone: isAlone)
        let text = store.showsCompactLabels && !iconOnly ? words.text : ""
        return ViewThatFits(in: .horizontal) {
            // The title is the first to go: it never pushes the time out.
            if !text.isEmpty, let detail = words.detail {
                leadingRow(item, text: text, detail: detail)
            }
            leadingRow(item, text: text, detail: nil)
        }
        .padding(.leading, 15)
    }

    private func leadingRow(_ item: IslandPresentation, text: String, detail: String?) -> some View {
        HStack(spacing: 6) {
            if item.event.kind == .nowPlaying {
                IslandLevelBars(tint: item.tint)
            } else {
                Image(systemName: item.symbol).foregroundStyle(item.tint)
            }
            if !text.isEmpty {
                Text(text).lineLimit(1)
            }
            if let detail {
                Text(detail).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func expanded(now: Date, height: CGFloat) -> some View {
        let pages = store.queue.pages
        if showsMiniWidgets {
            miniWidgetsSurface(height: height)
        } else if pages.indices.contains(store.page) {
            let event = pages[store.page]
            VStack(spacing: 4) {
                ScrollView {
                    IslandExpandedCard(presentation: presentation(event, now: now), actions: actions)
                        .id(event.id)
                        .transition(.opacity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: height)
                if pages.count > 1 {
                    pageDots(pages)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, geometry.notch.height + 12)
            .padding(.bottom, pages.count > 1 ? 6 : 16)
            .frame(width: expandedWidth)
            .onTapGesture { store.lifecycle.clicked() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(loc("GlassWork Island, \(presentation(event, now: now).title)"))
            .accessibilityAction(named: loc("Dismiss")) {
                store.dismiss(id: event.id)
                actions.dismiss(event.id)
            }
        } else {
            Color.clear
                .frame(width: geometry.notch.width, height: geometry.notch.height)
        }
    }

    private func miniWidgetsSurface(height: CGFloat) -> some View {
        VStack(spacing: 4) {
            ScrollView {
                IslandMiniWidgetsCard(store: store, actions: actions)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: height)
        }
        .padding(.horizontal, 16)
        .padding(.top, geometry.notch.height + 12)
        .padding(.bottom, 16)
        .frame(width: expandedWidth)
        .onTapGesture {
            if !store.isEditingWidgets {
                store.lifecycle.clicked()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(loc("GlassWork Island, \(loc("Opened by you · your widgets"))"))
    }

    private func pageDots(_ pages: [IslandEvent]) -> some View {
        HStack(spacing: 5) {
            ForEach(Array(pages.enumerated()), id: \.element.id) { index, event in
                Button {
                    store.showPage(index)
                    actions.openPage(index)
                } label: {
                    Circle().fill(index == store.page ? .white : .white.opacity(0.35)).frame(width: 5, height: 5)
                        .padding(.vertical, 3)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(presentation(event, now: fixedNow ?? Date()).title)
                .accessibilityAddTraits(index == store.page ? .isSelected : [])
            }
        }
    }

    /// Screen-space bounds shared with the panel host. Compact wings retain the camera's center.
    public func surfaceFrame(now: Date) -> CGRect {
        if store.dropPreview != nil {
            return geometry.expandedFrame(size: CGSize(
                width: expandedWidth, height: geometry.notch.height + 12 + IslandShelfDropZone.height + 16
            ))
        }
        if store.windowDrop != nil {
            return geometry.expandedFrame(size: TileDropGrid.cardSize(notchHeight: geometry.notch.height))
        }
        return switch store.lifecycle.phase {
        case .idle: geometry.notch
        case .peek: geometry.peekFrame
        case .compact:
            geometry.compactFrame(leftWing: compactWings(now: now).left, rightWing: compactWings(now: now).right)
        case .expanded:
            store.queue.events.isEmpty && !showsMiniWidgets ? geometry.notch : geometry.expandedFrame(size: CGSize(
                width: expandedWidth,
                height: geometry.notch.height + 12 + cardHeight(now: now) + footerHeight
            ))
        }
    }

    /// Uses the same curved outline as the visible surface, including its ears at the screen edge.
    public func contains(_ point: CGPoint, in frame: CGRect) -> Bool {
        let radius: CGFloat = switch store.lifecycle.phase {
        case _ where isDropping: 28
        case .idle, .peek: 14
        case .compact: 16
        case .expanded: store.queue.events.isEmpty && !showsMiniWidgets ? 14 : 28
        }
        return IslandShape(radius: radius).path(in: CGRect(origin: .zero, size: frame.size))
            .contains(CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y))
    }

    private var expandedWidth: CGFloat {
        min(480, max(380, geometry.notch.width + 32))
    }

    private var footerHeight: CGFloat {
        store.queue.pages.count > 1 ? 21 : 16
    }

    /// Opened by the user with no event to show: the mini widgets fill the card.
    private var showsMiniWidgets: Bool {
        store.lifecycle.opensWidgets && store.queue.events.isEmpty
    }

    private func cardHeight(now: Date) -> CGFloat {
        if showsMiniWidgets {
            let card = IslandMiniWidgetsCard(store: store, actions: actions)
                .frame(width: expandedWidth - 32)
                .environment(\.locale, locale)
                .environment(\.timeZone, timeZone)
            let height = NSHostingView(rootView: card).fittingSize.height
            return min(height, max(0, geometry.maxExpandedHeight - geometry.notch.height - 12 - footerHeight))
        }
        let pages = store.queue.pages
        guard pages.indices.contains(store.page) else { return 0 }
        let card = IslandExpandedCard(presentation: presentation(pages[store.page], now: now), actions: actions)
            .frame(width: expandedWidth - 32)
            .environment(\.locale, locale)
            .environment(\.timeZone, timeZone)
        let height = NSHostingView(rootView: card).fittingSize.height
        return min(height, max(0, geometry.maxExpandedHeight - geometry.notch.height - 12 - footerHeight))
    }

    private func compactWings(now: Date) -> IslandWings {
        let occupants = store.queue.wings
        let left = occupants.left.map { presentation($0, now: now) }
        let right = occupants.right.map { presentation($0, now: now) }
        let words = left?.compactLeadingText(isAlone: right == nil)
        let detail = words?.detail.map { textWidth($0) + 6 } ?? 0
        let wantedLeft = store.showsCompactLabels ? wingWidth(words?.text ?? "", detail: detail) : 44
        let menuMaxX = appMenuMaxX ?? geometry.notch.minX - wantedLeft
        let movesLabel = geometry.notch.minX - menuMaxX < wantedLeft
        let item = right ?? left
        // The gap at the notch, the icon, a short value and the margin at the edge. The value is measured in the
        // font it is drawn with: figures in code type are wider than the same figures in text.
        let value = item
            .map { textWidth($0.compactValue, weight: .medium, design: $0.design(ofValue: $0.compactValue)) }
            ?? 0
        let icon = right.map { symbolWidth($0.symbol) + 6 } ?? 0
        let minimumRight = right == nil && value == 0 ? 0 : (6 + icon + min(value, 110) + 15).rounded(.up)
        let wantedRight = max(80, textWidth(item?.compactValue ?? "") + (right == nil ? 30 : 52), minimumRight)
            + (store.showsCompactLabels && movesLabel ? textWidth(words?.text ?? "") + 6 : 0)
        return IslandGeometry.wings(
            appMenuMaxX: menuMaxX, statusItemsMinX: statusItemsMinX ?? geometry.notch.maxX + wantedRight,
            notch: geometry.notch, wanted: wantedLeft, wanted: wantedRight, iconOnly: 44, minimumRight: minimumRight
        )
    }

    private func textWidth(
        _ text: String, weight: NSFont.Weight = .regular, design: Font.Design = .default
    ) -> CGFloat {
        let font = design == .monospaced
            ? NSFont.monospacedSystemFont(ofSize: 13, weight: weight)
            : NSFont.systemFont(ofSize: 13, weight: weight)
        return (text as NSString).size(withAttributes: [.font: font]).width
    }

    private func symbolWidth(_ name: String) -> CGFloat {
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
        return symbol?.size.width.rounded(.up) ?? 20
    }

    private func wingWidth(_ label: String, detail: CGFloat) -> CGFloat {
        min(max(textWidth(label) + detail + 52, 80), 220)
    }
}

private extension IslandView {
    func windowZone(_ drop: IslandWindowDrop) -> some View {
        IslandWindowDropZone(drop: drop)
            .padding(.horizontal, TileDropGrid.margin)
            .padding(.top, geometry.notch.height + TileDropGrid.topPadding)
            .padding(.bottom, TileDropGrid.margin)
            .frame(width: TileDropGrid.cardWidth)
            .accessibilityLabel(loc("GlassWork Island, \(loc("Drop on a layout"))"))
    }
}
