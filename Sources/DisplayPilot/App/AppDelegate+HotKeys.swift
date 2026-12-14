import Foundation

extension AppDelegate {
    func configureHotKeys() {
        stopScreenshotShortcutOverride()
        displayToggleHotKeyService?.unregister()
        brightnessResetHotKeyService?.unregister()
        displayArrangementHotKeyService?.unregister()
        snapHUDHotKeyService?.unregister()
        presentationModeHotKeyService?.unregister()
        commandPaletteHotKeyService?.unregister()
        quickPanelHotKeyService?.unregister()

        guard allowsSessionSensitiveActions, !foregroundPause.blocksShortcuts else { return }
        guard requireCommercialProductAccess(presentLicense: false) else { return }

        let displayToggleHotKeyService = HotKeyService(
            descriptor: HotKeyService.Descriptor(
                shortcut: hotKeyStore.displayToggleShortcut,
                identifier: 1
            )
        ) { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard self?.allowsSessionSensitiveActions == true,
                      self?.isCoreFeatureEnabled(.displayControl) == true else { return }
                self?.store?.togglePrimaryPreset()
                self?.automationEventRouter?.handle(.hotKey(.displayToggle))
            }
        }

        let brightnessResetHotKeyService = HotKeyService(
            descriptor: HotKeyService.Descriptor(
                shortcut: hotKeyStore.brightnessResetShortcut,
                identifier: 2
            )
        ) { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard self?.allowsSessionSensitiveActions == true,
                      self?.isCoreFeatureEnabled(.displayControl) == true else { return }
                self?.dimmingStore?.refreshDisplays()
                self?.dimmingStore?.resetAll()
                self?.automationEventRouter?.handle(.hotKey(.brightnessReset))
            }
        }

        let displayArrangementHotKeyService = HotKeyService(
            descriptor: HotKeyService.Descriptor(
                shortcut: hotKeyStore.displayArrangementShortcut,
                identifier: 3
            )
        ) { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard self?.allowsSessionSensitiveActions == true,
                      self?.isCoreFeatureEnabled(.displayControl) == true else { return }
                SystemSettingsService.openDisplaySettings()
                self?.automationEventRouter?.handle(.hotKey(.displayArrangement))
            }
        }

        let snapHUDHotKeyService = HotKeyService(
            descriptor: HotKeyService.Descriptor(
                shortcut: hotKeyStore.snapHUDShortcut,
                identifier: 4
            )
        ) { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard self?.allowsSessionSensitiveActions == true,
                      self?.isCoreFeatureEnabled(.windowSnapHUD) == true else { return }
                self?.snapHUDPanelController?.toggle()
                self?.automationEventRouter?.handle(.hotKey(.snapHUD))
            }
        }

        let presentationModeHotKeyService = HotKeyService(
            descriptor: HotKeyService.Descriptor(
                shortcut: hotKeyStore.presentationModeShortcut,
                identifier: 5
            )
        ) { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard self?.allowsSessionSensitiveActions == true,
                      self?.isCoreFeatureEnabled(.privacyGuard) == true else { return }
                guard let store = self?.container.privacyGuardStore else { return }
                if store.isPresentationModeActive {
                    store.deactivatePresentationMode()
                } else {
                    store.activatePresentationMode()
                }
                self?.automationEventRouter?.handle(.hotKey(.presentationMode))
            }
        }

        let commandPaletteHotKeyService = HotKeyService(
            descriptor: HotKeyService.Descriptor(
                shortcut: hotKeyStore.commandPaletteShortcut,
                identifier: 6
            )
        ) { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard self?.allowsSessionSensitiveActions == true,
                      self?.isCoreFeatureEnabled(.commandPalette) == true else { return }
                self?.commandPalettePanelController?.toggle()
                self?.automationEventRouter?.handle(.hotKey(.commandPalette))
            }
        }

        let quickPanelHotKeyService = HotKeyService(
            descriptor: HotKeyService.Descriptor(
                shortcut: hotKeyStore.quickPanelShortcut,
                identifier: 7
            )
        ) { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard self?.allowsSessionSensitiveActions == true,
                      self?.isCoreFeatureEnabled(.quickPanel) == true,
                      self?.container.settingsStore.settings.commandPalette.isQuickPanelEnabled == true
                else { return }
                self?.quickPanelController?.toggle()
                self?.automationEventRouter?.handle(.hotKey(.quickPanel))
            }
        }

        self.displayToggleHotKeyService = displayToggleHotKeyService
        self.brightnessResetHotKeyService = brightnessResetHotKeyService
        self.displayArrangementHotKeyService = displayArrangementHotKeyService
        self.snapHUDHotKeyService = snapHUDHotKeyService
        self.presentationModeHotKeyService = presentationModeHotKeyService
        self.commandPaletteHotKeyService = commandPaletteHotKeyService
        self.quickPanelHotKeyService = quickPanelHotKeyService

        if isCoreFeatureEnabled(.displayControl) {
            registerBuiltInHotKey(displayToggleHotKeyService, logName: "Display toggle")
            registerBuiltInHotKey(brightnessResetHotKeyService, logName: "Brightness reset")
            registerBuiltInHotKey(displayArrangementHotKeyService, logName: "Display arrangement")
        }
        if isCoreFeatureEnabled(.windowSnapHUD) {
            registerBuiltInHotKey(snapHUDHotKeyService, logName: "Snap HUD")
        }
        if isCoreFeatureEnabled(.privacyGuard) {
            registerBuiltInHotKey(presentationModeHotKeyService, logName: "Presentation mode")
        }
        if isCoreFeatureEnabled(.commandPalette) {
            registerBuiltInHotKey(commandPaletteHotKeyService, logName: "Command palette")
        }
        if isCoreFeatureEnabled(.quickPanel),
           container.settingsStore.settings.commandPalette.isQuickPanelEnabled {
            registerBuiltInHotKey(quickPanelHotKeyService, logName: "Quick panel")
        }
        configureScreenshotShortcutOverride()
        container.extensionPlatformStore.updateReservedShortcuts(extensionReservedShortcuts())
    }

    func configureAutomationHotKeys() {
        automationHotKeyServices.forEach { $0.unregister() }
        automationHotKeyServices.removeAll()

        guard allowsSessionSensitiveActions, !foregroundPause.blocksShortcuts else { return }
        guard requireCommercialProductAccess(presentLicense: false) else { return }
        guard isCoreFeatureEnabled(.automation) else { return }

        let builtInHotKeys = activeBuiltInHotKeys()
        let shortcutConflicts = automationStore.shortcutConflicts(builtInHotKeys: builtInHotKeys)
        for conflict in shortcutConflicts {
            logger.error("Automation hotkey conflict for \(conflict.shortcut.displayTitle, privacy: .public), sources: \(conflict.sourceCount, privacy: .public). Conflicting automation hotkey will not be registered.")
        }

        for (index, entry) in automationStore.registrableShortcutRules(builtInHotKeys: builtInHotKeys).enumerated() {
            let shortcut = entry.shortcut
            let service = HotKeyService(
                descriptor: HotKeyService.Descriptor(
                    shortcut: shortcut,
                    identifier: UInt32(1_000 + index)
                )
            ) { [weak self] in
                DispatchQueue.main.async { [weak self] in
                    self?.automationEventRouter?.handle(.shortcut(shortcut))
                }
            }

            do {
                try service.register()
                automationHotKeyServices.append(service)
            } catch {
                let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                logger.error("Automation hotkey registration failed: \(redactedError, privacy: .public)")
            }
        }
    }

    func configureFocusedMediaKeys() {
        guard allowsSessionSensitiveActions else {
            focusedMediaKeyService?.stop()
            return
        }
        guard requireCommercialProductAccess(presentLicense: false) else {
            focusedMediaKeyService?.stop()
            return
        }
        guard let focusedMediaKeyService else {
            return
        }

        if (isCoreFeatureEnabled(.focusedBrightnessKeys) &&
            container.settingsStore.settings.followsFocusedDisplayForBrightnessKeys) ||
            (isCoreFeatureEnabled(.focusedVolumeKeys) &&
             container.settingsStore.settings.followsFocusedDisplayForVolumeKeys) ||
            (isCoreFeatureEnabled(.adaptiveDisplay) &&
             container.adaptiveDisplayStore.settings.syncsExternalDisplays) ||
            MultiOutputAudioStore.shared.isActive ||
            AppVolumeStore.shared?.isAvailable == true {
            focusedMediaKeyService.start()
        } else {
            focusedMediaKeyService.stop()
        }
    }

    private func registerBuiltInHotKey(_ service: HotKeyService, logName: String) {
        do {
            try service.register()
        } catch {
            let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            logger.error("\(logName, privacy: .public) hotkey registration failed: \(redactedError, privacy: .public)")
        }
    }

}
