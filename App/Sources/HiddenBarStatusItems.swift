import AppKit
import GlassWorkCore
import GlassWorkUI

/// The status items the hiding feature adds, left to right: an always-hidden separator (optional), the
/// separator and the toggle, then the GlassWork icon.
///
/// The separators are invisible: lengthening one pushes everything left of it out of the menu bar. The toggle is
/// the only mark, drawn by an item of its own that never changes length, so it is on screen in every state.
@MainActor
final class HiddenBarStatusItems {
    private static let generationKey = "hiddenBarItemGeneration"
    /// The names the items are saved under now.
    static var names: HiddenBarItemNames {
        HiddenBarItemNames(generation: UserDefaults.standard.integer(forKey: generationKey))
    }

    private static let thin: CGFloat = 10
    /// A wrong order is put right this many times per launch, so a menu bar that ignores the saved places
    /// cannot make the items flicker for ever.
    private static let maxRepairs = 3
    private static let minRefitGap: TimeInterval = 10

    private(set) var toggle: NSStatusItem?
    private(set) var separator: NSStatusItem?
    private(set) var alwaysHidden: NSStatusItem?
    private var separatorLength: SeparatorLength?
    private var alwaysHiddenLength: SeparatorLength?

    private let hubWindow: () -> NSWindow?
    /// Creates the GlassWork icon again under its current name, at the place given.
    var onRenewHub: ((CGFloat) -> Void)?
    /// A click on the toggle; true with Option held.
    var onToggle: ((Bool) -> Void)?
    /// A right click on the toggle.
    var onMenu: (() -> Void)?

    private var layout = HiddenBarLayout(separator: .thin, alwaysHidden: nil)
    private var isCollapsed = false
    private var count: Int?
    private var repairs = 0
    private var checking: Task<Void, Never>?
    private var refitting: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var lastRefit = Date.distantPast

    init(hubWindow: @escaping () -> NSWindow?) {
        self.hubWindow = hubWindow
        observe()
    }

    var isOn: Bool {
        toggle != nil
    }

    /// The toggle's window: where the hover zone is and what the Hidden Bar hangs from.
    var toggleWindow: NSWindow? {
        toggle?.button?.window
    }

    var separatorWindow: NSWindow? {
        separator?.button?.window
    }

    var alwaysHiddenWindow: NSWindow? {
        alwaysHidden?.button?.window
    }

    func owns(_ window: NSWindow) -> Bool {
        [toggleWindow, separatorWindow, alwaysHiddenWindow].contains { $0 === window }
    }

    // MARK: Turning on and off

    /// Turning the feature off removes every item, so nothing is left in the menu bar and everything shows.
    func configure(_ hiding: HidingSettings) {
        guard hiding.isEnabled else {
            tearDown()
            return
        }
        let wantsAlwaysHidden = hiding.hasAlwaysHidden
        if toggle == nil {
            build(hasAlwaysHidden: wantsAlwaysHidden, kept: savedPositions())
        } else if wantsAlwaysHidden != (alwaysHidden != nil) {
            let kept = savedPositions()
            removeItems()
            build(hasAlwaysHidden: wantsAlwaysHidden, kept: kept)
        }
    }

    /// Creates the items in an order that is right: places that are not are put right first, as macOS reads a
    /// saved place only when an item is created.
    private func build(hasAlwaysHidden: Bool, kept: HiddenBarPositions) {
        let places = HiddenBarOrder.repaired(kept, hasAlwaysHidden: hasAlwaysHidden)
        let names = Self.names
        Self.save(places.toggle, as: names.toggle)
        Self.save(places.separator, as: names.separator)
        Self.save(places.alwaysHidden, as: names.alwaysHidden)
        let toggle = makeToggle()
        let separator = Self.make(names.separator, length: Self.thin)
        self.toggle = toggle
        self.separator = separator
        separatorLength = SeparatorLength(item: separator, thin: Self.thin) { [weak self] in
            Self.leftEdge(of: self?.toggleWindow)
        }
        if hasAlwaysHidden {
            let item = Self.make(names.alwaysHidden, length: Self.thin)
            alwaysHidden = item
            alwaysHiddenLength = SeparatorLength(item: item, thin: Self.thin) { [weak self] in
                Self.leftEdge(of: self?.separatorWindow)
            }
        }
        // The places the layout asks for apply to the new items too.
        let wanted = layout
        layout = HiddenBarLayout(separator: .thin, alwaysHidden: alwaysHidden == nil ? nil : .thin)
        apply(wanted, isCollapsed: isCollapsed)
        refreshMark()
    }

    private func tearDown() {
        removeItems()
    }

    private func removeItems() {
        separatorLength?.set(wide: false)
        alwaysHiddenLength?.set(wide: false)
        for item in [toggle, separator, alwaysHidden].compactMap(\.self) {
            NSStatusBar.system.removeStatusItem(item)
        }
        toggle = nil
        separator = nil
        alwaysHidden = nil
        separatorLength = nil
        alwaysHiddenLength = nil
    }

    /// Where a separator ends when the item right of it is `window`.
    private static func leftEdge(of window: NSWindow?) -> SeparatorLength.Anchor? {
        guard let window, window.isVisible, window.frame.height > 0, let screen = window.screen else { return nil }
        return (window.frame.minX, screen)
    }

    private func makeToggle() -> NSStatusItem {
        let item = Self.make(Self.names.toggle, length: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.imagePosition = .imageOnly
        return item
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            onMenu?()
        } else {
            // A press through Accessibility has no click to carry Option: the keyboard is asked too.
            let flags = (NSApp.currentEvent?.modifierFlags ?? []).union(NSEvent.modifierFlags)
            onToggle?(flags.contains(.option))
        }
    }

    // MARK: Layout and mark

    /// The lengths the machine asks for. A separator that is not there is left alone.
    func apply(_ new: HiddenBarLayout, isCollapsed collapsed: Bool) {
        let changed = new != layout || collapsed != isCollapsed
        layout = new
        isCollapsed = collapsed
        guard changed else { return }
        separatorLength?.set(wide: new.separator == .wide)
        alwaysHiddenLength?.set(wide: new.alwaysHidden == .wide)
        refreshMark()
        if !collapsed {
            checkOrderSoon()
        }
    }

    func setCount(_ new: Int?) {
        guard new != count else { return }
        count = new
        refreshMark()
    }

    /// The toggle's arrow, and the count of hidden items before it. Also what VoiceOver reads.
    func refreshMark() {
        guard let button = toggle?.button else { return }
        let image = SeparatorMarkImage.make(
            symbol: HiddenBarMark.symbol(isCollapsed: isCollapsed),
            count: HiddenBarMark.count(count, isCollapsed: isCollapsed)
        )
        image?.isTemplate = true
        button.image = image
        button.setAccessibilityLabel(isCollapsed ? loc("Show hidden items") : loc("Hide items"))
        button.setAccessibilityValue(HiddenBarMark.count(count, isCollapsed: isCollapsed))
        button.toolTip = isCollapsed
            ? loc("Click to show the hidden items. Hold ⌘ and drag an item across this mark to choose.")
            : loc("Click to hide the items left of this mark. Hold ⌘ and drag an item across it to choose.")
        alwaysHidden?.button?.toolTip = loc(
            "Items dragged left of this mark stay hidden. Option-click ‹ to show them."
        )
    }

    // MARK: Saved places

    private static func key(_ name: String) -> String {
        "NSStatusItem Preferred Position \(name)"
    }

    private static func saved(_ name: String) -> CGFloat? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key(name)) != nil else { return nil }
        return CGFloat(defaults.double(forKey: key(name)))
    }

    private static func save(_ place: CGFloat?, as name: String) {
        if let place {
            UserDefaults.standard.set(Double(place), forKey: key(name))
        } else {
            UserDefaults.standard.removeObject(forKey: key(name))
        }
    }

    private func savedPositions() -> HiddenBarPositions {
        let names = Self.names
        return HiddenBarPositions(
            hub: Self.saved(names.hub),
            toggle: Self.saved(names.toggle),
            separator: Self.saved(names.separator),
            alwaysHidden: Self.saved(names.alwaysHidden)
        )
    }

    private static func make(_ name: String, length: CGFloat) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: length)
        item.autosaveName = name
        return item
    }

    // MARK: Keeping order and length

    /// The user ⌘-dragged an item across another one, or macOS placed something differently: look once the
    /// menu bar has settled, and put the order right by creating the items again under new names: macOS keeps a
    /// place of its own for a name it has seen, and reads the saved one only for a new name.
    private func checkOrderSoon() {
        guard checking == nil else { return }
        checking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self else { return }
            checking = nil
            checkOrder()
        }
    }

    private func checkOrder() {
        guard !isCollapsed, repairs < Self.maxRepairs, let toggle = toggleWindow, let separator = separatorWindow,
              toggle.isVisible, separator.isVisible, toggle.screen != nil, toggle.screen == separator.screen,
              toggle.frame.height > 0, separator.frame.height > 0,
              separator.frame.width < Self.thin * 3
        else { return }
        let hub = hubWindow().flatMap { $0.isVisible && $0.screen == toggle.screen ? $0.frame.minX : nil }
        let always = alwaysHiddenWindow.flatMap { $0.isVisible ? $0.frame.maxX : nil }
        let isInOrder = HiddenBarOrder.isInOrder(
            hubMinX: hub,
            toggle: toggle.frame.minX ... toggle.frame.maxX,
            separator: separator.frame.minX ... separator.frame.maxX,
            alwaysHiddenMaxX: always
        )
        guard !isInOrder else { return }
        repairs += 1
        renewItems()
    }

    /// Creates every item, the GlassWork icon too, under the next generation of names. Only the icon keeps its
    /// place: the rest is put beside it again.
    private func renewItems() {
        let hasAlwaysHidden = alwaysHidden != nil
        // Read before the items go: removing an item forgets its saved place.
        let kept = HiddenBarPositions(hub: Self.saved(Self.names.hub))
        removeItems()
        UserDefaults.standard.set(Self.names.generation + 1, forKey: Self.generationKey)
        let places = HiddenBarOrder.repaired(kept, hasAlwaysHidden: hasAlwaysHidden)
        onRenewHub?(places.hub ?? HiddenBarOrder.hubStart)
        build(hasAlwaysHidden: hasAlwaysHidden, kept: places)
    }

    /// Wide separators are sized to the room they have, which changes with the displays. Only those events ask
    /// for it, never a change of the menu bar itself: our own change of a length is one, and it would loop.
    /// At most one fitting per `minRefitGap`.
    func refitSoon() {
        guard refitting == nil, Date().timeIntervalSince(lastRefit) > Self.minRefitGap else { return }
        refitting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            refitting = nil
            lastRefit = Date()
            separatorLength?.refit()
            alwaysHiddenLength?.refit()
            // Never without its mark: the item is shown again if macOS dropped it.
            toggle?.isVisible = true
        }
    }

    private func observe() {
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        let triggers: [(NotificationCenter, Notification.Name)] = [
            (center, NSApplication.didChangeScreenParametersNotification),
            (workspace, NSWorkspace.didWakeNotification),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification),
        ]
        observers = triggers.map { center, name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refitSoon() }
            }
        }
    }
}
