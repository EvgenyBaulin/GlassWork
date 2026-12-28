import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// One module's status item with a live SwiftUI view inside.
@MainActor
final class ModuleItem: NSObject {
    private let module: ModuleID
    private unowned let model: AppModel
    private let item: NSStatusItem
    private var style: DisplayStyle
    private var numbers: NumberStyle
    private var options: [String: String]
    private let renderer: MenuBarItemRenderer
    private var width: CGFloat = 0
    private var appliedImageData: Data?
    private var appliedImageIsTemplate = false
    private var visibility: NSKeyValueObservation?
    /// When the mouse went down on the Stopwatch item.
    private var pressedAt: Date?
    /// The help text is rebuilt now and then, not on every refresh: it only matters while the pointer rests here.
    private var tooltipBuiltAt = Date.distantPast
    private var accessibilityBuiltAt = Date.distantPast

    var window: NSWindow? {
        item.button?.window
    }

    var button: NSStatusBarButton? {
        item.button
    }

    init(setting: ModuleSettings, numbers: NumberStyle, model: AppModel) {
        module = setting.id
        style = setting.style
        self.numbers = numbers
        options = setting.options
        self.model = model
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        renderer = MenuBarItemRenderer(
            module: setting.id,
            style: setting.style,
            numbers: numbers,
            options: setting.options,
            monitor: model.monitor
        )
        super.init()
        item.autosaveName = "GlassWork-\(setting.id.rawValue)"
        item.behavior = .removalAllowed
        item.button?.target = self
        item.button?.action = #selector(clicked)
        if module == .stopwatch {
            // A hold is told from a click by the time between the press and the release.
            item.button?.sendAction(on: [.leftMouseDown, .leftMouseUp])
        }
        render()
        observeRemoval()
    }

    func update(style: DisplayStyle, numbers: NumberStyle, options: [String: String]) {
        // A setting can change what the longest text is, such as which pair Rates shows.
        let newWidth = MenuBarItemView.width(
            module: module,
            style: style,
            numbers: numbers,
            options: options,
            monitor: model.monitor
        )
        let isSame = style == self.style && numbers == self.numbers && options == self.options
        guard !isSame || newWidth != width else { return }
        self.style = style
        self.numbers = numbers
        self.options = options
        render()
    }

    /// Drawn again in the new language, which can change the width.
    func relocalize() {
        render()
    }

    func remove() {
        visibility = nil
        NSStatusBar.system.removeStatusItem(item)
    }

    func refresh() {
        // These follow their content: Now Playing changes with the track, the others can hide themselves.
        if module.canHideItself, width != currentWidth {
            render()
            return
        }
        renderer.appearance = item.button?.effectiveAppearance
        let size = CGSize(width: width, height: NSStatusBar.system.thickness)
        if let image = renderer.image(size: size) {
            applyImage(image)
        }
        updateTooltip()
        updateAccessibility()
    }

    /// The renderer filters unchanged inputs first. Different inputs can still produce identical pixels
    /// (rounded figures and tiny graph changes); do not ask AppKit to snapshot those again.
    private func applyImage(_ image: NSImage) {
        let data = image.tiffRepresentation
        if let data, data == appliedImageData, image.isTemplate == appliedImageIsTemplate { return }
        appliedImageData = data
        appliedImageIsTemplate = image.isTemplate
        item.button?.image = image
    }

    private func updateTooltip(force: Bool = false) {
        guard force || Date().timeIntervalSince(tooltipBuiltAt) >= 10 else { return }
        tooltipBuiltAt = Date()
        if module == .fans {
            renderer.fanContext = FanTooltipContext(
                mode: model.fans.mode,
                presetName: model.fans.settings.selectedPreset.name
            )
        }
        item.button?.toolTip = renderer.tooltip()
    }

    private func updateAccessibility(force: Bool = false) {
        guard force || Date().timeIntervalSince(accessibilityBuiltAt) >= 1, let button = item.button else { return }
        accessibilityBuiltAt = Date()
        let label = module.title
        let value = renderer.accessibilityValue()
        if button.accessibilityLabel() != label { button.setAccessibilityLabel(label) }
        if button.accessibilityValue() as? String != value { button.setAccessibilityValue(value) }
    }

    private var currentWidth: CGFloat {
        MenuBarItemView.width(module: module, style: style, numbers: numbers, options: options, monitor: model.monitor)
    }

    private func render() {
        width = currentWidth
        item.length = width
        renderer.style = style
        renderer.numbers = numbers
        renderer.appearance = item.button?.effectiveAppearance
        renderer.options = options
        let size = CGSize(width: width, height: NSStatusBar.system.thickness)
        if let image = renderer.image(size: size, force: true) { applyImage(image) }
        updateTooltip(force: true)
        updateAccessibility(force: true)
    }

    /// ⌘-dragging an item out keeps the module in the Hub.
    private func observeRemoval() {
        visibility = item.observe(\.isVisible, options: [.new]) { [weak self] _, change in
            guard change.newValue == false else { return }
            Task { @MainActor in
                guard let self else { return }
                self.model.store.update { $0.update(self.module) { $0.mode = .hubOnly } }
            }
        }
    }

    @objc private func clicked() {
        guard let button = item.button else { return }
        if module == .stopwatch, let event = NSApp.currentEvent {
            switch event.type {
            case .leftMouseDown:
                pressedAt = Date()
            case .leftMouseUp:
                let outcome = PressHold.outcome(down: pressedAt, released: Date())
                pressedAt = nil
                if outcome == .hold {
                    model.resetStopwatch()
                } else {
                    model.performClickAction(module)
                }
                refresh()
            default:
                break
            }
            return
        }
        if module == .colours {
            // A click picks a colour; Option opens the panel with the colours picked before.
            if NSEvent.modifierFlags.contains(.option) {
                model.togglePanel(module, from: button)
            } else {
                model.pickColour()
            }
            return
        }
        // Option-click turns Keep Awake on or off without opening its panel.
        if module.isClickAction || module == .keepAwake && NSEvent.modifierFlags.contains(.option) {
            model.performClickAction(module)
            refresh()
        } else if module == .overview, options.choice(ItemOption.overviewClick, default: OverviewClick.panel) == .hub {
            model.toggleHub(from: button)
        } else {
            model.togglePanel(module, from: button)
        }
    }
}

/// Drawn inside a status bar button without taking its clicks.
final class PassThroughImageView: NSImageView {
    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }
}
