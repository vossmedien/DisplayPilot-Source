import SwiftUI

struct ClipboardSyncRecoverySheet: View {
    @ObservedObject var syncStore: ClipboardSyncStore
    let isSyncEnabled: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var recoveryCode = ""
    @State private var importValue = ""
    @State private var errorMessage: String?
    @State private var operationTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.string("clipboard.sync.recovery.title", "Sync-Schlüssel"))
                .font(.title2.weight(.semibold))
            Text(L10n.string(
                "clipboard.sync.recovery.detail",
                "Der Wiederherstellungscode entschlüsselt deine synchronisierten Inhalte. Bewahre ihn wie ein Passwort auf und teile ihn nur mit deinen eigenen Macs."
            ))
            .foregroundStyle(.secondary)

            if recoveryCode.isEmpty {
                Button(L10n.string("clipboard.sync.recovery.show", "Wiederherstellungscode anzeigen")) {
                    loadRecoveryCode()
                }
            } else {
                HStack {
                    Text(recoveryCode).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    Spacer()
                    Button { copySecurely(recoveryCode) } label: { Image(systemName: "doc.on.doc") }
                        .help(L10n.string("common.copy", "Kopieren"))
                }
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()
            TextField(
                L10n.string("clipboard.sync.recovery.import.placeholder", "Wiederherstellungscode"),
                text: $importValue
            )
            .textFieldStyle(.roundedBorder)
            Button(L10n.string("clipboard.sync.recovery.import", "Vorhandenen Schlüssel verwenden")) {
                importRecoveryCode()
            }
            .disabled(isSyncEnabled || importValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if isSyncEnabled {
                Text(L10n.string("clipboard.sync.recovery.disableFirst", "Deaktiviere den Sync vor dem Wechsel des Schlüssels."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let errorMessage { StatusMessageView(message: errorMessage, style: .error) }
            HStack {
                Spacer()
                Button(L10n.string("common.done", "Fertig")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 520)
        .onChange(of: syncStore.sensitiveUIEpoch) { _, _ in clearSensitiveState() }
        .onDisappear { clearSensitiveState() }
    }

    private func loadRecoveryCode() {
        let epoch = syncStore.sensitiveUIEpoch
        operationTask?.cancel()
        operationTask = Task { @MainActor in
            do {
                let code = try await syncStore.recoveryCode()
                try Task.checkCancellation()
                guard epoch == syncStore.sensitiveUIEpoch else { return }
                recoveryCode = code
                errorMessage = nil
            } catch is CancellationError {
                return
            } catch {
                errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
    }

    private func importRecoveryCode() {
        let value = importValue
        let epoch = syncStore.sensitiveUIEpoch
        operationTask?.cancel()
        operationTask = Task { @MainActor in
            do {
                try await syncStore.importRecoveryCode(value)
                try Task.checkCancellation()
                guard epoch == syncStore.sensitiveUIEpoch else { return }
                importValue = ""
                errorMessage = nil
            } catch is CancellationError {
                return
            } catch {
                errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
    }

    private func copySecurely(_ value: String) {
        let epoch = syncStore.sensitiveUIEpoch
        operationTask?.cancel()
        operationTask = Task { @MainActor in
            do {
                try await ClipboardCopyCenter.shared.copySensitiveText(
                    value,
                    title: L10n.string("clipboard.sync.recoveryCode", "Wiederherstellungscode")
                )
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, epoch == syncStore.sensitiveUIEpoch else { return }
                errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
    }

    private func clearSensitiveState() {
        operationTask?.cancel()
        operationTask = nil
        recoveryCode = ""
        importValue = ""
        errorMessage = nil
    }
}
