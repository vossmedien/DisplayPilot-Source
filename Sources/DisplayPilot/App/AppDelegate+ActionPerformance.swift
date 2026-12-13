import AppKit
import Foundation
extension AppDelegate {
    func performAction(_ request: DisplayPilotActionRequest) -> DisplayPilotActionResult {
        if case .openSettings = request {
            // Settings remain readable so users can activate, restore, or inspect local data.
        } else if !allowsSessionSensitiveActions {
            return sessionSecurityActionFailure
        } else if !requireCommercialProductAccess(commercialCapability(for: request)) {
            return commercialAccessFailure
        } else {
            let availability = commandAvailability(for: request)
            guard availability.isExecutable else {
                return .failure(availability.message ?? L10n.string(
                    "actions.feature.unavailable",
                    "Diese Funktion ist derzeit nicht verfügbar."
                ))
            }
        }
        switch request {
        case .setPresentationMode(let isActive, let duration):
            guard container.settingsStore.settings.privacyGuard.isEnabled else {
                return .failure(L10n.format(
                    "commandPalette.availability.featureDisabled",
                    "%@ ist im Funktionsbaukasten deaktiviert.",
                    L10n.string("feature.core.privacyGuard.title", "Präsentationsschutz")
                ))
            }
            if isActive {
                container.privacyGuardStore.activatePresentationMode(duration: duration)
            } else {
                container.privacyGuardStore.deactivatePresentationMode()
            }
            return .success(presentationModeResultTitle(isActive: isActive))

        case .togglePresentationMode:
            let activates = !container.privacyGuardStore.isPresentationModeActive
            return performAction(.setPresentationMode(isActive: activates, duration: nil))

        case .applyWorkspace(let profileID):
            return applyWorkspaceAction(profileID: profileID)
        case .showProjectWorkflow:
            return showProjectWorkflowAction()
        case .showProjectAssets:
            return showProjectAssetsAction()

        case .undoWorkspace:
            guard container.workspaceAutopilotStore.canUndo,
                  !container.workspaceAutopilotStore.isRunning else {
                return .failure(L10n.string("actions.workspace.undoUnavailable", "Es gibt keinen rückgängig machbaren Workspace-Wechsel."))
            }
            container.workspaceAutopilotStore.undo()
            return .success(L10n.string("actions.workspace.undoStarted", "Der letzte Workspace-Wechsel wird rückgängig gemacht."))

        case .applyDisplayPreset(let presetID):
            guard let preset = DisplayPreset.preset(withID: presetID), let store else {
                return .failure(L10n.string("actions.display.notFound", "Display-Preset nicht gefunden."))
            }
            store.apply(preset)
            return .success(L10n.format("actions.display.applied", "%@ angewendet.", preset.title))

        case .switchInput(let profileID):
            guard let profile = inputSwitchStore.routingProfile(withID: profileID) else {
                return .failure(L10n.string("actions.input.notFound", "Input-Profil nicht gefunden."))
            }
            inputSwitchStore.switchAll(to: profile)
            return inputSwitchStore.lastError.map(DisplayPilotActionResult.failure)
                ?? .success(L10n.format(
                    "actions.input.started",
                    "Input-Wechsel zu %@ gestartet.",
                    profile.title(localDeviceName: inputSwitchStore.localDeviceName)
                ))

        case .restoreWindowLayout(let snapshotID):
            let succeeded = windowLayoutStore.restoreSnapshot(withID: snapshotID)
            let message = succeeded ? windowLayoutStore.lastMessage : windowLayoutStore.lastError
            return succeeded
                ? .success(message ?? L10n.string("actions.windowLayout.applied", "Fensterlayout angewendet."))
                : .failure(message ?? L10n.string("actions.windowLayout.failed", "Fensterlayout konnte nicht angewendet werden."))

        case .snapFocusedWindow(let action):
            windowLayoutStore.snapFocusedWindow(action)
            return windowLayoutStore.lastError.map(DisplayPilotActionResult.failure)
                ?? .success(windowLayoutStore.lastMessage
                    ?? L10n.format("actions.window.snapped", "Fenster angeordnet: %@.", action.title))

        case .showClipboardShelf:
            container.clipboardShelfStore.present()
            let succeeded = container.clipboardShelfStore.isPresented
                || container.clipboardShelfStore.presentationTask != nil
            return succeeded
                ? .success(L10n.string("actions.clipboardShelf.opened", "Zwischenablage geöffnet."))
                : .failure(L10n.string("actions.clipboardShelf.blocked", "Zwischenablage ist derzeit geschützt."))

        case .showSmartPaste(let format):
            let succeeded = container.smartPasteCoordinator.present(format: format)
            return succeeded
                ? .success(L10n.string("actions.smartPaste.opened", "Smart-Paste-Vorschau geöffnet."))
                : .failure(container.smartPasteCoordinator.error
                    ?? L10n.string("actions.smartPaste.failed", "Smart Paste konnte nicht geöffnet werden."))

        case .showCleanURL:
            let succeeded = container.clipboardURLCleanCoordinator.presentCurrentClipboard()
            return succeeded
                ? .success(L10n.string("actions.cleanURL.opened", "Clean-URL-Vorschau geöffnet."))
                : .failure(container.clipboardURLCleanCoordinator.error
                    ?? L10n.string("actions.cleanURL.failed", "Clean URL konnte nicht geöffnet werden."))

        case .showQuickPanel:
            guard container.settingsStore.settings.commandPalette.isQuickPanelEnabled else {
                container.settingsWindowController.show(section: .shortcuts)
                return .failure(L10n.string(
                    "actions.quickPanel.disabled",
                    "Das Quick Panel ist deaktiviert. Die Shortcut-Einstellungen wurden geöffnet."
                ))
            }
            quickPanelController?.show()
            return .success(L10n.string("actions.quickPanel.opened", "Quick Panel geöffnet."))

        case .setClipboardCapturePaused(let isPaused):
            container.settingsStore.updateClipboardSettings {
                $0.pausedUntil = isPaused ? .distantFuture : nil
            }
            return .success(isPaused
                ? L10n.string("actions.clipboard.paused", "Zwischenablage-Aufnahme pausiert.")
                : L10n.string("actions.clipboard.resumed", "Zwischenablage-Aufnahme fortgesetzt."))

        case .focusWindow(let itemID):
            return container.windowSwitcherStore.focusItem(withID: itemID)

        case .selectWindowTab(let groupID, let memberID):
            return performWindowTabSelection(groupID: groupID, memberID: memberID)
        case .selectRelativeWindowTab(let groupID, let offset):
            return performRelativeWindowTabSelection(groupID: groupID, offset: offset)

        case .runAutomation(let ruleID):
            return runAutomationAction(ruleID: ruleID)

        case .setAppVolume(let command):
            guard AppVolumeStore.shared?.apply(command) == true else {
                return .failure(L10n.string("appVolume.disabled", "Lautstärke pro App ist ausgeschaltet."))
            }
            return .success(command.summary)
        case .setAlwaysAwake(let isEnabled):
            container.alwaysAwakeStore.setEnabled(isEnabled)
            if let error = container.alwaysAwakeStore.lastError { return .failure(error) }
            return .success(isEnabled
                ? L10n.string("actions.alwaysAwake.started", "Mac wird wach gehalten.")
                : L10n.string("actions.alwaysAwake.stopped", "Wachhalten beendet."))

        case .runExtension(let extensionID, let commandID):
            let state = container.extensionPlatformStore.state(for: extensionID)
            guard state.isEnabled else {
                return .failure(L10n.string("actions.extension.disabled", "Diese Erweiterung ist deaktiviert."))
            }
            container.extensionPlatformStore.execute(
                extensionID: extensionID,
                commandID: commandID,
                source: .runtimeQA
            )
            return .success(L10n.string("actions.extension.started", "Erweiterungsaktion gestartet."))

        case .openClipboardCollection(let collectionID):
            guard container.clipboardLibraryStore.collections.contains(where: { $0.id == collectionID }) else {
                return .failure(L10n.string("actions.clipboard.collectionMissing", "Clipboard-Sammlung nicht gefunden."))
            }
            container.clipboardLibraryStore.select(.collection(collectionID))
            container.settingsWindowController.show(section: .clipboard)
            return .success(L10n.string("actions.clipboard.collectionOpened", "Clipboard-Sammlung geöffnet."))

        case .copyClipboardSnippet(let snippetID):
            guard let snippet = container.clipboardLibraryStore.snippets.first(where: { $0.id == snippetID }) else {
                return .failure(L10n.string("actions.clipboard.snippetMissing", "Snippet nicht gefunden."))
            }
            Task { @MainActor [weak libraryStore = container.clipboardLibraryStore] in
                await libraryStore?.copySnippet(snippet)
            }
            return .success(L10n.string("actions.clipboard.snippetStarted", "Snippet wird lokal vorbereitet."))

        case .showWindowSwitcher:
            container.windowSwitcherStore.begin()
            return .success(L10n.string("actions.windowSwitcher.opened", "Fensterwechsler geöffnet."))

        case .openSettings(let section):
            container.settingsWindowController.show(section: section)
            return .success(L10n.string("actions.settings.opened", "Einstellungen geöffnet."))

        case .openApplication(let path):
            let url = URL(fileURLWithPath: path).standardizedFileURL
            guard url.pathExtension.lowercased() == "app",
                  FileManager.default.fileExists(atPath: url.path),
                  NSWorkspace.shared.open(url) else {
                return .failure(L10n.string("actions.application.failed", "Die App konnte nicht geöffnet werden."))
            }
            return .success(L10n.string("actions.application.opened", "App geöffnet."))

        case .openFile(let path):
            let url = URL(fileURLWithPath: path).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path),
                  NSWorkspace.shared.open(url) else {
                return .failure(L10n.string("actions.file.failed", "Die Datei konnte nicht geöffnet werden."))
            }
            return .success(L10n.string("actions.file.opened", "Datei geöffnet."))

        case .performApplicationMenuCommand(let target):
            do {
                try ApplicationMenuCommandService().perform(target)
                return .success(L10n.string("actions.applicationMenu.performed", "Menübefehl ausgeführt."))
            } catch {
                return .failure((error as? LocalizedError)?.errorDescription
                    ?? L10n.string("actions.applicationMenu.failed", "Der Menübefehl konnte nicht ausgeführt werden."))
            }

        case .copyGeneratedText(let text, let title):
            Task { @MainActor in
                try? await ClipboardCopyCenter.shared.copyGeneratedText(text, title: title)
            }
            return .success(L10n.string("actions.copy.started", "Ergebnis wird kopiert."))
        }
    }
    private func runAutomationAction(ruleID: String) -> DisplayPilotActionResult {
        guard let rule = automationStore.rule(withID: ruleID), let context = automationContext() else {
            return .failure(L10n.string("actions.automation.notFound", "Automation nicht gefunden."))
        }
        let succeeded = automationStore.run(rules: [rule], context: context) { names in
            L10n.format("actions.automation.ran", "%@ ausgeführt.", names.joined(separator: ", "))
        }
        return succeeded
            ? .success(automationStore.lastMessage ?? rule.name)
            : .failure(automationStore.lastError ?? L10n.string("actions.automation.failed", "Automation ist fehlgeschlagen."))
    }

    private func presentationModeResultTitle(isActive: Bool) -> String {
        isActive
            ? L10n.string("actions.presentation.started", "Präsentationsmodus aktiviert.")
            : L10n.string("actions.presentation.stopped", "Präsentationsmodus beendet.")
    }
}
