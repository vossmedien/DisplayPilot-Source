import AppKit
import SwiftUI

struct SensitiveClipboardVaultSettingsView: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var syncStore: ClipboardSyncStore
    @StateObject private var store: SensitiveClipboardVaultStore

    init(
        settingsStore: DisplayPilotSettingsStore,
        syncStore: ClipboardSyncStore,
        sensitiveVault: any SensitiveClipboardVaultStoring = SensitiveClipboardVaultService.shared
    ) {
        self.settingsStore = settingsStore
        self.syncStore = syncStore
        _store = StateObject(
            wrappedValue: SensitiveClipboardVaultStore(service: sensitiveVault)
        )
    }

    var body: some View {
        ClipboardSettingsPanel(
            title: L10n.string("clipboard.vault.title", "Geschützter Tresor"),
            systemImage: "lock.shield"
        ) {
            Toggle(
                L10n.string("clipboard.vault.storeSecrets", "Erkannte sensible Inhalte geschützt speichern"),
                isOn: Binding(
                    get: { settingsStore.settings.clipboard.storesDetectedSecretsInProtectedVault },
                    set: { value in
                        settingsStore.updateClipboardSettings {
                            $0.storesDetectedSecretsInProtectedVault = value
                        }
                    }
                )
            )
            .toggleStyle(.switch)

            Text(L10n.string(
                "clipboard.vault.detail",
                "Kopierte und per OCR erkannte Passwörter oder Tokens werden automatisch getrennt verschlüsselt. Öffnen und Ändern erfordert Touch ID oder dein Mac-Anmeldepasswort. Sie erscheinen ausschließlich im geschützten Shelf-Ordner, nie in der normalen Suche oder in Diagnoseexporten. Eine Synchronisierung ist separat aktivierbar."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            protectedSyncControls

            if settingsStore.settings.clipboard.storesDetectedSecretsInProtectedVault {
                if store.isUnlocked {
                    HStack {
                        Label(
                            L10n.plural(
                                "clipboard.vault.count",
                                count: store.records.count,
                                zero: "Keine geschützten Einträge",
                                one: "Ein geschützter Eintrag",
                                other: "%d geschützte Einträge"
                            ),
                            systemImage: "lock.open"
                        )
                        Spacer()
                        Button(L10n.string("clipboard.vault.lock", "Sperren")) { store.lock() }
                    }
                    ForEach(store.records) { record in
                        HStack(spacing: 9) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.displayName).lineLimit(1)
                                ClipboardSourceURLButton(sourceURL: record.sourceWebURL) {
                                    store.openSourceWebsite(recordID: record.id)
                                }
                                Text(record.createdAt, style: .relative)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { store.beginRenaming(record) } label: { Image(systemName: "pencil") }
                                .buttonStyle(.borderless)
                                .disabled(store.isWorking)
                                .help(L10n.string("clipboard.itemName.rename", "Umbenennen …"))
                            Button { store.copy(record) } label: { Image(systemName: "doc.on.doc") }
                                .buttonStyle(.borderless)
                                .disabled(store.isWorking)
                                .help(L10n.string("common.copy", "Kopieren"))
                            Button(role: .destructive) { store.delete(record) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                                .disabled(store.isWorking)
                        }
                        .padding(.vertical, 3)
                        .contextMenu {
                            Button(L10n.string("clipboard.itemName.rename", "Umbenennen …")) { store.beginRenaming(record) }
                        }
                    }
                } else {
                    Button {
                        store.unlock()
                    } label: {
                        Label(L10n.string("clipboard.vault.unlock", "Mit Touch ID oder Passwort öffnen"), systemImage: "touchid")
                    }
                    .disabled(store.isWorking)
                    .accessibilityIdentifier("clipboard-vault-unlock")
                }
            }

            if store.isWorking { ProgressView().controlSize(.small) }
            if let error = store.error { StatusMessageView(message: error, style: .error) }
        }
        .sheet(item: $store.pendingItemName) { request in
            ClipboardItemNameEditor(request: request) { try await store.saveName(request, value: $0) }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
            store.lock()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
            store.lock()
        }
        .onChange(of: settingsStore.settings.clipboard.storesDetectedSecretsInProtectedVault) {
            if !settingsStore.settings.clipboard.storesDetectedSecretsInProtectedVault { store.lock() }
        }
        .onDisappear { store.lock() }
    }

    @ViewBuilder
    private var protectedSyncControls: some View {
        let provider = settingsStore.settings.clipboard.syncProvider
        Divider()
        Text(L10n.string("clipboard.vault.sync.title", "Geschützten Tresor synchronisieren"))
            .font(.subheadline.weight(.medium))
        Text(L10n.string(
            "clipboard.vault.sync.detail",
            "Optional und Ende-zu-Ende verschlüsselt. Vor dem ersten Upload entsperrst du den Tresor. Andere verbundene Macs speichern empfangene Einträge wieder in ihrem geschützten Tresor."
        ))
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        if provider == .disabled {
            Text(L10n.string(
                "clipboard.vault.sync.configureFirst",
                "Richte zuerst iCloud- oder DisplayPilot-Geräte-Sync ein."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        } else {
            Text(provider == .iCloud
                 ? L10n.string("clipboard.vault.sync.providerICloud", "Über iCloud")
                 : L10n.string("clipboard.vault.sync.providerDevices", "Über DisplayPilot-Geräte-Sync"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if provider.isEnabled, settingsStore.settings.clipboard.syncsProtectedVault(for: provider) {
            HStack {
                Label(protectedSyncStatus, systemImage: "lock.shield")
                Spacer()
                Button(L10n.string("clipboard.vault.sync.disable", "Ausschalten")) {
                    syncStore.disableProtectedVaultSync()
                }
            }
            Text(L10n.string(
                "clipboard.vault.sync.disableDetail",
                "Ausschalten stoppt diesen Sync-Kanal. Bereits empfangene Kopien bleiben auf anderen Macs gespeichert."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
        } else if provider.isEnabled {
            Button(L10n.string("clipboard.vault.sync.enable", "Tresor-Sync aktivieren …")) {
                Task { await syncStore.enableProtectedVaultSync() }
            }
            .disabled(syncStore.protectedVaultState == .preparing)
            .accessibilityIdentifier("clipboard-vault-sync-enable")
        }
        if let error = syncStore.protectedVaultError {
            StatusMessageView(message: error, style: .error)
        }
    }

    private var protectedSyncStatus: String {
        switch syncStore.protectedVaultState {
        case .disabled: L10n.string("clipboard.vault.sync.disabled", "Angehalten")
        case .preparing: L10n.string("clipboard.vault.sync.preparing", "Wird vorbereitet …")
        case .syncing: L10n.string("clipboard.vault.sync.syncing", "Wird synchronisiert …")
        case .waitingForUnlock: L10n.string("clipboard.vault.sync.unlockNeeded", "Wartet auf Entsperren")
        case .upToDate: L10n.string("clipboard.vault.sync.current", "Aktuell")
        case .failed: L10n.string("clipboard.vault.sync.failed", "Synchronisierung unterbrochen")
        }
    }
}
