import GlassWorkCore
import SwiftUI
import UniformTypeIdentifiers

/// Follows a tile dragged over the bar and tells where it would land. Files are left to the tiles, which take
/// them with their own drop destinations.
struct DockBarDropDelegate: DropDelegate {
    let count: Int
    let size: Double
    let isVertical: Bool
    @Binding var target: DockBarDrop.Target?
    /// The pointer has left the tiles it magnified.
    let entered: () -> Void
    let perform: @MainActor @Sendable (String, DockBarDrop.Target) -> Void

    private var centers: [Double] {
        (0 ..< count).map { DockBarLayout.padding + size / 2 + Double($0) * (size + DockBarLayout.spacing) }
    }

    func validateDrop(info: DropInfo) -> Bool {
        !info.hasItemsConforming(to: [.fileURL]) && info.hasItemsConforming(to: [.utf8PlainText])
    }

    func dropEntered(info: DropInfo) {
        entered()
        update(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .move)
    }

    func dropExited(info _: DropInfo) {
        target = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let target, let provider = info.itemProviders(for: [.utf8PlainText]).first else { return false }
        self.target = nil
        let perform = perform
        _ = provider.loadObject(ofClass: String.self) { string, _ in
            guard let string else { return }
            Task { @MainActor in perform(string, target) }
        }
        return true
    }

    private func update(_ info: DropInfo) {
        let along = isVertical ? info.location.y : info.location.x
        let next = DockBarDrop.target(pointer: along, centers: centers, size: size)
        if next != target {
            target = next
        }
    }
}
