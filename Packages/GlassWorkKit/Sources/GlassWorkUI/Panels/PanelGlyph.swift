import SwiftUI

/// Small icons of the panels, exported from the design. Each file is the drawn part of a glyph, so it is placed by the
/// centre of that part inside the glyph's square; the stroke scales with the square, as it does in the design.
struct PanelGlyph: View {
    enum Kind {
        case gitBranch, gitTerminal, gitFolder
        case copy, openInBrowser
        case shieldFill, shield
        case refresh, sparkle, chart
        case headphones, mouse, keyboard, trackpad, bolt
        case drive, disc, eject, alert
        case cloudSun, cloud, rain, sun
        case arrowUp, arrowDown, pin

        // File, size of the drawing at `reference`, the square it was drawn in, and how far its centre sits from
        // the square's centre, as a share of the square.
        // swiftlint:disable:next large_tuple
        var spec: (name: String, width: CGFloat, height: CGFloat, reference: CGFloat, shift: CGSize) {
            switch self {
            case .gitBranch: ("GitBranchGlyph", 8.70833, 8.70833, 11, .zero)
            case .gitTerminal: ("GitTerminalGlyph", 12.8333, 10.5, 14, .zero)
            case .gitFolder: ("GitFolderGlyph", 11.6667, 9.33333, 14, .zero)
            case .copy: ("DevServerCopyGlyph", 14, 14, 14, .zero)
            case .openInBrowser: ("DevServerOpenGlyph", 14, 14, 14, .zero)
            case .shieldFill: ("VPNShieldFillGlyph", 22.5, 26.25, 30, .zero)
            case .shield: ("VPNShieldGlyph", 12, 14, 16, .zero)
            case .refresh: ("AIRefreshGlyph", 14, 14, 14, .zero)
            case .sparkle: ("AISparkleGlyph", 21.6667, 21.6667, 26, CGSize(width: 0.0208, height: 0))
            case .chart: ("AIChartGlyph", 21.6667, 18.4167, 26, CGSize(width: 0, height: 0.0208))
            case .headphones: ("DeviceHeadphonesGlyph", 13.3333, 12.6667, 16, CGSize(width: 0, height: 0.0208))
            case .mouse: ("DeviceMouseGlyph", 9.33333, 13.3333, 16, .zero)
            case .keyboard: ("DeviceKeyboardGlyph", 14.6667, 9.33333, 16, .zero)
            case .trackpad: ("DeviceTrackpadGlyph", 13.3333, 10.6667, 16, .zero)
            case .bolt: ("DeviceBoltGlyph", 9.91667, 12.8334, 14, CGSize(width: -0.0208, height: 0))
            case .drive: ("EjectDriveGlyph", 13.3333, 11.3333, 16, CGSize(width: 0, height: 0.0208))
            case .disc: ("EjectDiscGlyph", 13.3333, 13.3333, 16, .zero)
            case .eject: ("EjectGlyph", 10.5, 9.33333, 14, CGSize(width: 0, height: -0.0417))
            case .alert: ("EjectAlertGlyph", 12.8333, 11.6667, 14, .zero)
            case .cloudSun: ("WeatherCloudSunGlyph", 13.9686, 13.3353, 16, CGSize(width: 0, height: -0.0208))
            case .cloud: ("WeatherCloudGlyph", 13.6302, 9.93851, 16, CGSize(width: 0.0223, height: 0.0231))
            case .rain: ("WeatherRainGlyph", 13.0179, 13.2674, 16, CGSize(width: 0.0206, height: 0.0021))
            case .sun: ("WeatherSunGlyph", 14.6667, 14.6667, 16, .zero)
            case .arrowUp: ("RatesArrowUpGlyph", 6.41667, 7.33333, 11, .zero)
            case .arrowDown: ("RatesArrowDownGlyph", 6.41667, 7.33333, 11, .zero)
            case .pin: ("RatesPinGlyph", 7.00003, 10, 12, .zero)
            }
        }
    }

    let kind: Kind
    let box: CGFloat
    var color: Color = .primary

    var body: some View {
        let spec = kind.spec
        let scale = box / spec.reference
        Image(spec.name, bundle: .module)
            .renderingMode(.template)
            .resizable()
            .frame(width: spec.width * scale, height: spec.height * scale)
            .foregroundStyle(color)
            .offset(x: spec.shift.width * box, y: spec.shift.height * box)
            .frame(width: box, height: box)
            .accessibilityHidden(true)
    }
}
