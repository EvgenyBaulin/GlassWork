import AppKit
import GlassWorkCore
import SwiftUI
import UniformTypeIdentifiers

/// What a drag out of the Dock carries, and how it looks under the pointer.
struct DockDragItem {
    let writer: any NSPasteboardWriting
    let image: NSImage

    /// An app tile moved inside the Dock: the Dock's own tiles read it back as text.
    static func tile(payload: String, image: NSImage) -> DockDragItem {
        let item = NSPasteboardItem()
        item.setString(DockDrag.payload(path: payload), forType: .string)
        return DockDragItem(writer: item, image: image)
    }

    /// A real file: other apps get its file URL and, lazily, its content under the file's type.
    static func file(at path: String, image: NSImage) -> DockDragItem {
        DockDragItem(writer: DockFileWriter(url: URL(filePath: path)), image: image)
    }
}

/// Writes a file URL the way Finder does, and the file's content under its type for receivers that read that.
private final class DockFileWriter: NSObject, NSPasteboardWriting {
    private let url: NSURL
    private let contentType: NSPasteboard.PasteboardType?

    init(url: URL) {
        self.url = url as NSURL
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey])
        if values?.isDirectory != true, let type = values?.contentType, !type.identifier.hasPrefix("dyn.") {
            contentType = NSPasteboard.PasteboardType(type.identifier)
        } else {
            contentType = nil
        }
    }

    func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        var types = url.writableTypes(for: pasteboard)
        if let contentType, !types.contains(contentType) {
            types.append(contentType)
        }
        return types
    }

    func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard)
        -> NSPasteboard.WritingOptions
    {
        type == contentType ? .promised : url.writingOptions(forType: type, pasteboard: pasteboard)
    }

    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        if type == contentType {
            return try? Data(contentsOf: url as URL, options: .mappedIfSafe)
        }
        return url.pasteboardPropertyList(forType: type)
    }
}

/// The keys held when a tile or file was clicked.
struct DockClickKeys {
    var command = false
    var shift = false
    var option = false
}

/// Takes the left mouse over a tile or file: a click runs `click`, and moving a few points drags what `items`
/// returns, at once, with no long press. The view looks through to everything else, so context menus, hover
/// and tooltips of the view under it still work.
struct DockDragSource: NSViewRepresentable {
    /// Called when a drag starts; empty means nothing to drag and the press is ignored.
    var items: () -> [DockDragItem]
    var click: (DockClickKeys) -> Void
    /// True from the start of a drag to its end: the Dock stays out while files are on their way.
    var dragging: (Bool) -> Void = { _ in }
    /// Where the drag ended, in screen coordinates, and what the receiver did with it.
    var ended: (NSPoint, NSDragOperation) -> Void = { _, _ in }

    func makeNSView(context _: Context) -> DockDragView {
        DockDragView()
    }

    func updateNSView(_ view: DockDragView, context _: Context) {
        view.source = self
    }
}

final class DockDragView: NSView, NSDraggingSource {
    var source: DockDragSource?
    private var pressed: NSEvent?
    private var isDragging = false

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let event = NSApp.currentEvent else { return nil }
        let isPrimary = event.type == .leftMouseDown && !event.modifierFlags.contains(.control)
        return isPrimary ? super.hitTest(point) : nil
    }

    override func mouseDown(with event: NSEvent) {
        pressed = event
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed, !isDragging, let source else { return }
        let start = pressed.locationInWindow
        let now = event.locationInWindow
        guard hypot(now.x - start.x, now.y - start.y) >= DockFileDrag.startDistance else { return }
        let items = source.items()
        guard !items.isEmpty else { return }
        isDragging = true
        let origin = convert(start, from: nil)
        let dragItems = items.enumerated().map { index, item -> NSDraggingItem in
            let dragItem = NSDraggingItem(pasteboardWriter: item.writer)
            let size = item.image.size
            let shift = Double(min(index, 4)) * 4
            dragItem.setDraggingFrame(
                NSRect(
                    x: origin.x - size.width / 2 + shift,
                    y: origin.y - size.height / 2 - shift,
                    width: size.width,
                    height: size.height
                ),
                contents: item.image
            )
            return dragItem
        }
        let session = beginDraggingSession(with: dragItems, event: pressed, source: self)
        session.draggingFormation = .pile
        session.animatesToStartingPositionsOnCancelOrFail = true
        source.dragging(true)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed != nil, !isDragging else { return }
        pressed = nil
        let flags = event.modifierFlags
        source?.click(DockClickKeys(
            command: flags.contains(.command),
            shift: flags.contains(.shift),
            option: flags.contains(.option)
        ))
    }

    func draggingSession(_: NSDraggingSession, sourceOperationMaskFor _: NSDraggingContext)
        -> NSDragOperation
    {
        [.copy, .move, .generic, .link]
    }

    func draggingSession(_: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        pressed = nil
        isDragging = false
        source?.dragging(false)
        source?.ended(screenPoint, operation)
    }
}
