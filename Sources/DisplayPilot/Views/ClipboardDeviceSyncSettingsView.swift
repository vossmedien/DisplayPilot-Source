import AppKit
import SwiftUI

struct ClipboardDeviceSyncSettingsView: View {
    @ObservedObject var syncStore: ClipboardSyncStore
    @State private var pairingCode = ""
    @State private var confirmsLeave = false
    @State private var confirmsDelete = false
    @State private var confirmsRecoverySaved = false
    @State private var operationTask: Task<Void, Never>?

    var body: some View {
        Group {
            Divider()
            if syncStore.deviceSyncRequiresRecoveryConfirmation {
                recoveryConfirmationContent
            } else if syncStore.isDeviceGroupConfigured {
                ClipboardDeviceSyncConfiguredContent(
                    syncStore: syncStore,
                    confirmsLeave: $confirmsLeave,
                    confirmsDelete: $confirmsDelete
                )
            } else {
                setupContent
            }
        }
        .task {
            await syncStore.refreshDeviceSyncAvailability()
        }
        .confirmationDialog(
            L10n.string("clipboard.sync.device.leave.confirm", "Sync-Gruppe auf diesem Mac verlassen?"),
            isPresented: $confirmsLeave
        ) {
            Button(L10n.string("clipboard.sync.device.leave", "Gruppe verlassen"), role: .destructive) {
                runOperation { await syncStore.leaveDeviceGroup() }
            }
        }
        .confirmationDialog(
            L10n.string("clipboard.sync.device.delete.confirm", "Sync-Gruppe für alle Geräte löschen?"),
            isPresented: $confirmsDelete
        ) {
            Button(L10n.string("clipboard.sync.device.delete", "Gruppe für alle löschen"), role: .destructive) {
                runOperation { await syncStore.deleteDeviceGroup() }
            }
        }
        .onChange(of: syncStore.sensitiveUIEpoch) { _, _ in clearSensitiveUIState() }
        .onDisappear { clearSensitiveUIState() }
    }

    @ViewBuilder
    private var setupContent: some View {
        Text(L10n.string(
            "clipboard.sync.device.setup.detail",
            "Erstelle eine neue private Sync-Gruppe oder verbinde diesen Mac mit einem bereits freigegebenen Gerät."
        ))
        .font(.caption)
        .foregroundStyle(.secondary)
        Button {
            runOperation { await syncStore.createDeviceSyncGroup() }
        } label: {
            Label(L10n.string("clipboard.sync.device.create", "Neue Sync-Gruppe erstellen"), systemImage: "plus.circle")
        }
        .disabled(!syncStore.deviceSyncAvailability.allowsGroupCreation)
        if let guidance = syncStore.deviceSyncAvailability.guidance {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: availabilityIcon)
                Text(guidance)
                Spacer(minLength: 8)
                Button(L10n.string("common.retry", "Erneut versuchen")) {
                    runOperation { await syncStore.refreshDeviceSyncAvailability() }
                }
                .buttonStyle(.borderless)
            }
            .font(.caption)
            .foregroundStyle(availabilityColor)
        }
        HStack {
            TextField(
                L10n.string("clipboard.sync.device.code.placeholder", "Verbindungscode vom anderen Mac"),
                text: $pairingCode
            )
            .textFieldStyle(.roundedBorder)
            Button(L10n.string("clipboard.sync.device.connect", "Verbinden")) {
                let code = pairingCode
                runOperation { await syncStore.requestDevicePairing(code: code) }
            }
            .disabled(
                pairingCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !syncStore.deviceSyncAvailability.allowsPairing
            )
        }
        if let preview = syncStore.joinPreview {
            safetyFingerprint(preview.safetyFingerprint)
            Text(L10n.string(
                "clipboard.sync.device.approval.pending",
                "Vergleiche den Sicherheitscode auf beiden Macs und bestätige die Anfrage am bereits verbundenen Mac."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            Button(L10n.string("clipboard.sync.device.approval.check", "Bestätigung prüfen")) {
                runOperation { await syncStore.completeDevicePairing() }
            }
        }
    }

    @ViewBuilder
    private var recoveryConfirmationContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(
                L10n.string("clipboard.sync.device.recovery.required.title", "Wiederherstellung sichern"),
                systemImage: "key.fill"
            )
            .font(.headline)
            Text(L10n.string(
                "clipboard.sync.device.recovery.required.detail",
                "Sichere diesen Code jetzt. Erst nach deiner Bestätigung wird der Geräte-Sync aktiviert und es werden Clipboard-Daten hochgeladen."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            if let code = syncStore.pendingDeviceRecoveryCode {
                HStack(spacing: 8) {
                    Text(code)
                        .font(.system(.caption, design: .monospaced))
                        .lineLimit(3)
                        .textSelection(.enabled)
                        .privacySensitive()
                    Spacer(minLength: 8)
                    Button { copySecurely(code) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless)
                        .help(L10n.string("common.copy", "Kopieren"))
                }
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
            Toggle(
                L10n.string("clipboard.sync.device.recovery.required.confirm", "Ich habe den Wiederherstellungscode sicher gespeichert."),
                isOn: $confirmsRecoverySaved
            )
            Button {
                runOperation { await syncStore.confirmDeviceSyncRecoverySaved() }
            } label: {
                Label(
                    L10n.string("clipboard.sync.device.recovery.required.activate", "Geräte-Sync aktivieren"),
                    systemImage: "checkmark.shield"
                )
            }
            .buttonStyle(.borderedProminent)
            .disabled(!confirmsRecoverySaved || syncStore.pendingDeviceRecoveryCode == nil)
        }
        .padding(.vertical, 4)
    }

    private func safetyFingerprint(_ value: String) -> some View {
        LabeledContent(L10n.string("clipboard.sync.device.safety", "Sicherheitscode")) {
            Text(value).font(.system(.body, design: .monospaced)).textSelection(.enabled)
        }
    }

    private func copySecurely(_ value: String) {
        let epoch = syncStore.sensitiveUIEpoch
        runOperation {
            do {
                try await ClipboardCopyCenter.shared.copySensitiveText(
                    value,
                    title: L10n.string("clipboard.sync.device.protectedCode", "Geschützter Geräte-Sync-Code")
                )
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, epoch == syncStore.sensitiveUIEpoch else { return }
                syncStore.errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
    }

    private func runOperation(
        _ operation: @escaping @MainActor @Sendable () async -> Void
    ) {
        operationTask?.cancel()
        operationTask = Task { @MainActor in await operation() }
    }

    private func clearSensitiveUIState() {
        operationTask?.cancel()
        operationTask = nil
        pairingCode = ""
        confirmsRecoverySaved = false
    }

    private var availabilityIcon: String {
        switch syncStore.deviceSyncAvailability {
        case .checking: "hourglass"
        case .trialOrLicenseRequired, .licenseExpiredOrRevoked: "person.badge.key"
        default: "exclamationmark.triangle"
        }
    }

    private var availabilityColor: Color {
        switch syncStore.deviceSyncAvailability {
        case .checking: .secondary
        case .trialOrLicenseRequired, .licenseExpiredOrRevoked: .orange
        default: .red
        }
    }
}
