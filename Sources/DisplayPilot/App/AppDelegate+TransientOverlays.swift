import Foundation

extension AppDelegate {
    func configureTransientOverlays() {
        let coordinator = container.transientOverlayCoordinator
        ImageActionsCoordinator.shared.configure(overlays: coordinator) { [weak self] in
            self?.allowsImageWorkflows == true
        }
        ProjectAssetPanelCoordinator.shared.configure(overlays: coordinator) { [weak self] in
            self?.allowsImageWorkflows == true
        }
        let windowSwitcherStore = container.windowSwitcherStore
        let clipboardShelfStore = container.clipboardShelfStore

        coordinator.register(.windowSwitcher) { [weak windowSwitcherStore] in
            windowSwitcherStore?.cancel()
        }
        coordinator.register(
            .clipboardShelf,
            present: { [weak clipboardShelfStore] in clipboardShelfStore?.present() },
            dismiss: { [weak clipboardShelfStore] in clipboardShelfStore?.hide() }
        )
        coordinator.register(.snapHUD) { [weak snapHUDPanelController] in
            snapHUDPanelController?.hide()
        }
        coordinator.register(.commandPalette) { [weak commandPalettePanelController] in
            commandPalettePanelController?.hide()
        }
        coordinator.register(.smartPaste) { [weak smartPastePanelController] in
            smartPastePanelController?.hide()
        }
        coordinator.register(.cleanURL) { [weak clipboardURLCleanPanelController] in
            clipboardURLCleanPanelController?.hide()
        }
        coordinator.register(.quickPanel) { [weak quickPanelController] in
            quickPanelController?.hide()
        }

        windowSwitcherStore.onRequestTransientPresentation = { [weak coordinator] in
            coordinator?.requestPresentation(of: .windowSwitcher) ?? true
        }
        windowSwitcherStore.onTransientDismissed = { [weak coordinator] in
            coordinator?.didDismiss(.windowSwitcher)
        }
        clipboardShelfStore.onRequestTransientPresentation = { [weak coordinator] in
            coordinator?.requestPresentation(of: .clipboardShelf) ?? true
        }
        clipboardShelfStore.onTransientDismissed = { [weak coordinator] in
            coordinator?.didDismiss(.clipboardShelf)
        }
        snapHUDPanelController?.onRequestTransientPresentation = { [weak coordinator] in
            coordinator?.requestPresentation(of: .snapHUD) ?? true
        }
        snapHUDPanelController?.onTransientDismissed = { [weak coordinator] in
            coordinator?.didDismiss(.snapHUD)
        }
        commandPalettePanelController?.onRequestTransientPresentation = { [weak coordinator] in
            coordinator?.requestPresentation(of: .commandPalette) ?? true
        }
        commandPalettePanelController?.onTransientDismissed = { [weak self, weak coordinator] in
            self?.cancelCommandEntityPreparation()
            coordinator?.didDismiss(.commandPalette)
        }
        smartPastePanelController?.onRequestTransientPresentation = { [weak coordinator] in
            coordinator?.requestPresentation(of: .smartPaste) ?? true
        }
        smartPastePanelController?.onTransientDismissed = { [weak coordinator] in
            coordinator?.didDismiss(.smartPaste)
        }
        clipboardURLCleanPanelController?.onRequestTransientPresentation = { [weak coordinator] in
            coordinator?.requestPresentation(
                of: .cleanURL,
                restoresPreviousOnDismiss: true
            ) ?? true
        }
        clipboardURLCleanPanelController?.onTransientDismissed = { [weak coordinator] in
            coordinator?.didDismiss(.cleanURL)
        }
        quickPanelController?.onRequestTransientPresentation = { [weak coordinator] in
            coordinator?.requestPresentation(of: .quickPanel) ?? true
        }
        quickPanelController?.onTransientDismissed = { [weak self, weak coordinator] in
            self?.cancelCommandEntityPreparation()
            coordinator?.didDismiss(.quickPanel)
        }
        snapHUDPanelController?.scheduleInteractiveHUDWarmUp()
    }

    func stopTransientOverlays() {
        let coordinator = container.transientOverlayCoordinator
        coordinator.unregisterAll()
        container.windowSwitcherStore.onRequestTransientPresentation = nil
        container.windowSwitcherStore.onTransientDismissed = nil
        container.clipboardShelfStore.onRequestTransientPresentation = nil
        container.clipboardShelfStore.onTransientDismissed = nil
        snapHUDPanelController?.onRequestTransientPresentation = nil
        snapHUDPanelController?.onTransientDismissed = nil
        commandPalettePanelController?.onRequestTransientPresentation = nil
        commandPalettePanelController?.onTransientDismissed = nil
        smartPastePanelController?.onRequestTransientPresentation = nil
        smartPastePanelController?.onTransientDismissed = nil
        clipboardURLCleanPanelController?.onRequestTransientPresentation = nil
        clipboardURLCleanPanelController?.onTransientDismissed = nil
        quickPanelController?.onRequestTransientPresentation = nil
        quickPanelController?.onTransientDismissed = nil
    }
}
