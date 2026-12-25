import SwiftUI

/// The About page: the app icon, its version, the links and what the data comes from.
public struct AboutPageView: View {
    private let icon: Image
    private let version: String
    private let build: String
    private let openGuide: () -> Void
    private let reportProblem: () -> Void
    @State private var showsAcknowledgements = false
    @Environment(\.openURL) private var openURL

    private static let repository = URL(string: "https://github.com/EvgenyBaulin/GlassWork")!
    private static let license = URL(string: "https://github.com/EvgenyBaulin/GlassWork/blob/main/LICENSE")!

    public init(
        icon: Image,
        version: String,
        build: String,
        openGuide: @escaping () -> Void = {},
        reportProblem: @escaping () -> Void = {}
    ) {
        self.icon = icon
        self.version = version
        self.build = build
        self.openGuide = openGuide
        self.reportProblem = reportProblem
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                icon.resizable().frame(width: 100, height: 100)
                Text("GlassWork")
                    .font(.system(size: 24, weight: .bold))
                    .padding(.top, 12)
                Text(loc("Version \(version) (\(build))"))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.primary.opacity(0x99 / 255))
                    .padding(.top, 5)
                Text(loc("Menu bar, desktop widgets and a Dock for macOS 26."))
                    .font(.system(size: 13))
                    .foregroundStyle(Color.primary.opacity(0xCC / 255))
                    .padding(.top, 7)
                HStack(spacing: 8) {
                    SettingsButton(loc("GitHub ↗")) { openURL(Self.repository) }
                    SettingsButton(loc("MIT License")) { openURL(Self.license) }
                    SettingsButton(loc("Acknowledgements")) { showsAcknowledgements.toggle() }
                }
                .padding(.top, 14)
                HStack(spacing: 8) {
                    SettingsButton(loc("How to Use GlassWork"), action: openGuide)
                    SettingsButton(loc("Report a Problem…"), action: reportProblem)
                }
                .padding(.top, 8)
                if showsAcknowledgements {
                    acknowledgements.padding(.top, 14)
                }
                Text(loc("© 2026 Evgeny Baulin · MIT License"))
                    .font(.system(size: 11))
                    .foregroundStyle(PageStyle.caption)
                    .padding(.top, 12)
            }
            .padding(.top, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
    }

    private var acknowledgements: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(loc("Open-Meteo — weather data (CC BY 4.0)"))
            Text(loc("Frankfurter / ECB — exchange rates"))
            Text(loc("Bank of Russia daily rates via cbr-xml-daily.ru"))
            Text(loc("CoinGecko — crypto prices"))
            Text(loc("MediaRemote adapter — Now Playing (BSD-3)"))
        }
        .font(.system(size: 12))
        .foregroundStyle(Color.primary.opacity(0xBF / 255))
        .padding(.leading, 12)
        .padding(.top, 8)
        .frame(width: 400, height: 120, alignment: .topLeading)
        .background(PageStyle.cardFill, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(PageStyle.cardBorder, lineWidth: 1) }
    }
}
