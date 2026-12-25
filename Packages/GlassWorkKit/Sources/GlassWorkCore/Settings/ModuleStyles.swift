public extension ModuleID {
    /// The menu bar styles that look different for this module. Graph styles need a history or a gauge to draw.
    var supportedStyles: [DisplayStyle] {
        switch self {
        // The item only switches the light and dark look, so there is no value to write beside the icon.
        case .appearance: [.symbol]
        case .updates, .uptime, .stopwatch, .worldClocks, .date, .notes, .keepAwake, .clipboard, .shelf, .colours,
             .eject, .vpn:
            [.symbol, .figure, .labelled]
        default: DisplayStyle.allCases
        }
    }

    /// The offered style that draws the same as a stored one.
    func shownStyle(_ style: DisplayStyle) -> DisplayStyle {
        if supportedStyles.contains(style) {
            return style
        }
        let plain: DisplayStyle = style == .graph ? .symbol : .figure
        return supportedStyles.contains(plain) ? plain : .symbol
    }
}
