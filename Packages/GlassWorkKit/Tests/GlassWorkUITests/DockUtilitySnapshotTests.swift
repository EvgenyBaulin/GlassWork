import AppKit
import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The QR Code, Generator and Text Tools widgets of the Dock: their tiles and cards, in both themes.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DockUtilitySnapshotTests {
    private func tile(_ module: ModuleID) -> some View {
        WidgetTile(module: module, size: 56, monitor: SystemMonitor(), animates: false, click: {}, hold: {})
            .padding(8)
    }

    @Test(arguments: [ModuleID.qrCode, .generator, .textTools], [true, false])
    func tiles(module: ModuleID, dark: Bool) {
        assertPanel(tile(module), width: 72, height: 72, dark: dark, name: "dock-\(module.rawValue)-tile")
    }

    @Test(arguments: [true, false])
    func qrCard(dark: Bool) {
        let text = "https://glasswork.app"
        let card = QRCodeCard(text: .constant(text), matrix: QRCode.matrix(for: text), fromClipboard: true)
        assertPanel(card, width: 320, height: 236, dark: dark, name: "dock-qr-card")
    }

    @Test(arguments: [true, false])
    func qrCardEmpty(dark: Bool) {
        let card = QRCodeCard(text: .constant(""), matrix: nil)
        assertPanel(card, width: 320, height: 236, dark: dark, name: "dock-qr-card-empty")
    }

    @Test(arguments: [true, false])
    func qrCardTooLong(dark: Bool) {
        let text = String(repeating: "a", count: QRCode.maxBytes + 1)
        let card = QRCodeCard(text: .constant(text), matrix: QRCode.matrix(for: text))
        assertPanel(card, width: 320, height: 236, dark: dark, name: "dock-qr-card-long")
    }

    @Test(arguments: [true, false])
    func generatorCard(dark: Bool) {
        let card = GeneratorCard(password: "k7#Qm-v9Lp!2xR4t@Ne8", options: PasswordOptions())
        assertPanel(card, width: 320, height: 226, dark: dark, name: "dock-generator-card")
    }

    @Test(arguments: [true, false])
    func generatorCardWeak(dark: Bool) {
        var options = PasswordOptions()
        options.length = 8
        options.symbols = false
        options.numbers = false
        let card = GeneratorCard(password: "kQmvLpxR", options: options, copied: true)
        assertPanel(card, width: 320, height: 226, dark: dark, name: "dock-generator-card-weak")
    }

    @Test(arguments: [true, false])
    func textToolsCard(dark: Bool) {
        let card = TextToolsCard(text: .constant("glass work dock"), transform: .titleCase)
        assertPanel(card, width: 320, height: 236, dark: dark, name: "dock-texttools-card")
    }

    @Test(arguments: [true, false])
    func textToolsCardSnake(dark: Bool) {
        let card = TextToolsCard(text: .constant("Glass Work: Dock"), transform: .snakeCase, copied: true)
        assertPanel(card, width: 320, height: 236, dark: dark, name: "dock-texttools-card-snake")
    }

    @Test(arguments: [true, false])
    func textToolsCardEmpty(dark: Bool) {
        let card = TextToolsCard(text: .constant(""), transform: .titleCase)
        assertPanel(card, width: 320, height: 236, dark: dark, name: "dock-texttools-card-empty")
    }
}
