import GlassWorkCore
import SwiftUI

/// What the QR Code, Generator and Text Tools tiles show. Laid out on the design's 56 pt tile and scaled.
struct DockUtilityTileFace: View {
    let module: ModuleID
    let size: CGFloat
    var passwordLength = PasswordOptions.defaultLength

    private var unit: CGFloat {
        size / 56
    }

    var body: some View {
        switch module {
        case .qrCode: codeFace
        case .generator: generator
        case .shortcuts, .calculator, .emoji, .dictionary, .converter: DockToolTileFace(module: module, size: size)
        default: textTools
        }
    }

    /// Eight by eight modules of a code, as drawn: the tile shows the kind of thing it makes.
    private static let qrRows: [[Int]] = [
        [0, 1, 2, 4, 5, 6, 7], [2, 4, 5, 6, 7], [0, 2, 3, 4, 6], [2, 4, 5, 6],
        [0, 2, 5, 7], [1, 5], [1, 3, 4, 5, 7], [0, 1, 2, 4, 5],
    ]

    private var codeFace: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5 * unit).fill(.white).frame(width: 40 * unit, height: 40 * unit)
                .padding(7 * unit)
            Canvas { context, _ in
                for (row, columns) in Self.qrRows.enumerated() {
                    for column in columns {
                        let rect = CGRect(
                            x: Double(column) * 4 * unit,
                            y: Double(row) * 4 * unit,
                            width: 4 * unit,
                            height: 4 * unit
                        )
                        context.fill(Path(rect), with: .color(QRCodeImage.ink), style: FillStyle(antialiased: false))
                    }
                }
            }
            .frame(width: 32 * unit, height: 32 * unit)
            .padding(11 * unit)
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }

    private var generator: some View {
        ZStack(alignment: .top) {
            DockGlyphView(glyph: .key, box: 16 * unit)
                .foregroundStyle(Palette.green)
                .padding(.top, 5 * unit)
            Text("••••••")
                .font(.system(size: 11 * unit, weight: .bold))
                .padding(.top, 22 * unit)
            Text(loc("\(passwordLength) chars"))
                .font(.system(size: 7.5 * unit))
                .foregroundStyle(DockUtilityInk.secondary)
                .padding(.top, 38 * unit)
        }
        .frame(width: size, height: size, alignment: .top)
    }

    private var textTools: some View {
        ZStack(alignment: .top) {
            Text("Aa")
                .font(.system(size: 18 * unit, weight: .bold))
                .padding(.top, 7 * unit)
            Text("abc→ABC")
                .font(.system(size: 7.5 * unit))
                .foregroundStyle(DockUtilityInk.secondary)
                .padding(.top, 35 * unit)
        }
        .frame(width: size, height: size, alignment: .top)
    }
}
