import AppKit
import GlassWorkCore
import SwiftUI

/// The glyphs the design draws for the Dock tools. Each lies in an 18 pt square; the numbers are where the exported
/// file sits in it, strokes included.
enum DockGlyph {
    case qrCode, key, textT
    case layers, bolt, calc, smile, book, swap, search
    case photo, camera, person, lock

    var asset: String {
        switch self {
        case .qrCode: "DockGlyphQR"
        case .key: "DockGlyphKey"
        case .textT: "DockGlyphTextT"
        case .layers: "DockGlyphLayers"
        case .bolt: "DockGlyphBolt"
        case .calc: "DockGlyphCalc"
        case .smile: "DockGlyphSmile"
        case .book: "DockGlyphBook"
        case .swap: "DockGlyphSwap"
        case .search: "DockGlyphSearch"
        case .photo: "DockGlyphPhoto"
        case .camera: "DockGlyphCamera"
        case .person: "DockGlyphPerson"
        case .lock: "DockGlyphLock"
        }
    }

    /// Size of the artwork in the 18 pt square, strokes included.
    var size: CGSize {
        switch self {
        case .qrCode, .key, .smile: CGSize(width: 15, height: 15)
        case .textT, .book, .swap, .search: CGSize(width: 13.5, height: 13.5)
        case .layers: CGSize(width: 15, height: 12.75)
        case .bolt: CGSize(width: 12.75, height: 16.5)
        case .calc: CGSize(width: 12, height: 16.5)
        case .photo: CGSize(width: 15, height: 13.5)
        case .camera: CGSize(width: 16.5, height: 10.5)
        case .person: CGSize(width: 13.5, height: 14.25)
        case .lock: CGSize(width: 12, height: 15)
        }
    }

    /// Top left corner of the artwork in the 18 pt square.
    var corner: CGPoint {
        switch self {
        case .qrCode, .layers, .smile: CGPoint(x: 1.5, y: 1.5)
        case .key: CGPoint(x: 1.5, y: 0.75)
        case .textT, .book, .swap, .search: CGPoint(x: 2.25, y: 2.25)
        case .bolt: CGPoint(x: 2.25, y: 0.75)
        case .calc: CGPoint(x: 3, y: 0.75)
        case .photo: CGPoint(x: 1.5, y: 2.25)
        case .camera: CGPoint(x: 0.75, y: 3.75)
        case .person: CGPoint(x: 2.25, y: 2.25)
        case .lock: CGPoint(x: 3, y: 1.5)
        }
    }

    static func of(_ module: ModuleID) -> DockGlyph? {
        switch module {
        case .qrCode: .qrCode
        case .generator: .key
        case .textTools: .textT
        case .shortcuts: .layers
        case .calculator: .calc
        case .emoji: .smile
        case .dictionary: .book
        case .converter: .swap
        default: nil
        }
    }

    /// The glyph on a card's icon: the tile's own, or one for a card whose tile shows something else.
    static func card(_ module: ModuleID) -> DockGlyph? {
        switch module {
        case .photoFrame: .photo
        case .mirror: .camera
        default: of(module)
        }
    }
}

/// A glyph in the colour of the surroundings, drawn at `box` points for the design's 18.
struct DockGlyphView: View {
    let glyph: DockGlyph
    var box: Double = 18

    var body: some View {
        let scale = box / 18
        Image(glyph.asset, bundle: .module)
            .renderingMode(.template)
            .resizable()
            .frame(width: glyph.size.width * scale, height: glyph.size.height * scale)
            .padding(.leading, glyph.corner.x * scale)
            .padding(.top, glyph.corner.y * scale)
            .frame(width: box, height: box, alignment: .topLeading)
    }
}

extension View {
    /// Puts a view at a point of a card laid out on fixed coordinates, as the design draws it.
    func placed(_ x: Double, _ y: Double) -> some View {
        padding(.leading, x).padding(.top, y)
    }
}

/// A card of the design's fixed layout: 320 wide, with the icon, the name and the widget's own content.
struct DockUtilityCard<Content: View>: View {
    static var width: Double {
        320
    }

    let module: ModuleID
    let height: Double
    /// The name's colour, where the design colours it by state instead of the module.
    var titleTint: Color?
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(module.tint)
                if let glyph = DockGlyph.card(module) {
                    DockGlyphView(glyph: glyph).foregroundStyle(.white)
                } else if let glyph = DevGlyph.of(module) {
                    DevGlyphView(glyph: glyph, box: glyph.cardBox).foregroundStyle(.white)
                }
            }
            .frame(width: 28, height: 28)
            .placed(15, 13)
            Text(module.title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle((titleTint ?? module.tint).asText)
                .placed(51, 20)
            content
        }
        .frame(width: Self.width, height: height, alignment: .topLeading)
        .keyboardListNavigation(
            columns: module == .emoji ? 8 : module == .shortcuts ? 2 : 1,
            horizontal: module == .emoji || module == .shortcuts,
            searchField: module == .emoji
        )
    }
}

/// The text colours of a card, as fractions of the primary colour: white in the dark, black in the light.
enum DockUtilityInk {
    static let strong = Color.primary
    static let soft = Color.primary.opacity(0.8)
    static let secondary = Color.primary.opacity(0.6)
    static let tertiary = Color.primary.opacity(0.35)
    static let field = Color.primary.opacity(0.08)
    static let chip = Color.primary.opacity(0.1)
    static let control = Color.primary.opacity(0.12)
    static let track = Color.primary.opacity(0.14)
}

/// A button of the design: 28 high, left-aligned label, radius 10. Primary is the selection blue.
struct DockUtilityButton: View {
    static let selectionBlue = Color(red: 0.145, green: 0.388, blue: 0.922)

    let title: String
    var width: Double
    var isPrimary = false
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isPrimary ? Color.white : DockUtilityInk.strong)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(width: width, height: 28, alignment: .leading)
                .background(isPrimary ? Self.selectionBlue : DockUtilityInk.control)
                .clipShape(.rect(cornerRadius: 10))
                .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

/// A thin bar, 4 high, filled from the left.
struct DockUtilityBar: View {
    let fraction: Double
    let tint: Color
    let width: Double

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(DockUtilityInk.track)
            Capsule().fill(tint).frame(width: width * min(max(fraction, 0), 1))
        }
        .frame(width: width, height: 4)
        .clipShape(.rect(cornerRadius: 2))
    }
}

/// What the cards put on the pasteboard.
@MainActor
enum DockPasteboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// A password stays out of clipboard histories, which skip what is marked concealed.
    static func copyConcealed(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    }

    static func copy(png: Data) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
    }

    static func text() -> String? {
        NSPasteboard.general.string(forType: .string)
    }
}

/// "Copied" for a moment after a copy.
@MainActor
@Observable
final class CopiedFlash {
    private(set) var isShowing = false
    private var task: Task<Void, Never>?

    func show() {
        isShowing = true
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled {
                isShowing = false
            }
        }
    }
}
