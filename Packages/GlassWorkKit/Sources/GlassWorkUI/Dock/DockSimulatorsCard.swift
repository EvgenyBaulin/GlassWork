import GlassWorkCore
import SwiftUI

/// The Simulators card of the Dock: the simulators on this Mac, a click on one boots or shuts it down.
struct SimulatorsPanel: View {
    let store: SimulatorStore
    @State private var flash = CopiedFlash()

    var body: some View {
        SimulatorsCard(
            state: store.state,
            copied: flash.isShowing,
            onToggle: { device in
                Task { device.isBooted ? await store.shutdown(device) : await store.boot(device) }
            },
            onOpen: { Task { await store.openSimulator() } },
            onShutdownAll: { Task { await store.shutdownAll() } },
            onCopy: { command in
                DockPasteboard.copy(command)
                flash.show()
            },
            onRetry: { Task { await store.refresh() } }
        )
        // The list is read when the card opens; after that the app's slow pace keeps it current.
        .task { await store.refresh() }
    }
}

struct SimulatorsCard: View {
    static let rowLimit = 3
    static let installCommand = "xcode-select --install"

    let state: SimulatorState
    var copied = false
    var onToggle: (SimulatorDevice) -> Void = { _ in }
    var onOpen: () -> Void = {}
    var onShutdownAll: () -> Void = {}
    var onCopy: (String) -> Void = { _ in }
    var onRetry: () -> Void = {}

    var body: some View {
        switch state {
        case .toolsMissing: missingTools
        case let .failed(message): failure(message)
        case let .devices(devices) where !devices.isEmpty: list(Array(devices.prefix(Self.rowLimit)), all: devices)
        case .devices: empty
        case .unknown: waiting
        }
    }

    private var missingTools: some View {
        DockUtilityCard(module: .simulators, height: 190) {
            DevNotice(
                glyph: .warn,
                title: loc("Xcode not found"),
                message: loc("Install Xcode or its command line tools to list simulators."),
                tint: Palette.red
            )
            DevCommandBox(command: Self.installCommand).placed(15, 109)
            DockUtilityButton(
                title: copied ? loc("Copied") : loc("Copy command"),
                width: 288,
                isPrimary: true,
                action: { onCopy(Self.installCommand) }
            )
            .placed(15, 145)
        }
    }

    private func failure(_ message: String) -> some View {
        DockUtilityCard(module: .simulators, height: 158) {
            DevNotice(
                glyph: .warn,
                title: loc("Simulators could not be listed"),
                message: message,
                tint: Palette.red
            )
            DockUtilityButton(title: loc("Try again"), width: 140, action: onRetry).placed(15, 117)
        }
    }

    private var empty: some View {
        DockUtilityCard(module: .simulators, height: 126) {
            Text(loc("No simulators yet. Add a runtime in Xcode."))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DockUtilityInk.secondary)
                .placed(15, 55)
            DockUtilityButton(title: loc("Open Simulator"), width: 140, action: onOpen).placed(15, 85)
        }
    }

    private var waiting: some View {
        DockUtilityCard(module: .simulators, height: 126) {
            Text(loc("Looking for simulators…"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DockUtilityInk.secondary)
                .placed(15, 55)
        }
    }

    private func list(_ shown: [SimulatorDevice], all: [SimulatorDevice]) -> some View {
        let buttonsY = Double(40 * shown.count + 49)
        let hasBooted = all.contains { $0.isBooted }
        return DockUtilityCard(module: .simulators, height: Double(40 * shown.count + 86)) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, device in
                let y = Double(53 + 40 * index)
                Button { onToggle(device) } label: {
                    DevRowText(
                        title: device.name,
                        detail: "\(device.runtime) · \(device.isBooted ? loc("Booted") : loc("Shut down"))"
                    )
                    .frame(width: 272, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardNavigationItem(device.id, activate: { onToggle(device) })
                .placed(31, y)
                DevDot(tint: device.isBooted ? Palette.green : Palette.gray).placed(15, y + 5)
            }
            DockUtilityButton(title: loc("Open Simulator"), width: 140, action: onOpen).placed(15, buttonsY)
            DockUtilityButton(title: loc("Shut down all"), width: 140, action: onShutdownAll)
                .opacity(hasBooted ? 1 : 0.4)
                .disabled(!hasBooted)
                .placed(163, buttonsY)
        }
    }
}
