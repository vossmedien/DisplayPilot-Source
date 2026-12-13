import AppKit
import Combine

extension StatusBarController {
    func observePrivacyStatus() {
        updateStatusItemAppearance(isPresentationModeActive: privacyGuardStore.isPresentationModeActive)
        privacyCancellable = privacyGuardStore.$settings
            .map { $0.presentation.isActive() }
            .removeDuplicates()
            .sink { [weak self] isActive in
                self?.updateStatusItemAppearance(isPresentationModeActive: isActive)
            }
    }

    private func updateStatusItemAppearance(isPresentationModeActive: Bool) {
        guard let button = statusItem.button else { return }
        let symbolName = isPresentationModeActive ? "checkmark.shield.fill" : "display.2"
        let label = isPresentationModeActive
            ? L10n.string("privacyGuard.presentation.active", "Präsentationsmodus aktiv")
            : "DisplayPilot"
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: label)
        button.image?.isTemplate = true
        button.setAccessibilityLabel(label)
        button.toolTip = label
    }
}
