import SwiftUI

struct ExtensionSettingsIntro: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.string("extension.intro.title", "Dein modularer DisplayPilot-Baukasten"))
                    .font(.headline)
                Text(L10n.string(
                    "extension.intro.detail",
                    "Aktiviere nur, was du verwendest. Deaktivierte Funktionen geben Hotkeys, Listener, Timer und Capture-Ressourcen frei; ihre Einstellungen und Daten bleiben erhalten. Bildschirm- und Nutzdaten werden lokal verarbeitet."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }
}
