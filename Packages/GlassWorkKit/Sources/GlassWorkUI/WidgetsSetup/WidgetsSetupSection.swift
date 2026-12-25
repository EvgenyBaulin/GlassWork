import GlassWorkCore
import SwiftUI

/// The Widgets section of the main window: how to add a widget, then every widget with its sizes, and the choices
/// of the one that is selected. Previews are the real widget views, scaled down.
public struct WidgetsSetupSection<Options: View>: View {
    private let store: SettingsStore
    private let agenda: AgendaStore?
    private let rates: RatesStore?
    private let weather: WeatherStore?
    private let everyday: EverydayStore?
    private let player: NowPlayingStore?
    private let kinds: [WidgetKind]
    private let snapshot: () -> WidgetSnapshot
    private let now: Date?
    private let loadDesktopCounts: (() async -> [WidgetKind: Int])?
    private let options: () -> Options
    @State private var category = WidgetCategory.all
    @State private var selection: WidgetKind?
    @State private var sizes: [WidgetKind: WidgetSize]
    @State private var galleryHeight: CGFloat?
    @State private var desktopCounts: [WidgetKind: Int]
    @State private var showsOptions = false
    @Environment(\.hardware) private var hardware

    /// - Parameters:
    ///   - snapshot: The data the previews show. Read while drawing, so live data keeps them current.
    ///   - loadDesktopCounts: How many of each widget are on the desktop. Asked when the section opens.
    ///   - options: The older widget settings, shown in a sheet.
    public init(
        store: SettingsStore,
        agenda: AgendaStore? = nil,
        rates: RatesStore? = nil,
        weather: WeatherStore? = nil,
        everyday: EverydayStore? = nil,
        player: NowPlayingStore? = nil,
        kinds: [WidgetKind]? = nil,
        snapshot: @escaping () -> WidgetSnapshot,
        now: Date? = nil,
        desktopCounts: [WidgetKind: Int] = [:],
        loadDesktopCounts: (() async -> [WidgetKind: Int])? = nil,
        selection: WidgetKind? = nil,
        sizes: [WidgetKind: WidgetSize] = [:],
        @ViewBuilder options: @escaping () -> Options
    ) {
        self.store = store
        self.agenda = agenda
        self.rates = rates
        self.weather = weather
        self.everyday = everyday
        self.player = player
        self.kinds = kinds ?? WidgetKind.galleryOrder
        self.snapshot = snapshot
        self.now = now
        self.loadDesktopCounts = loadDesktopCounts
        self.options = options
        _desktopCounts = State(initialValue: desktopCounts)
        _selection = State(initialValue: selection)
        _sizes = State(initialValue: sizes)
    }

    private var shown: [WidgetKind] {
        let offered = kinds.filter { $0 != .battery || hardware.hasBattery }
        return category == .all ? offered : offered.filter { $0.galleryCategory == category }
    }

    public var body: some View {
        let date = now ?? .now
        let data = snapshot().filledForGallery(now: date, words: sampleWords)
        GeometryReader { proxy in
            let width = max(0, proxy.size.width - 48)
            VStack(alignment: .leading, spacing: 10) {
                howToAdd
                categories
                if let selected = selection.flatMap({ kind in kinds.contains(kind) ? kind : nil }) {
                    if width >= 720 {
                        HStack(alignment: .top, spacing: 12) {
                            gallery(
                                columns: max(1, Int((width - 304) / 200)),
                                style: .narrow,
                                height: 202,
                                snapshot: data,
                                now: date
                            )
                            ScrollView { detail(selected, snapshot: data, now: date) }
                                .frame(width: 292)
                        }
                    } else {
                        VStack(spacing: 12) {
                            gallery(columns: 1, style: .wide, height: 202, snapshot: data, now: date)
                                .frame(height: min(220, proxy.size.height * 0.4))
                            ScrollView { detail(selected, snapshot: data, now: date) }
                        }
                    }
                } else {
                    gallery(
                        columns: max(1, Int((width + 12) / 200)),
                        style: .wide,
                        height: 220,
                        snapshot: data,
                        now: date
                    )
                    Text(loc("Scroll down to see the other widgets."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(SetupStyle.note)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .mainHeaderAccessory {
            Button(loc("Widget Options…")) { showsOptions = true }
        }
        .sheet(isPresented: $showsOptions) {
            VStack(spacing: 0) {
                if let module = selection?.sharedSettingsModule {
                    SharedDataSettings(
                        module: module,
                        store: store,
                        agenda: agenda,
                        rates: rates,
                        weather: weather,
                        everyday: everyday,
                        player: player,
                        snapshot: snapshot()
                    )
                } else {
                    options()
                    HStack {
                        Spacer()
                        Button(loc("Done")) { showsOptions = false }.keyboardShortcut(.defaultAction)
                    }
                    .padding(12)
                }
            }
            .frame(width: selection?.sharedSettingsModule != nil ? 720 : 560, height: 640)
        }
        .task {
            if let loadDesktopCounts { desktopCounts = await loadDesktopCounts() }
        }
    }

    private var sampleWords: WidgetSampleWords {
        WidgetSampleWords(
            city: loc("gallery.city"), event: loc("gallery.event"), reminder: loc("gallery.reminder"),
            song: loc("gallery.song"), artist: loc("gallery.artist")
        )
    }

    private func size(of kind: WidgetKind) -> WidgetSize {
        sizes[kind] ?? kind.galleryDefaultSize
    }

    private func detail(_ kind: WidgetKind, snapshot: WidgetSnapshot, now: Date) -> some View {
        WidgetDetailPanel(
            store: store, kind: kind, size: size(of: kind), snapshot: snapshot, now: now,
            onDesktop: desktopCounts[kind] ?? 0,
            chooseSize: { sizes[kind] = $0 }, openOptions: { showsOptions = true }
        )
    }

    private var howToAdd: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { instructions }
                VStack(alignment: .leading, spacing: 8) { instructions }
            }
            Text(loc("This is a catalog with example figures. To add a widget, follow the steps above."))
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
            Text(loc("Sizes: S — small, M — medium, L — large, XL — extra large."))
                .font(.system(size: 10.5))
                .foregroundStyle(SetupStyle.note)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .setupCard()
    }

    @ViewBuilder private var instructions: some View {
        step(1, loc("Right-click desktop"))
        step(2, loc("Edit Widgets…"))
        step(3, loc("Find “GlassWork” in the list on the left"))
        step(4, loc("Drag a widget out"))
    }

    private func step(_ number: Int, _ title: String) -> some View {
        HStack(spacing: 6) {
            Text("\(number)")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Palette.blue, in: .circle)
            Text(title).font(.system(size: 11.5, weight: .medium)).fixedSize()
        }
    }

    private var categories: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(WidgetCategory.allCases) { item in
                    let isOn = item == category
                    Button {
                        category = item
                    } label: {
                        Text(item.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(isOn ? Color.white : Color.primary.opacity(0.8))
                            .padding(.horizontal, 11)
                            .frame(height: 26)
                            .background(isOn ? SetupStyle.selection : SetupStyle.field, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func gallery(
        columns: Int,
        style: WidgetPreviewStyle,
        height: CGFloat,
        snapshot data: WidgetSnapshot,
        now date: Date
    ) -> some View {
        let grid = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: columns)
        return ScrollView {
            LazyVGrid(columns: grid, spacing: 12) {
                KeyboardNavigationRows(
                    shown,
                    activate: { selection = selection == $0 ? nil : $0 },
                    columns: columns
                ) { kind in
                    WidgetGalleryCard(
                        kind: kind,
                        size: size(of: kind),
                        snapshot: data,
                        now: date,
                        style: style,
                        height: height,
                        onDesktop: desktopCounts[kind] ?? 0,
                        isSelected: kind == selection,
                        chooseSize: { sizes[kind] = $0 }
                    )
                    .onTapGesture { selection = selection == kind ? nil : kind }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { galleryHeight = $0 }
        }
        // Only as tall as the cards, so the note under a short gallery sits right below it.
        .frame(maxWidth: .infinity, maxHeight: galleryHeight ?? .infinity, alignment: .top)
    }
}

extension WidgetKind {
    /// The order of the gallery: the widgets of the design first, then the rest as they are listed.
    static let galleryOrder = galleryHighlights + allCases.filter { !galleryHighlights.contains($0) }
}
