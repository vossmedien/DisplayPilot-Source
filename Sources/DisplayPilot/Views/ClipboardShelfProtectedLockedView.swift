import SwiftUI

struct ClipboardShelfProtectedLockedView: View {
    @ObservedObject var store: ClipboardShelfStore

    var body: some View {
        VStack(spacing: 11) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 26))
                .foregroundStyle(.secondary)
            Text(L10n.string("clipboard.shelf.protected.locked.title", "Geschützte Inhalte sind gesperrt"))
                .font(.headline)
            Text(L10n.string(
                "clipboard.shelf.protected.locked.detail",
                "Geschützte Inhalte erscheinen nicht im normalen Verlauf oder dessen Suche. Tresor-Sync kann separat in den Einstellungen aktiviert werden."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            Button {
                store.unlockProtectedVault()
            } label: {
                Label(
                    L10n.string("clipboard.vault.unlock", "Mit Touch ID oder Passwort öffnen"),
                    systemImage: "touchid"
                )
            }
            .disabled(store.isPerformingAction)
            if store.isPerformingAction { ProgressView().controlSize(.small) }
            if let error = store.protectedVaultError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .multilineTextAlignment(.center)
        .padding(20)
    }
}
