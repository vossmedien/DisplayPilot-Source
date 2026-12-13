import SwiftUI

struct WindowSwitcherSecureInputWarning: View {
    let health: WindowSwitcherKeyboardHealth

    var body: some View {
        if health.secureInputEnabled {
            StatusMessageView(
                message: L10n.string(
                    "windowSwitcher.secureInput.warning",
                    "macOS Secure Input ist aktiv. Globale Tastenkürzel können derzeit keine Tastatureingaben empfangen. Falls keine Passwortabfrage geöffnet ist, bitte abmelden oder den Mac neu starten."
                ),
                style: .warning,
                showsCopyButton: false
            )
            .accessibilityIdentifier("window-switcher-secure-input-warning")
        }
    }
}
