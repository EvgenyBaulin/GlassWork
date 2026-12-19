import GlassWorkCore
import SwiftUI

struct ColoursPanel: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions

    private var options: [String: String] {
        actions.moduleOptions(.colours)
    }

    /// The format whose row was copied last, shown with a tick until the panel closes.
    @State private var copied: ColourFormat?
    @State private var showsHistory = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let store = monitor.everyday
        PanelFrame(module: .colours, subtitle: copied == nil ? "" : loc("Copied")) {
            VStack(alignment: .leading, spacing: 0) {
                if let hex = store.data.colors.first {
                    card(hex)
                    VStack(spacing: 2) {
                        KeyboardNavigationRows(ColourFormat.allCases, id: \.self, activate: { copy($0, hex: hex) }) {
                            formatRow(
                                $0,
                                hex: hex
                            )
                        }
                    }
                    .padding(.top, 8)
                    .padding(.horizontal, -6)
                }
                HStack {
                    Button(store.data.colors.isEmpty ? loc("Pick a colour") : loc("Pick again")) { pick(store) }
                        .buttonStyle(EverydayButtonStyle(fills: true))
                        .frame(width: 130)
                    Spacer(minLength: 8)
                    if !store.data.colors.isEmpty {
                        Button(loc("History")) { showsHistory.toggle() }
                            .buttonStyle(EverydayButtonStyle(kind: .secondary, fills: true))
                            .frame(width: 90)
                    }
                }
                .padding(.top, store.data.colors.isEmpty ? 0 : 10)
                if showsHistory {
                    history(store).padding(.top, 12)
                }
            }
        }
    }

    /// The last colour picked, large, with its hex and a pill once a format was copied.
    private func card(_ hex: String) -> some View {
        let text = ColourFormat.hex.text(hex: hex, isUppercase: true, hasHash: true)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12).fill(Color(hex: hex))
            HStack(alignment: .top) {
                Text(verbatim: text)
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                if copied != nil {
                    HStack(spacing: 4) {
                        EverydayGlyph(name: "ColoursCheck", width: 9.33333, height: 7, box: 14, color: .white)
                        Text(loc("Copied")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 9)
                    .frame(height: 24)
                    .background(.white.opacity(0x38 / 255), in: Capsule())
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
        }
        .frame(height: 88)
    }

    /// `HEX  #6B5BB5  ⧉`: one format of the colour; a click copies it.
    private func formatRow(_ value: ColourFormat, hex: String) -> some View {
        let ink = EverydayInk(scheme: scheme)
        let text = value.text(
            hex: hex,
            isUppercase: options.flag(ItemOption.colourUppercase, default: true),
            hasHash: options.flag(ItemOption.colourHash, default: true)
        )
        let isCopied = copied == value
        return Button {
            copy(value, hex: hex)
        } label: {
            HStack(spacing: 0) {
                Text(value.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ink.caption)
                    .frame(width: 56, alignment: .leading)
                Text(verbatim: text)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(ink.strong)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if isCopied {
                    EverydayGlyph(name: "ColoursCheck", width: 9.33333, height: 7, box: 14, color: Palette.green)
                } else {
                    EverydayGlyph(name: "ColoursCopy", width: 11.6667, height: 11.6667, box: 14, color: ink.strong)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 28)
            .background(isCopied ? Palette.green.opacity(0x24 / 255) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func history(_ store: EverydayStore) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), spacing: 6) {
            KeyboardNavigationRows(store.data.colors, id: \.self, activate: copy, columns: 2) { hex in
                Button {
                    copy(hex)
                } label: {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 4).fill(Color(hex: hex)).frame(width: 18, height: 18)
                        Text(hex).font(.system(size: 12, design: .monospaced))
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func pick(_ store: EverydayStore) {
        ColourPicking.pick(store: store, options: options)
    }

    private func copy(_ value: ColourFormat, hex: String) {
        let text = value.text(
            hex: hex,
            isUppercase: options.flag(ItemOption.colourUppercase, default: true),
            hasHash: options.flag(ItemOption.colourHash, default: true)
        )
        Clipboard.copy(text)
        monitor.everyday.noteColourCopied()
        copied = value
    }

    private func copy(_ hex: String) {
        ColourPicking.copy(hex, store: monitor.everyday, options: options)
    }
}

extension ColourFormat {
    var title: String {
        switch self {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .swiftUI: "SwiftUI"
        }
    }
}
