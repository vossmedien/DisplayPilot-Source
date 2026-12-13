import SwiftUI

struct ClipboardDeviceSyncConfiguredContent: View {
    @ObservedObject var syncStore: ClipboardSyncStore
    @Binding var confirmsLeave: Bool
    @Binding var confirmsDelete: Bool
    @State private var operationTask: Task<Void, Never>?

    var body: some View {
        Group {
            HStack {
                Text(L10n.string("clipboard.sync.device.members", "Verbundene Macs"))
                    .font(.headline)
                Spacer()
                Button {
                    runOperation { await syncStore.refreshDeviceMembers() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
            }
            ForEach(syncStore.deviceMembers) { member in
                HStack(spacing: 10) {
                    Image(systemName: member.isLocal ? "laptopcomputer.and.arrow.down" : "laptopcomputer")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(member.alias)
                        Text(member.isLocal
                            ? L10n.string("clipboard.sync.device.thisMac", "Dieser Mac")
                            : member.lastSeenAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !member.isLocal {
                        Button(role: .destructive) {
                            runOperation { await syncStore.revokeDevice(member) }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help(L10n.string("clipboard.sync.device.remove", "Gerät entfernen"))
                    }
                }
            }
            Button {
                runOperation { await syncStore.startDevicePairing() }
            } label: {
                Label(L10n.string("clipboard.sync.device.add", "Weiteren Mac verbinden"), systemImage: "link.badge.plus")
            }
            if let invitation = syncStore.pairingInvitation {
                invitationContent(invitation)
            }
            if let incoming = syncStore.incomingPairing {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.format(
                        "clipboard.sync.device.request.from",
                        "Verbindungsanfrage von %@",
                        incoming.deviceAlias
                    )).font(.headline)
                    safetyFingerprint(incoming.safetyFingerprint)
                    Button(L10n.string("clipboard.sync.device.approve", "Gerät freigeben")) {
                        runOperation { await syncStore.approveIncomingPairing() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            HStack {
                Button(L10n.string("clipboard.sync.device.leave", "Gruppe verlassen"), role: .destructive) {
                    confirmsLeave = true
                }
                Button(L10n.string("clipboard.sync.device.delete", "Gruppe für alle löschen"), role: .destructive) {
                    confirmsDelete = true
                }
            }
        }
        .onChange(of: syncStore.sensitiveUIEpoch) { _, _ in cancelOperation() }
        .onDisappear { cancelOperation() }
    }

    @ViewBuilder
    private func invitationContent(_ invitation: DeviceSyncPairingInvitation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("clipboard.sync.device.code", "Verbindungscode")).font(.headline)
            HStack {
                Text(invitation.code.encoded)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .privacySensitive()
                Button { copySecurely(invitation.code.encoded) } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.borderless)
            }
            Text(L10n.string(
                "clipboard.sync.device.code.detail",
                "Der Code ist einmalig und läuft nach kurzer Zeit ab. Teile ihn nur direkt mit dem gewünschten Mac."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            Button(L10n.string("clipboard.sync.device.request.check", "Auf Anfrage prüfen")) {
                runOperation { await syncStore.checkIncomingPairing() }
            }
        }
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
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

    private func cancelOperation() {
        operationTask?.cancel()
        operationTask = nil
    }
}
