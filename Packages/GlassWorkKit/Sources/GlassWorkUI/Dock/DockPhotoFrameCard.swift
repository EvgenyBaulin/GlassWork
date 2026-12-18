import AppKit
import GlassWorkCore
import SwiftUI

/// The Photo Frame of the Dock: the photo the desktop widget shows now, bigger, with where it is from. It reads
/// nothing itself; the photos are the ones the app picked for the widget from the chosen folder.
struct DockPhotoFrameCard: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions

    var body: some View {
        TimelineView(.everyMinute) { context in
            DockPhotoFrameCardContent(
                data: monitor.personal.data.photoFrame,
                now: context.date,
                image: { monitor.personal.image(for: $0) },
                chooseFolder: chooseFolder
            )
        }
    }

    /// The same choice as in Settings: the folder turns the Photo Frame on, and the photos are read at once.
    private func chooseFolder() {
        // Taken before the panel: the card may close while it is open, and with it this view's environment.
        let actions = actions
        let personal = monitor.personal
        // The card is a non-activating panel: without this the open panel can come up behind other apps.
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = loc("Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var chosen: PersonalWidgetSettings?
        actions.updateSettings { settings in
            settings.personalWidgets.photoFolderPath = url.path(percentEncoded: false)
            settings.personalWidgets.isPhotoFrameOn = true
            chosen = settings.personalWidgets
        }
        guard let chosen else { return }
        Task { await personal.refresh(chosen, for: [.photoFrame], force: true) }
    }
}

/// The card's face, apart from the stores, for snapshots.
struct DockPhotoFrameCardContent: View {
    let data: PhotoFrameData
    let now: Date
    let image: (String) -> Data?
    var chooseFolder: () -> Void = {}
    @Environment(\.locale) private var locale

    /// The design draws six dots under the photo.
    static let dotCount = 6

    private var index: Int {
        PhotoRotation.index(at: now, count: data.photos.count)
    }

    var body: some View {
        if data.state == .ready, !data.photos.isEmpty {
            photo
        } else {
            empty
        }
    }

    private var photo: some View {
        let current = data.photos[index]
        return DockUtilityCard(module: .photoFrame, height: 236) {
            WidgetPhotoView(data: image(current.id), radius: 10, fits: data.fit == .fit)
                .frame(width: 288, height: 150)
                .placed(15, 51)
            Text(verbatim: caption(current))
                .font(.system(size: 12))
                .foregroundStyle(DockUtilityInk.secondary)
                .lineLimit(1)
                .frame(width: 208, alignment: .leading)
                .placed(15, 209)
            dots.frame(width: 66, alignment: .trailing).placed(231, 213)
        }
    }

    /// Where the photo stands among today's: one dot per photo up to six, the current one lit.
    private var dots: some View {
        let count = min(data.photos.count, Self.dotCount)
        return HStack(spacing: 6) {
            ForEach(0 ..< count, id: \.self) { dot in
                Circle()
                    .fill(dot == index % count ? DockUtilityInk.strong : DockUtilityInk.track)
                    .frame(width: 6, height: 6)
            }
        }
    }

    /// "Lake trip · 12 Aug 2025": the folder, and the day the photo was taken or its name.
    private func caption(_ photo: WidgetPhoto) -> String {
        let when = photo.date.map {
            $0.formatted(Date.FormatStyle(locale: locale).day().month(.abbreviated).year())
        } ?? photo.name
        return [data.folderName, when].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var empty: some View {
        DockUtilityCard(module: .photoFrame, height: 170) {
            DockGlyphView(glyph: .photo, box: 28).foregroundStyle(DockUtilityInk.strong).placed(15, 55)
            Text(emptyTitle)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DockUtilityInk.strong)
                .lineLimit(1)
                .frame(width: 248, alignment: .leading)
                .placed(55, 53)
            Text(emptyDetail)
                .font(.system(size: 12))
                .foregroundStyle(DockUtilityInk.secondary)
                .lineLimit(2)
                .frame(width: 248, alignment: .leading)
                .placed(55, 75)
            DockUtilityButton(title: loc("Choose a folder…"), width: 288, isPrimary: true, action: chooseFolder)
                .placed(15, 125)
        }
    }

    private var emptyTitle: String {
        data.state == .unreadable ? loc("The folder cannot be read") : loc("No photos yet")
    }

    private var emptyDetail: String {
        switch data.state {
        case .unreadable: data.folderName
        case .ready: loc("No photos in \(data.folderName)")
        case .off, .noAccess: loc("Choose a folder or album to show here.")
        }
    }
}

/// The tile: the current photo inside the frame, or the design's picture, dimmed and marked, while there is none.
struct DockPhotoTile: View {
    let monitor: SystemMonitor
    let size: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { context in
            let data = monitor.personal.data.photoFrame
            let photos = data.state == .ready ? data.photos : []
            let current = photos.isEmpty ? nil : photos[PhotoRotation.index(at: context.date, count: photos.count)]
            DockPhotoTileFace(thumbnail: current.flatMap { monitor.personal.image(for: $0.thumbnailID) }, size: size)
        }
    }
}

struct DockPhotoTileFace: View {
    /// Nil while there is no photo to show.
    let thumbnail: Data?
    let size: CGFloat

    private var unit: CGFloat {
        size / 56
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if let thumbnail {
                    WidgetPhotoView(data: thumbnail, radius: 10 * unit)
                } else {
                    // The design's stand-in picture: sky, sun and hills.
                    Image("DockPhotoLandscape", bundle: .module)
                        .resizable()
                        .background(LinearGradient(
                            colors: [Color(hex: "#6EC6E0"), Color(hex: "#C9A2D4")], startPoint: .top, endPoint: .bottom
                        ))
                        .clipShape(.rect(cornerRadius: 10 * unit))
                        .opacity(0.5)
                }
            }
            .frame(width: 48 * unit, height: 48 * unit)
            .padding(3 * unit)
            if thumbnail == nil {
                ZStack {
                    RoundedRectangle(cornerRadius: 10 * unit).fill(Color(hex: "#8E8E93"))
                    // The design's minus glyph: 12 pt, its line 8 × 1 from (2, 5.5).
                    Image("DockGlyphMinus", bundle: .module).resizable().frame(width: 8 * unit, height: 1 * unit)
                }
                .frame(width: 20 * unit, height: 20 * unit)
                .offset(x: 40 * unit, y: -6 * unit)
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }
}
