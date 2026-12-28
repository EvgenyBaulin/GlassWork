import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// What the app puts on screen has to follow the screen it runs on: no panel, card or page is taller or wider
/// than the visible frame, and what does not fit scrolls while the header and footer stay.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ScreenFitGuardTests {
    /// Visible frames: 13-inch default and "More Space" under a 24-38 pt menu bar and a 70-100 pt Dock, an
    /// external 1280x720, and two large screens. The last is a stress screen far smaller than any real one, so
    /// panels with lists are forced to scroll.
    nonisolated static let screens: [CGSize] = [
        CGSize(width: 1280, height: 775 - 38 - 100),
        CGSize(width: 1470, height: 920 - 38 - 100),
        CGSize(width: 1280, height: 720 - 24 - 70),
        CGSize(width: 2560, height: 1415 - 24 - 70),
        CGSize(width: 3008, height: 1667 - 38 - 100),
        CGSize(width: 1280, height: 360),
    ]

    /// The real screens: all but the stress one.
    nonisolated static let realScreens = Array(screens.dropLast())

    /// Panels that cannot fit yet, with the reason. They are listed so the rest stay guarded. Empty today.
    ///
    /// Not covered yet (checked by hand in the running app): panels filled with long real data (the tests use an
    /// empty monitor, so only the 360-high stress screen forces scrolling); the Settings pages that live in the
    /// app target (`SettingsRoot`, window tiles page); the Dock bar with magnified icons at full length; text fields
    /// and hover tooltips of a panel that scrolls (the scroll view clips them at the panel's edge).
    static let knownIssues: [ModuleID: String] = [:]

    private static func visible(_ size: CGSize) -> CGRect {
        CGRect(origin: CGPoint(x: 0, y: 100), size: size)
    }

    /// The size the app gives the view's window on a screen with this visible frame.
    static func fitted(_ view: some View, on screen: CGSize, panel: Bool = true) -> CGSize {
        let visible = visible(screen)
        let root = view
            .modifier(PanelFit(limit: panel ? ScreenFit.maxPanelHeight(visible: visible) : nil))
            .environment(\.dockCardRoom, ScreenFit.maxPanelHeight(visible: visible))
        let host = NSHostingView(rootView: root)
        host.sizingOptions = [.intrinsicContentSize]
        return host.fittingSize
    }

    /// Rows of the picture that have something drawn in them, in points.
    static func inkRows(_ view: some View, size: CGSize) -> ClosedRange<Int>? {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: size)
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = Double(rep.pixelsHigh) / size.height
        var rows: [Int] = []
        for y in 0 ..< rep.pixelsHigh {
            let isInked = (0 ..< rep.pixelsWide).contains { (rep.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.05 }
            if isInked { rows.append(Int(Double(y) / scale)) }
        }
        guard let first = rows.first, let last = rows.last else { return nil }
        return first ... last
    }

    @Test(arguments: screens, ModuleID.allCases)
    func panelFitsTheScreen(screen: CGSize, module: ModuleID) throws {
        try #require(Self.knownIssues[module] == nil, "known: \(Self.knownIssues[module] ?? "")")
        let view = ModulePanel(module: module, monitor: SystemMonitor())
        let size = Self.fitted(view, on: screen)
        let visible = Self.visible(screen)
        #expect(size.height <= ScreenFit.maxPanelHeight(visible: visible) + 0.5, "\(module) is \(size.height) tall")
        #expect(size.width <= ScreenFit.maxWidth(visible: visible), "\(module) is \(size.width) wide")
    }

    /// A tall panel on a short screen is cut to the screen, scrolls inside and still shows its footer.
    @Test(arguments: [ModuleID.cpu, .network, .aiUsage, .sensors, .git])
    func tallPanelKeepsItsFooter(module: ModuleID) throws {
        let view = ModulePanel(module: module, monitor: SystemMonitor())
        let screen = Self.screens[5]
        let natural = Self.fitted(view, on: screen, panel: false)
        let capped = Self.fitted(view, on: screen)
        let room = ScreenFit.maxPanelHeight(visible: Self.visible(screen))
        #expect(capped.height <= min(natural.height, room) + 0.5)
        guard natural.height > room else { return }
        // Cut: the window is as tall as the screen allows, and the last 30 points still have the footer in them.
        #expect(abs(capped.height - room) < 1, "\(module) natural \(natural.height), capped \(capped.height)")
        let rows = try #require(Self.inkRows(view.modifier(PanelFit(limit: room)), size: capped))
        #expect(rows.upperBound >= Int(capped.height) - 30, "\(module) footer is gone: ink ends at \(rows.upperBound)")
    }

    /// With room to spare the scrolling variant is exactly as tall as the plain one: design-size panels do not change.
    @Test(arguments: ModuleID.allCases)
    func roomyScreenKeepsTheNaturalHeight(module: ModuleID) {
        let view = ModulePanel(module: module, monitor: SystemMonitor())
        let natural = Self.fitted(view, on: Self.screens[4], panel: false)
        let roomy = Self.fitted(view, on: Self.screens[4])
        #expect(
            abs(natural.height - roomy.height) < 1.5,
            "\(module): \(natural.height) plain, \(roomy.height) with scroll"
        )
        #expect(abs(natural.width - roomy.width) < 0.5, "\(module): \(natural.width) plain, \(roomy.width) with scroll")
    }

    @Test(arguments: screens)
    func hubFitsTheScreen(screen: CGSize) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkFit-\(UUID().uuidString)")
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        let size = Self.fitted(HubView(monitor: SystemMonitor(), store: store), on: screen)
        let visible = Self.visible(screen)
        #expect(size.height <= ScreenFit.maxPanelHeight(visible: visible) + 0.5)
        #expect(size.width <= ScreenFit.maxWidth(visible: visible) + 0.5)
    }

    /// Every module that opens as a card above the Dock fits the room the Dock leaves it.
    @Test(arguments: screens, ModuleID.allCases.filter(\.hasDockCard))
    func dockCardFits(screen: CGSize, module: ModuleID) {
        let size = Self.fitted(DockWidgetCard(module: module, monitor: SystemMonitor()), on: screen)
        let visible = Self.visible(screen)
        #expect(size.height <= ScreenFit.maxPanelHeight(visible: visible) + 0.5, "\(module) is \(size.height) tall")
        #expect(size.width <= ScreenFit.maxWidth(visible: visible), "\(module) is \(size.width) wide")
    }

    /// Folders and stacks with a lot in them keep inside the room of the Dock window.
    @Test(arguments: [CGFloat(900), 600, 420])
    func folderAndStackCardsFollowTheRoom(room: CGFloat) {
        let apps = (0 ..< 60).map { DockApp(path: "/Applications/App\($0).app", name: "App \($0)") }
        var folder = AppFolder(name: "Folder", apps: apps)
        folder.symbol = "briefcase.fill"
        let files = (0 ..< 60).map { DockFile(
            path: "/tmp/file\($0).txt",
            name: "file \($0).txt",
            added: Date(timeIntervalSince1970: 0)
        ) }
        let stack = DockStack(path: "/tmp/stack", name: "Stack")
        var downloads = DockStack(path: "/tmp/dl", name: "Downloads")
        downloads.isDownloads = true
        let actions = DockActions(
            open: { _ in }, clickWidget: { _ in }, holdWidget: { _ in }, update: { _ in }, needsSpace: { _ in }
        )
        let views: [(String, AnyView)] = [
            ("folder", AnyView(FolderCard(folder: folder, actions: actions) {})),
            ("grid", AnyView(StackGrid(stack: stack, files: files, actions: actions) {})),
            ("downloads", AnyView(DownloadsCard(stack: downloads, files: files, actions: actions) {})),
        ]
        for (name, view) in views {
            let host = NSHostingView(rootView: view.environment(\.dockCardRoom, room))
            #expect(host.fittingSize.height <= room, "\(name) is \(host.fittingSize.height) tall in \(room)")
        }
    }

    // MARK: Main window

    private static func mainSections() -> [(String, AnyView)] {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkFit-\(UUID().uuidString)")
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        let monitor = SystemMonitor()
        return [
            ("overview", AnyView(OverviewSection(monitor: monitor, settings: store))),
            ("apps", AnyView(AppsSection(monitor: monitor) { _ in })),
            ("clipboard", AnyView(ClipboardSection(store: monitor.clipboard))),
            ("widgets", AnyView(WidgetsSetupSection(store: store, snapshot: { WidgetSnapshot(date: .now) }, options: {
                EmptyView()
            }))),
            ("dock", AnyView(DockSetupSection(store: store, monitor: monitor) { EmptyView() })),
            ("placeholder", AnyView(SectionPlaceholder(.unlock))),
        ]
    }

    /// The window can shrink to the smallest the screen allows: no section asks for more than its minimum.
    @Test(arguments: realScreens)
    func mainWindowSectionsFitTheSmallestWindow(screen: CGSize) {
        let minimum = ScreenFit.mainWindow(visible: Self.visible(screen)).minimum
        for (name, section) in Self.mainSections() {
            let navigation = MainNavigation()
            let window = MainWindowView(navigation: navigation) { _ in section }
            // A zero proposal asks for the least the window's content can be squeezed to: its minimum size.
            let size = NSHostingController(rootView: window).sizeThatFits(in: .zero)
            #expect(size.width <= minimum.width, "\(name) needs \(size.width) of \(minimum.width)")
            #expect(size.height <= minimum.height, "\(name) needs \(size.height) of \(minimum.height)")
        }
    }

    /// A Settings page taller than the window scrolls instead of growing it.
    @Test(arguments: realScreens)
    func settingsPageScrollsWhenTall(screen: CGSize) {
        let height = ScreenFit.mainWindow(visible: Self.visible(screen)).minimum.height - 60
        let page = SettingsPageScroll {
            ForEach(0 ..< 60) { Text("Row \($0)").frame(height: 30) }
        }
        .frame(width: 600, height: height)
        let size = NSHostingView(rootView: page).fittingSize
        #expect(size.height <= height + 0.5)
    }
}
