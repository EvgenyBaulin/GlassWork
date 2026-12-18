import AppKit
import AVFoundation
import GlassWorkCore
import SwiftUI

/// The camera behind the Dock's Mirror: on while the card is open and never otherwise, so the green light on the
/// Mac means the card is showing. Nothing is recorded or saved.
@MainActor
@Observable
final class CameraMirror {
    enum Access: Equatable {
        case allowed, notAsked, denied
    }

    static let shared = CameraMirror()
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")

    private(set) var access: Access
    private(set) var isRunning = false
    @ObservationIgnored let capture = Capture()

    /// The session lives on its own queue, as AVFoundation asks: starting it takes a moment and must not hold up the
    /// UI.
    final class Capture: @unchecked Sendable {
        // Why unchecked: `session` is configured, started and stopped only on `queue`; the preview layer, which reads
        // it from the main thread, is allowed to.
        let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "GlassWork.CameraMirror")
        private var isConfigured = false

        func start() {
            queue.async { [self] in
                if !isConfigured {
                    isConfigured = true
                    guard let device = AVCaptureDevice.default(for: .video),
                          let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input)
                    else { return }
                    session.addInput(input)
                }
                if !session.isRunning { session.startRunning() }
            }
        }

        func stop() {
            queue.async { [self] in
                if session.isRunning { session.stopRunning() }
            }
        }
    }

    private init() {
        access = Self.currentAccess()
    }

    static func currentAccess() -> Access {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// Asks macOS the first time; after a refusal only System Settings can change it, so that opens instead.
    func requestAccess() async {
        if Self.currentAccess() == .notAsked {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        } else if let url = Self.settingsURL {
            NSWorkspace.shared.open(url)
        }
        access = Self.currentAccess()
        if access == .allowed, isRunning == false { start() }
    }

    func start() {
        access = Self.currentAccess()
        guard access == .allowed else { return }
        isRunning = true
        capture.start()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        capture.stop()
    }
}

/// The Mirror card: the camera, flipped like a mirror, while the card is open.
struct DockMirrorCard: View {
    private let camera = CameraMirror.shared

    var body: some View {
        DockMirrorCardContent(
            access: camera.access,
            preview: camera.access == .allowed ? AnyView(CameraPreview(session: camera.capture.session)) : nil,
            allow: { Task { await camera.requestAccess() } }
        )
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
    }
}

/// The card's face, apart from the camera, for snapshots.
struct DockMirrorCardContent: View {
    let access: CameraMirror.Access
    /// The live picture; nil draws the design's stand-in.
    var preview: AnyView?
    var allow: () -> Void = {}

    static let cameraOn = Color(hex: "#5BD45F")

    var body: some View {
        if access == .allowed {
            DockUtilityCard(module: .mirror, height: 250) {
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: "#2E3A8C"), Color(hex: "#6B5BB5")], startPoint: .top, endPoint: .bottom
                    )
                    DockGlyphView(glyph: .person, box: 80).foregroundStyle(.white).opacity(0.7)
                    if let preview { preview }
                }
                .frame(width: 288, height: 162)
                .clipShape(.rect(cornerRadius: 12))
                .placed(15, 51)
                Circle().fill(Self.cameraOn).frame(width: 10, height: 10).placed(281, 59)
                Text(loc("Camera on only while this card is open"))
                    .font(.system(size: 11))
                    .foregroundStyle(DockUtilityInk.tertiary)
                    .lineLimit(1)
                    .placed(15, 221)
            }
        } else {
            DockUtilityCard(module: .mirror, height: 170) {
                DockGlyphView(glyph: .camera, box: 28).foregroundStyle(Palette.orange).placed(15, 55)
                Text(loc("Camera access needed"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DockUtilityInk.strong)
                    .lineLimit(1)
                    .frame(width: 248, alignment: .leading)
                    .placed(55, 53)
                Text(loc("The camera runs only while this card is open."))
                    .font(.system(size: 12))
                    .foregroundStyle(DockUtilityInk.secondary)
                    .lineLimit(2)
                    .frame(width: 248, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .placed(55, 75)
                DockUtilityButton(title: loc("Allow Camera…"), width: 288, isPrimary: true, action: allow)
                    .placed(15, 125)
            }
        }
    }
}

/// The session's picture, filling its frame and flipped left to right.
private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context _: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_: NSView, context _: Context) {}
}

/// The tile: the design's round stand-in with a person, a green light while the camera is on, and dimmed with a
/// lock while macOS does not allow the camera.
struct DockMirrorTile: View {
    let size: CGFloat
    private let camera = CameraMirror.shared

    var body: some View {
        DockMirrorTileFace(access: camera.access, isOn: camera.isRunning, size: size)
    }
}

struct DockMirrorTileFace: View {
    let access: CameraMirror.Access
    let isOn: Bool
    let size: CGFloat

    private var unit: CGFloat {
        size / 56
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Circle()
                    .fill(LinearGradient(
                        colors: [Color(hex: "#2E3A8C"), Color(hex: "#6B5BB5")], startPoint: .top, endPoint: .bottom
                    ))
                    .frame(width: 40 * unit, height: 40 * unit)
                DockGlyphView(glyph: .person, box: 22 * unit).foregroundStyle(.white)
                    .offset(x: 9 * unit, y: 8 * unit)
            }
            .offset(x: 7 * unit, y: 7 * unit)
            if isOn {
                Circle().fill(DockMirrorCardContent.cameraOn)
                    .frame(width: 7 * unit, height: 7 * unit)
                    .offset(x: 39 * unit, y: 7 * unit)
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .opacity(access == .allowed ? 1 : 0.4)
        .overlay(alignment: .topLeading) {
            if access != .allowed {
                ZStack {
                    RoundedRectangle(cornerRadius: 10 * unit).fill(Palette.orange)
                    DockGlyphView(glyph: .lock, box: 12 * unit).foregroundStyle(.white)
                }
                .frame(width: 20 * unit, height: 20 * unit)
                .offset(x: 40 * unit, y: -6 * unit)
            }
        }
    }
}
