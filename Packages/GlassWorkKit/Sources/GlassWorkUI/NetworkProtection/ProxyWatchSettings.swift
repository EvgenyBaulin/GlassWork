import GlassWorkCore
import NetGuardCore
import SwiftUI

/// The saved endpoint changes only on enabling, Apply, or the explicit replacement button.
struct ProxyWatchSettings: View {
    let endpoint: ProxyEndpoint?
    var alternative: ProxyEndpoint?
    var detect: () async -> ProxyEndpoint? = { nil }
    var setEndpoint: (ProxyEndpoint?) -> Void = { _ in }
    var useAlternative: () -> Void = {}

    @State private var host: String
    @State private var port: String
    @State private var detecting = false
    @State private var notFound = false
    @State private var detectionTask: Task<Void, Never>?

    init(
        endpoint: ProxyEndpoint?, alternative: ProxyEndpoint? = nil,
        detect: @escaping () async -> ProxyEndpoint? = { nil },
        setEndpoint: @escaping (ProxyEndpoint?) -> Void = { _ in },
        useAlternative: @escaping () -> Void = {}
    ) {
        self.endpoint = endpoint
        self.alternative = alternative
        self.detect = detect
        self.setEndpoint = setEndpoint
        self.useAlternative = useAlternative
        _host = State(initialValue: endpoint?.host ?? "127.0.0.1")
        _port = State(initialValue: endpoint.map { String($0.port) } ?? "")
    }

    private var validated: ProxyEndpoint? { ProxyEndpoint.validated(host: host, port: port) }

    var body: some View {
        SettingsToggleRow(
            loc("Pause when the local proxy stops answering"),
            caption: endpoint.map { loc("Watching \($0.displayAddress)") },
            isOn: Binding(get: { endpoint != nil }, set: { enabled in
                cancelDetection()
                if enabled { findProxy(enable: true) } else { setEndpoint(nil) }
            })
        )
        .disabled(detecting)
        SettingsDivider()
        SettingsRow(loc("Proxy host")) {
            TextField(loc("Host"), text: $host)
                .textFieldStyle(.roundedBorder)
                .frame(width: 200)
                .onSubmit(apply)
        }
        SettingsRow(loc("Proxy port")) {
            TextField(loc("Port"), text: $port)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
                .onSubmit(apply)
        }
        if notFound {
            SettingsRow(loc("No local proxy found"), caption: loc("Enter the proxy host and port to watch."))
        } else if validated == nil, !port.isEmpty {
            SettingsNote(loc("Enter a valid host and a port from 1 to 65535."))
        }
        HStack {
            if detecting { ProgressView().controlSize(.small) }
            Spacer()
            SettingsButton(loc("Detect")) { findProxy(enable: false) }
                .disabled(detecting)
            SettingsButton(endpoint == nil ? loc("Watch this proxy") : loc("Apply"), action: apply)
                .disabled(validated == nil || validated == endpoint || detecting)
        }
        .padding(.vertical, 6)
        if let endpoint, let alternative {
            SettingsDivider()
            ProxyAlternativeHint(watched: endpoint, alternative: alternative, use: useAlternative)
                .padding(.vertical, 6)
        }
        Color.clear.frame(height: 0)
            .onChange(of: endpoint) { _, value in
                cancelDetection()
                notFound = false
                host = value?.host ?? host
                port = value.map { String($0.port) } ?? port
            }
            .onDisappear { cancelDetection() }
    }

    private func apply() {
        guard let validated else { return }
        cancelDetection()
        notFound = false
        setEndpoint(validated)
    }

    private func cancelDetection() {
        detectionTask?.cancel()
        detectionTask = nil
        detecting = false
    }

    private func findProxy(enable: Bool) {
        detecting = true
        notFound = false
        detectionTask = Task { @MainActor in
            let found = await detect()
            guard !Task.isCancelled else { return }
            detecting = false
            notFound = found == nil
            guard let found else { return }
            host = found.host
            port = String(found.port)
            if enable { setEndpoint(found) }
        }
    }
}

/// Shared by the page and the compact VPN row; the suggestion never accepts itself.
struct ProxyAlternativeHint: View {
    let watched: ProxyEndpoint
    let alternative: ProxyEndpoint
    var use: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(NetGuardText.proxyHint)
                .font(.subheadline)
                .foregroundStyle(Palette.orange.asText)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: NetGuardText.proxyAddresses(watched: watched, alternative: alternative))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Button(loc("Yes, watch the other one"), action: use)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }
}
