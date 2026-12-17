import AppKit
import GlassWorkCore
import SwiftUI

/// The QR Code card of the Dock: a code for the text, copied or saved as a picture.
struct QRCodePanel: View {
    @Environment(\.panelActions) private var actions
    @State private var text = ""
    @State private var fromClipboard = false
    @State private var flash = CopiedFlash()

    var body: some View {
        let matrix = QRCode.matrix(for: text)
        QRCodeCard(
            text: $text,
            matrix: matrix,
            fromClipboard: fromClipboard,
            copied: flash.isShowing,
            onCopy: {
                guard let matrix, let png = QRCode.pngData(for: matrix) else { return }
                DockPasteboard.copy(png: png)
                flash.show()
            },
            onSave: { save(matrix) }
        )
        .task {
            // Only looks where macOS already allows it: asking for access is left to the switch in Settings.
            guard text.isEmpty, actions.isPasteAllowed(),
                  let pasted = DockPasteboard.text()?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !pasted.isEmpty
            else { return }
            text = pasted
            fromClipboard = true
        }
    }

    private func save(_ matrix: QRMatrix?) {
        guard let matrix, let png = QRCode.pngData(for: matrix) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = loc("QR Code") + ".png"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? png.write(to: url, options: .atomic)
        }
    }
}

struct QRCodeCard: View {
    @Binding var text: String
    let matrix: QRMatrix?
    var fromClipboard = false
    var copied = false
    var onCopy: () -> Void = {}
    var onSave: () -> Void = {}

    private var caption: String {
        if text.utf8.count > QRCode.maxBytes {
            loc("The text is too long for a code")
        } else if fromClipboard {
            loc("From clipboard · edit text to regenerate")
        } else {
            loc("Type or paste text to make a code")
        }
    }

    var body: some View {
        DockUtilityCard(module: .qrCode, height: 236) {
            QRCodeImage(matrix: matrix).placed(15, 51)
            TextField(
                "",
                text: $text,
                prompt: Text(loc("Text or link"))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(DockUtilityInk.tertiary),
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .lineLimit(1 ... 4)
            .frame(width: 132, alignment: .leading)
            .placed(171, 57)
            DockUtilityButton(title: copied ? loc("Copied") : loc("Copy image"), width: 132, action: onCopy)
                .disabled(matrix == nil)
                .placed(171, 119)
            DockUtilityButton(title: loc("Save PNG…"), width: 132, action: onSave)
                .disabled(matrix == nil)
                .placed(171, 155)
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(DockUtilityInk.tertiary)
                .placed(15, 205)
        }
    }
}

/// The code on its white square: dark on white in both themes, as a scanner needs it.
struct QRCodeImage: View {
    let matrix: QRMatrix?
    static let ink = Color(red: 0.114, green: 0.114, blue: 0.122)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.white)
            if let matrix {
                Canvas { context, size in
                    let module = size.width / Double(matrix.size)
                    for row in 0 ..< matrix.size {
                        for column in 0 ..< matrix.size where matrix.isDark(column: column, row: row) {
                            let rect = CGRect(
                                x: Double(column) * module,
                                y: Double(row) * module,
                                width: module,
                                height: module
                            )
                            // No smoothing, so neighbouring modules meet without a seam.
                            context.fill(Path(rect), with: .color(Self.ink), style: FillStyle(antialiased: false))
                        }
                    }
                }
                .padding(10)
            } else {
                Image(systemName: "qrcode").font(.system(size: 40)).foregroundStyle(.black.opacity(0.15))
            }
        }
        .frame(width: 140, height: 140)
    }
}
