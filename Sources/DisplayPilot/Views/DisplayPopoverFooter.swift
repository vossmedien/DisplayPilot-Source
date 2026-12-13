import SwiftUI

extension DisplayPopoverView {
    var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message = store.lastMessage {
                StatusMessageView(message: message, style: .info, showsCopyButton: false)
            }

            if let error = store.lastError {
                StatusMessageView(message: error, style: .error)
            }

            if let error = alwaysAwakeStore.lastError {
                StatusMessageView(message: error, style: .error)
            }

            Divider()

            if isFeatureEnabled(.displayControl) {
                HStack(spacing: 6) {
                    ShortcutChip(
                        title: L10n.string("shortcut.toggle", "Toggle"),
                        shortcut: hotKeyStore.displayToggleShortcut
                    )
                    ShortcutChip(
                        title: L10n.string("common.reset", "Reset"),
                        shortcut: hotKeyStore.brightnessResetShortcut
                    )
                    ShortcutChip(
                        title: L10n.string("shortcut.arrangement", "Anordnung"),
                        shortcut: hotKeyStore.displayArrangementShortcut
                    )
                }
            }

            HStack {
                if isFeatureEnabled(.privacyGuard) {
                    Button {
                        if privacyGuardStore.isPresentationModeActive {
                            privacyGuardStore.deactivatePresentationMode()
                        } else {
                            privacyGuardStore.activatePresentationMode()
                        }
                    } label: {
                        Label(
                            privacyGuardStore.isPresentationModeActive
                                ? L10n.string("privacyGuard.presentation.popover.stop", "Schutz beenden")
                                : L10n.string("privacyGuard.presentation.popover.start", "Schutz starten"),
                            systemImage: privacyGuardStore.isPresentationModeActive ? "stop.fill" : "shield.fill"
                        )
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!commercialStateStore.allowsProductActions)
                    .help(L10n.string("privacyGuard.presentation.title", "Präsentationsmodus"))
                    .accessibilityIdentifier("privacy-guard-popover-toggle")
                }

                Button {
                    onOpenSettings()
                } label: {
                    Label(L10n.string("settings.title.short", "Einstellungen"), systemImage: "keyboard")
                }
                .buttonStyle(.glass)

                Spacer()

                Button(L10n.string("common.quit", "Beenden")) {
                    onQuit()
                }
                .buttonStyle(.glass)
            }
        }
    }
}
