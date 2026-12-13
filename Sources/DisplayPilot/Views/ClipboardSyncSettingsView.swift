import AppKit
import SwiftUI

struct ClipboardSyncSettingsView: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var syncStore: ClipboardSyncStore
    @State private var showsRecoverySheet = false

    private var settings: ClipboardSettings { settingsStore.settings.clipboard }

    var body: some View {
        ClipboardSettingsPanel(
            title: L10n.string("clipboard.sync.title", "Geräteübergreifender Sync"),
            systemImage: "arrow.triangle.2.circlepath"
        ) {
            Picker(
                L10n.string("clipboard.sync.provider", "Sync-Anbieter"),
                selection: settingBinding(\.syncProvider)
            ) {
                Text(L10n.string("clipboard.sync.provider.off", "Aus")).tag(ClipboardSyncProvider.disabled)
                Text("iCloud").tag(ClipboardSyncProvider.iCloud)
                Text(L10n.string("clipboard.sync.provider.devices", "DisplayPilot Geräte-Sync"))
                    .tag(ClipboardSyncProvider.displayPilotDevices)
            }
            .pickerStyle(.radioGroup)
            .disabled(!settings.hasAcceptedPrivacyDisclosure)
            Text(providerDetail)
            .font(.caption)
            .foregroundStyle(.secondary)

            if settings.syncProvider == .displayPilotDevices {
                ClipboardDeviceSyncSettingsView(syncStore: syncStore)
            }

            Toggle(
                L10n.string("clipboard.sync.history", "Auch den Zwischenablageverlauf synchronisieren"),
                isOn: settingBinding(\.syncsHistory)
            )
            .disabled(!settings.isSyncEnabled)
            Text(L10n.string(
                "clipboard.sync.history.detail",
                "Standardmäßig bleiben Verlauf und kopierte Dateien auf diesem Mac. Aktiviere dies nur für Geräte, denen du vertraust."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            if settings.isSyncEnabled {
                Divider()
                HStack(spacing: 10) {
                    syncStatus
                    Spacer()
                    Button {
                        syncStore.syncNow()
                    } label: {
                        Label(L10n.string("clipboard.sync.now", "Jetzt synchronisieren"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(syncStore.state == .syncing || syncStore.state == .preparing)
                }
            }
            if let lastSyncedAt = syncStore.lastSyncedAt {
                LabeledContent(L10n.string("clipboard.sync.last", "Letzter Sync")) {
                    Text(lastSyncedAt.formatted(date: .abbreviated, time: .shortened))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let fingerprint = syncStore.keyFingerprint {
                LabeledContent(L10n.string("clipboard.sync.fingerprint", "Schlüssel-Fingerabdruck")) {
                    Text(fingerprint).monospaced().textSelection(.enabled)
                }
                .font(.caption)
            }
            if !syncStore.devices.isEmpty {
                LabeledContent(L10n.string("clipboard.sync.devices", "Verfügbare Macs")) {
                    Text(syncStore.devices.map(\.alias).joined(separator: ", "))
                        .lineLimit(2)
                }
                .font(.caption)
            }
            if let error = syncStore.errorMessage {
                StatusMessageView(message: error, style: .error)
            }

            Button {
                showsRecoverySheet = true
            } label: {
                Label(L10n.string("clipboard.sync.recovery", "Sync-Schlüssel verwalten"), systemImage: "key")
            }
        }
        .sheet(isPresented: $showsRecoverySheet) {
            ClipboardSyncRecoverySheet(syncStore: syncStore, isSyncEnabled: settings.isSyncEnabled)
        }
    }

    private var providerDetail: String {
        switch settings.syncProvider {
        case .disabled:
            L10n.string("clipboard.sync.provider.off.detail", "Auf diesem Mac ist kein Netzwerk-Sync aktiv.")
        case .iCloud:
            L10n.string(
                "clipboard.sync.detail.icloud",
                "Ende-zu-Ende verschlüsselt über den privaten iCloud-Bereich dieses Apple-Accounts."
            )
        case .displayPilotDevices:
            L10n.string(
                "clipboard.sync.detail.devices",
                "Ende-zu-Ende verschlüsselt zwischen freigegebenen Macs – unabhängig vom verwendeten Apple-Account."
            )
        }
    }

    @ViewBuilder
    private var syncStatus: some View {
        switch syncStore.state {
        case .disabled:
            Label(L10n.string("clipboard.sync.state.disabled", "Aus"), systemImage: "pause.circle")
        case .preparing:
            Label(L10n.string("clipboard.sync.state.preparing", "Sync wird vorbereitet"), systemImage: "clock")
        case .syncing:
            Label(L10n.string("clipboard.sync.state.syncing", "Synchronisiert"), systemImage: "arrow.triangle.2.circlepath")
        case .upToDate:
            Label(L10n.string("clipboard.sync.state.ready", "Aktuell"), systemImage: "checkmark.icloud")
                .foregroundStyle(.green)
        case .failed:
            Label(L10n.string("clipboard.sync.state.failed", "Nicht verfügbar"), systemImage: "exclamationmark.icloud")
                .foregroundStyle(.red)
        }
    }

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<ClipboardSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settingsStore.settings.clipboard[keyPath: keyPath] },
            set: { value in settingsStore.updateClipboardSettings { $0[keyPath: keyPath] = value } }
        )
    }
}
