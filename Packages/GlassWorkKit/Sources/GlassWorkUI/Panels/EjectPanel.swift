import AppKit
import GlassWorkCore
import SwiftUI

struct EjectPanel: View {
    let monitor: SystemMonitor
    private let activity = EjectActivity.shared

    var body: some View {
        EjectPanelContent(
            volumes: monitor.ejectableVolumes,
            asksFirst: monitor.ejectOptions.asksFirst,
            ejecting: activity.ejecting,
            failures: activity.failures,
            eject: eject
        )
    }

    private func eject(_ volumes: [DiskVolume]) {
        activity.eject(volumes) {
            monitor.refresh(includingSlow: true)
            activity.forget(except: monitor.ejectableVolumes)
        }
    }
}

/// The panel from plain values, so a snapshot can draw it.
struct EjectPanelContent: View {
    let volumes: [DiskVolume]
    let asksFirst: Bool
    var ejecting: Set<String> = []
    var failures: [String: String] = [:]
    let eject: ([DiskVolume]) -> Void

    var body: some View {
        PanelFrame(module: .eject, subtitle: loc("\(volumes.count) volumes")) {
            EjectList(volumes: volumes, asksFirst: asksFirst, ejecting: ejecting, failures: failures, eject: eject)
        }
    }
}

/// The volumes and Eject All. The question stays inside the panel, which a separate dialog would close.
struct EjectList: View {
    let volumes: [DiskVolume]
    let asksFirst: Bool
    /// Paths of volumes being ejected, and why the ones that would not go are still here.
    let ejecting: Set<String>
    let failures: [String: String]
    let eject: ([DiskVolume]) -> Void
    @State private var isConfirming: Bool

    init(
        volumes: [DiskVolume],
        asksFirst: Bool,
        startsConfirming: Bool = false,
        ejecting: Set<String> = [],
        failures: [String: String] = [:],
        eject: @escaping ([DiskVolume]) -> Void
    ) {
        self.volumes = volumes
        self.asksFirst = asksFirst
        self.ejecting = ejecting
        self.failures = failures
        self.eject = eject
        _isConfirming = State(initialValue: startsConfirming)
    }

    var body: some View {
        if volumes.isEmpty {
            Text(loc("Nothing to eject")).foregroundStyle(.secondary).font(.system(size: 12))
        } else {
            VStack(alignment: .leading, spacing: 16) {
                KeyboardNavigationRows(volumes, activate: { volume in
                    if !ejecting.contains(volume.path) { eject([volume]) }
                }) { volume in
                    row(volume)
                }
            }
        }
        if volumes.count > 1 {
            Group {
                if isConfirming {
                    confirmation
                } else {
                    Button(action: ejectAllTapped) {
                        Text(loc("Eject all"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28, alignment: .leading)
                            .background(Self.selectionBlue, in: .rect(cornerRadius: 10))
                            .contentShape(.rect(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 12)
        }
    }

    private static let selectionBlue = Color(red: 0.145, green: 0.388, blue: 0.922)

    private func row(_ volume: DiskVolume) -> some View {
        let failure = ejecting.contains(volume.path) ? nil : failures[volume.path]
        let isImage = volume.isDiskImage == true
        return HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle().fill(.primary.opacity(0.1))
                PanelGlyph(kind: isImage ? .disc : .drive, box: 16)
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(volume.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(failure ?? detail(volume))
                    .font(.system(size: 11))
                    .foregroundStyle(failure == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Palette.orange.asText))
                    .lineLimit(1)
                    .padding(.top, 1.5)
                if !isImage, failure == nil, volume.total > 0 {
                    ThinBar(value: 1 - volume.freeShare, tint: Palette.cyan)
                        .frame(width: 170)
                        .padding(.top, 6)
                }
            }
            Spacer(minLength: 4)
            control(volume, failure: failure).frame(height: 32)
        }
        .frame(minHeight: 40, alignment: .top)
    }

    private func detail(_ volume: DiskVolume) -> String {
        let total = LocalizedFormat.size(Double(volume.total))
        if volume.isDiskImage == true {
            return loc("Disk image · \(total)")
        }
        return loc("\(LocalizedFormat.size(Double(volume.free))) free of \(total)")
    }

    @ViewBuilder
    private func control(_ volume: DiskVolume, failure: String?) -> some View {
        if ejecting.contains(volume.path) {
            ProgressView().controlSize(.small).frame(width: 26, height: 26).help(loc("Ejecting…"))
        } else {
            Button {
                eject([volume])
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            failure == nil ? AnyShapeStyle(.primary.opacity(0.12)) :
                                AnyShapeStyle(Palette.orange.opacity(0.2))
                        )
                    PanelGlyph(
                        kind: failure == nil ? .eject : .alert,
                        box: 14,
                        color: failure == nil ? .primary : Palette.orange
                    )
                }
                .frame(width: 26, height: 26)
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help(failure ?? loc("Eject"))
        }
    }

    private var confirmation: some View {
        HStack {
            Text(loc("Eject \(volumes.count) disks?")).font(.system(size: 12))
            Spacer()
            Button(loc("Cancel")) { isConfirming = false }.controlSize(.small)
            Button(loc("Eject")) { ejectAll() }.controlSize(.small)
        }
    }

    private func ejectAllTapped() {
        if asksFirst {
            isConfirming = true
        } else {
            ejectAll()
        }
    }

    private func ejectAll() {
        isConfirming = false
        eject(volumes)
    }
}
