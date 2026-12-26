import GlassWorkCore
import SwiftUI

/// The switch and, once it is on, where the log is and what can be done with it.
public struct DiagnosticLogSection: View {
    @Binding private var isOn: Bool
    private let path: String
    private let size: Int
    private let reveal: () -> Void
    private let send: () -> Void

    public init(
        isOn: Binding<Bool>,
        path: String,
        size: Int,
        reveal: @escaping () -> Void,
        send: @escaping () -> Void
    ) {
        _isOn = isOn
        self.path = path
        self.size = size
        self.reveal = reveal
        self.send = send
    }

    public var body: some View {
        SettingsGroup(loc("Diagnostics")) {
            SettingsToggleRow(
                loc("Keep diagnostic log"),
                caption: loc("Off by default. Local file only; nothing is sent unless you click Send."),
                isOn: $isOn
            )
            if isOn {
                SettingsDivider()
                Text(verbatim: details)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(PageStyle.caption)
                    .lineLimit(2)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SettingsDivider()
                SettingsButtonRow {
                    SettingsButton(loc("Reveal log"), action: reveal)
                    SettingsButton(loc("Send to developer…"), action: send)
                    Spacer(minLength: 0)
                    Text(loc("Turning this off deletes the log."))
                        .font(.system(size: 11))
                        .foregroundStyle(PageStyle.caption)
                }
            }
        }
    }

    private var details: String {
        "\(path) · \(LocalizedFormat.size(Double(size))) · \(loc("keeps \(DiagnosticLog.keepDays) days"))"
    }
}

/// One saved copy of the settings and the button that brings it back.
public struct SettingsBackupRow: Identifiable {
    public let id: String
    public let title: String
    public let restore: @MainActor () -> Void

    public init(id: String, title: String, restore: @escaping @MainActor () -> Void) {
        self.id = id
        self.title = title
        self.restore = restore
    }
}

/// Where settings.json is, and reading, writing, backing up and resetting it.
public struct SettingsFileSection: View {
    private let path: String
    private let backups: [SettingsBackupRow]
    private let error: String?
    private let isUnreadable: Bool
    private let restoreLastWorking: (() -> Void)?
    private let reveal: () -> Void
    private let reload: () -> Void
    private let export: () -> Void
    private let importFile: () -> Void
    private let reset: () -> Void
    @State private var showsDetails: Bool
    @State private var showsAdvanced: Bool

    /// - Parameters:
    ///   - restoreLastWorking: Goes back to the last settings that worked. Nil when there are none.
    ///   - expanded: Opens "Details" and "Advanced", for snapshots.
    public init(
        path: String,
        backups: [SettingsBackupRow],
        error: String?,
        isUnreadable: Bool = false,
        expanded: Bool = false,
        restoreLastWorking: (() -> Void)? = nil,
        reveal: @escaping () -> Void,
        reload: @escaping () -> Void,
        export: @escaping () -> Void,
        importFile: @escaping () -> Void,
        reset: @escaping () -> Void
    ) {
        self.path = path
        self.backups = backups
        self.error = error
        self.isUnreadable = isUnreadable
        self.restoreLastWorking = restoreLastWorking
        self.reveal = reveal
        self.reload = reload
        self.export = export
        self.importFile = importFile
        self.reset = reset
        _showsDetails = State(initialValue: expanded)
        _showsAdvanced = State(initialValue: expanded)
    }

    public var body: some View {
        SettingsGroup(loc("Settings file")) {
            if isUnreadable {
                damaged
                SettingsDivider()
            } else if let error {
                errorText(error).padding(.vertical, 6)
                SettingsDivider()
            }
            disclosure(loc("Advanced"), isOpen: $showsAdvanced)
            if showsAdvanced {
                advanced
            }
        }
        // With damaged settings the card above already offers the reset; a second button would only puzzle.
        if !isUnreadable {
            SettingsGroup(loc("Reset")) {
                SettingsButtonRow {
                    SettingsButton(loc("Reset all settings…"), kind: .destructive, action: reset)
                    Spacer(minLength: 0)
                    Text(loc("Everything returns to its defaults. Press Command-Z to take it back."))
                        .font(.system(size: 11))
                        .foregroundStyle(PageStyle.caption)
                }
            }
        }
    }

    /// Plain words and the way out first; the system's own words and the path wait under "Details".
    private var damaged: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                restoreLastWorking == nil
                    ? loc("""
                    Your settings are damaged, so changes are not being saved right now. Click “Reset all settings”.
                    """)
                    : loc("""
                    Your settings are damaged, so changes are not being saved right now. \
                    Click “Restore the last working ones” or “Reset all settings”.
                    """)
            )
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(PageStyle.red)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                if let restoreLastWorking {
                    SettingsButton(loc("Restore the last working ones"), kind: .primary, action: restoreLastWorking)
                }
                SettingsButton(loc("Reset all settings…"), kind: .destructive, action: reset)
            }
            disclosure(loc("Details"), isOpen: $showsDetails)
            if showsDetails {
                if let error {
                    errorText(error)
                }
                pathField
                SettingsButton(loc("Reveal in Finder"), action: reveal)
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var advanced: some View {
        VStack(alignment: .leading, spacing: 4) {
            pathField
            HStack(spacing: 12) {
                SettingsButton(loc("Reveal in Finder"), action: reveal)
                SettingsButton(loc("Reload"), action: reload)
                SettingsButton(loc("Export…"), action: export)
                SettingsButton(loc("Import…"), action: importFile)
                Spacer(minLength: 0)
                Text(loc("Edits to the file apply live"))
                    .font(.system(size: 11))
                    .foregroundStyle(PageStyle.caption)
            }
        }
        .padding(.bottom, 4)
        KeyboardNavigationRows(backups, activate: { $0.restore() }) { backup in
            SettingsDivider().padding(.top, 6)
            SettingsRow(backup.title) {
                SettingsButton(loc("Restore")) { backup.restore() }
            }
        }
    }

    private var pathField: some View {
        Text(verbatim: path)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .background(PageStyle.field, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(PageStyle.fieldBorder, lineWidth: 1) }
    }

    private func errorText(_ error: String) -> some View {
        Text(error)
            .font(.system(size: 11))
            .foregroundStyle(PageStyle.red)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func disclosure(_ title: String, isOpen: Binding<Bool>) -> some View {
        Button {
            isOpen.wrappedValue.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(isOpen.wrappedValue ? 90 : 0))
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(PageStyle.caption)
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOpen.wrappedValue ? loc("Expanded") : loc("Collapsed"))
    }
}
