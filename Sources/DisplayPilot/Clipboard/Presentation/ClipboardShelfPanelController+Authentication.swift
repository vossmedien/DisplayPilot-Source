import AppKit
import Combine

@MainActor
extension ClipboardShelfPanelController {
    func observeApplicationDeactivation() {
        // AppKit delivers these notifications on its main thread. Decide at
        // receipt, so an auth-dialog resignation cannot outlive its auth token.
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.handleDeactivation() }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didHideNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.store.hide() }
            }
            .store(in: &cancellables)
    }

    func configureProtectedAuthenticationPresentation() {
        store.onProtectedVaultAuthenticationWillBegin = { [weak self] in
            guard let self else { return }
            self.cancelAuthenticationFocusWork()
            // This activation belongs to an explicit protected action. Never
            // activate again after awaiting the system authentication dialog.
            NSApp.activate(ignoringOtherApps: true)
            self.panel?.makeKey()
        }
        store.onProtectedVaultAuthenticationDidEnd = { [weak self] restoring in
            guard let self else { return false }
            self.cancelAuthenticationFocusWork()
            guard restoring,
                  self.store.isPresented,
                  let panel = self.panel, panel.isVisible else { return false }
            // A successful explicit authentication permits this one panel
            // return. macOS may still own key focus when its reply arrives;
            // requiring isActive/isKey here would discard every such success.
            // A fresh outside click/hide cancels the generation-bound request.
            let generation = self.store.presentationGeneration
            let origin = self.store.scope
            self.focusRequests.schedule(
                isEligible: { [weak self, weak panel] in
                    guard let self, let panel else { return false }
                    return panel.isVisible
                        && self.store.canReturnFocusAfterProtectedAuthentication(
                            presentation: generation,
                            origin: origin
                        )
                },
                focus: { [weak self, weak panel] in
                    panel?.makeKey()
                    self?.store.requestSearchFocus()
                }
            )
            return true
        }
    }

    private func cancelAuthenticationFocusWork() {
        focusRequests.cancel()
        panelResignTask?.cancel()
        panelResignTask = nil
    }
}
