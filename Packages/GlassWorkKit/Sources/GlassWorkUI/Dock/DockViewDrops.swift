import AppKit
import GlassWorkCore
import SwiftUI

extension DockView {
    /// An app on the bar: a drag source, and a target that makes a folder or takes an app out of one.
    @ViewBuilder
    func appTile(_ app: DockApp, item: DockItem, size: CGFloat) -> some View {
        let tile = AppTile(
            app: app,
            size: size,
            isRunning: running.contains(app.path),
            isLaunching: state.launching.contains(app.path),
            showsIndicator: settings.showsRunningIndicators,
            position: position,
            tile: DockTileStates.state(
                for: app,
                badges: state.badges,
                attention: state.attention,
                hidden: state.hidden
            )
        ) { click(app) }
            .contextMenu {
                DockAppMenu(app: app, actions: actions, folders: settings.folders) { state.openCard = $0 }
            }
        if app.isFinder {
            tile.modifier(fileDrop(onto: app, id: item.id, size: size))
        } else {
            tile
                .overlay {
                    DockDragSource(
                        items: { [DockDragItem.tile(payload: app.path, image: DockIcons.icon(for: app.path, size: 48))]
                        },
                        click: { _ in click(app) },
                        dragging: actions.dragging,
                        ended: { point, operation in tileDragEnded(item, at: point, operation: operation) }
                    )
                }
                .modifier(fileDrop(onto: app, id: item.id, size: size))
                .modifier(DockDropHighlight(
                    isTargeted: dropTarget == item.id,
                    size: size,
                    isReady: holdReady == item.id
                ))
        }
    }

    /// Files dropped on an app open with it, and the tile lights up only when the app can open them.
    func fileDrop(onto app: DockApp, id: String, size: CGFloat) -> some ViewModifier {
        DockOpenWithDrop(app: app, id: id, size: size, target: $fileTarget, actions: actions)
    }

    func stackDragItems(_ stack: DockStack, files: [DockFile]) -> [DockDragItem] {
        let image = NSWorkspace.shared.icon(for: .folder)
        if stack.isDownloads, settings.dragsNewestDownload, let newest = DockFileDrag.newestFinished(in: files) {
            return [.file(at: newest.path, image: DockFileIcons.icon(for: newest, size: 48))]
        }
        return [.file(at: stack.path, image: image)]
    }

    func dropFiles(_ urls: [URL], into stack: DockStack) -> Bool {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return false }
        actions.dropFiles(files, stack.path)
        return true
    }

    /// A tile let go far from the bar, where nothing took it, leaves the Dock in a puff of smoke.
    func tileDragEnded(_ item: DockItem, at point: NSPoint, operation: NSDragOperation) {
        guard operation.isEmpty, let bar = actions.barFrame(), DockBarDrop.isOutside(point, bar: bar) else { return }
        NSAnimationEffect.disappearingItemDefault.show(centeredAt: point, size: .zero)
        actions.update { DockLayout.removing(item, from: $0) }
    }

    /// How far a tile steps aside to leave a gap where a dragged tile would go.
    func gapShift(at index: Int, in arrangement: DockArrangement) -> CGSize {
        guard let gap = gap(in: arrangement) else { return .zero }
        let half = DockBarLayout.padding
        let step = index < gap ? -half : half
        return position.isVertical ? CGSize(width: 0, height: step) : CGSize(width: step, height: 0)
    }

    /// The place between tiles a dragged tile would take, if any: over the middle of a tile it is only a gap
    /// until the tile has been held long enough to make a folder.
    func gap(in arrangement: DockArrangement) -> Int? {
        switch barTarget {
        case let .gap(index): index
        case let .onto(index, after):
            arrangement.slots.indices.contains(index) && holdReady == arrangement.slots[index].id ? nil
                : (after ? index + 1 : index)
        case nil: nil
        }
    }

    func barTargetChanged(_ target: DockBarDrop.Target?, arrangement: DockArrangement) {
        guard case let .onto(index, _) = target, arrangement.slots.indices.contains(index),
              case let .item(item) = arrangement.slots[index]
        else {
            dropTarget = nil
            return
        }
        switch item {
        case let .app(app) where !app.isFinder: dropTarget = item.id
        case .folder: dropTarget = item.id
        default: dropTarget = nil
        }
    }

    /// The first item at or after a gap, for a tile to go in front of. Nothing means the end.
    func item(atOrAfter gap: Int, in slots: [DockSlot]) -> DockItem? {
        slots.dropFirst(gap).compactMap { slot -> DockItem? in
            if case let .item(item) = slot { item } else { nil }
        }.first
    }

    func dropOnBar(_ payload: String, _ target: DockBarDrop.Target) {
        let slots = state.arrangement.slots
        let dragged = DockDrag.parse(payload)
        func place(at gap: Int) {
            let before = item(atOrAfter: gap, in: slots)
            if dragged.folder != nil {
                _ = takeOut([payload], before: before)
            } else if let app = app(at: dragged.path) {
                actions.update { DockLayout.moving(.app(app), before: before, in: $0) }
            }
        }
        switch target {
        case let .gap(gap):
            place(at: gap)
        case let .onto(index, after):
            guard slots.indices.contains(index), case let .item(onto) = slots[index] else {
                return place(at: index)
            }
            switch onto {
            case let .folder(folder) where dragged.folder == nil:
                _ = drop([payload]) { app, items in DockLayout.drop(app, into: folder, in: items) }
            case let .app(target) where dragged.folder == nil && holdReady == onto.id:
                _ = makeFolder(dropping: [payload], onto: target)
            case let .app(target) where dragged.folder != nil && holdReady == onto.id:
                _ = takeOut([payload], before: .app(target))
            default:
                place(at: after ? index + 1 : index)
            }
        }
    }

    /// An app dropped on another makes a folder named New Folder, whose card opens with the name ready to change.
    func makeFolder(dropping paths: [String], onto target: DockApp) -> Bool {
        guard !target.isFinder, let path = paths.first, let dragged = app(at: path),
              !dragged.isFinder, dragged.path != target.path else { return false }
        let folder = AppFolder(name: loc("New Folder"), apps: [])
        actions.update { DockLayout.drop(dragged, onto: target, in: $0, making: folder) }
        state.openCard = DockItem.folder(folder).id
        return true
    }

    /// Moves an app dragged out of a folder's card to the top level: in front of an item, or at the folder's side.
    func takeOut(_ payloads: [String], before target: DockItem?) -> Bool {
        guard let payload = payloads.first.map(DockDrag.parse), let id = payload.folder,
              let app = settings.folders.first(where: { $0.id == id })?.apps.first(where: { $0.path == payload.path })
        else { return false }
        actions.update { DockLayout.moveOut(app, ofFolder: id, before: target, in: $0) }
        return true
    }

    /// Applies a drop of an app already in the Dock.
    func drop(_ paths: [String], change: @escaping (DockApp, [DockItem]) -> [DockItem]) -> Bool {
        guard let path = paths.first, let dragged = app(at: path) else { return false }
        actions.update { change(dragged, $0) }
        return true
    }

    func app(at path: String) -> DockApp? {
        settings.items.compactMap { item -> DockApp? in
            if case let .app(app) = item, app.path == DockApp.normalizedPath(path) {
                return app
            }
            return nil
        }.first
    }
}
