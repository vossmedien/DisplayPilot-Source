import AppKit
import Foundation

extension AppDelegate {
    func configureActionRuntime() {
        ProjectWorkflowCoordinator.shared.configure(profileStore: workspaceProfileStore, clipboardStore: container.clipboardLibraryStore) { [weak self] in
            self?.allowsSessionSensitiveActions == true && self?.isFeatureEnabled(.workspaces) == true
        }
        ImageReferenceCoordinator.shared.configure { [weak self] in
            self?.allowsImageWorkflows == true
        }
        container.workspaceAutopilotStore.setFeatureAccessProvider { [weak self] id in
            self?.allowsSessionSensitiveActions == true && self?.isFeatureEnabled(id) == true
        }
        container.workspaceAutopilotStore.setFeatureMutationAccessProvider { [weak self] id in
            self?.allowsSessionSensitiveActions == true
                && self?.canMutateFeatureConfiguration(id) == true
        }
        container.workspaceAutopilotStore.setFeatureRecoveryAccessProvider { [weak self] id in
            guard let self,
                  allowsSessionSensitiveActions,
                  container.commercialStateStore.allowsApplicationRuntime,
                  container.commercialStateStore.allowsProductActions
            else { return false }
            return DisplayPilotFeatureCatalog.hasProductAccess(id) { descriptor in
                self.container.commercialStateStore.featureAccessState(for: descriptor).isAllowed
            }
        }
        DisplayPilotActionRuntime.shared.install(
            executor: { [weak self] request in
                self?.performAction(request)
                    ?? .failure(L10n.string("actions.runtime.unavailable", "DisplayPilot ist noch nicht bereit."))
            },
            asyncExecutor: { [weak self] request in
                guard let self else {
                    return .failure(L10n.string(
                        "actions.runtime.unavailable",
                        "DisplayPilot ist noch nicht bereit."
                    ))
                }
                return await self.performActionAwaitingCompletion(request)
            },
            entityProvider: { [weak self] in
                guard self?.allowsSessionSensitiveActions == true else { return [] }
                return self?.actionEntities() ?? []
            },
            availabilityProvider: { [weak self] request in
                self?.commandAvailability(for: request) ?? .unavailable(L10n.string(
                    "actions.runtime.unavailable",
                    "DisplayPilot ist noch nicht bereit."
                ))
            }
        )
    }

    var allowsImageWorkflows: Bool {
        guard allowsSessionSensitiveActions, container.commercialStateStore.allowsApplicationRuntime else { return false }
        let privacy = container.privacyGuardStore.settings
        return !privacy.isEnabled || !privacy.presentation.isActive()
            || (!privacy.presentation.suppressesCaptureOverlays && !privacy.presentation.hidesClipboardContent)
    }

    func commandAvailability(
        for request: DisplayPilotActionRequest
    ) -> DisplayPilotCommandAvailability {
        if case .openSettings = request { return .available }
        guard allowsSessionSensitiveActions else {
            return .unavailable(sessionSecurityActionFailure.message)
        }
        guard container.commercialStateStore.allows(commercialCapability(for: request)) else {
            return .unavailable(commercialAccessFailure.message)
        }
        if let descriptor = featureDescriptor(for: request) {
            let availability = featureAvailability(for: descriptor)
            guard availability.isExecutable else { return availability }
        }

        switch request {
        case .setPresentationMode, .togglePresentationMode:
            return featureAvailability(
                isEnabled: container.settingsStore.settings.privacyGuard.isEnabled,
                title: L10n.string("feature.core.privacyGuard.title", "Präsentationsschutz")
            )
        case .showWindowSwitcher:
            guard container.settingsStore.settings.windowSwitcher.isEnabled else {
                return featureAvailability(
                    isEnabled: false,
                    title: L10n.string("feature.core.windowSwitcher.title", "Fensterwechsel")
                )
            }
            return requiredPermissionAvailability([.accessibility, .inputMonitoring])
        case .snapFocusedWindow, .focusWindow, .restoreWindowLayout:
            return requiredPermissionAvailability([.accessibility])
        case .selectWindowTab(let groupID, let memberID):
            return windowTabAvailability(groupID: groupID, memberID: memberID)
        case .selectRelativeWindowTab(let groupID, _):
            return windowTabAvailability(groupID: groupID)
        case .showClipboardShelf, .showSmartPaste, .showCleanURL,
             .setClipboardCapturePaused, .openClipboardCollection, .copyClipboardSnippet:
            return featureAvailability(
                isEnabled: container.settingsStore.settings.clipboard.isEnabled,
                title: L10n.string("feature.core.clipboard.title", "Zwischenablage")
            )
        case .showQuickPanel:
            return featureAvailability(
                isEnabled: container.settingsStore.settings.commandPalette.isQuickPanelEnabled,
                title: L10n.string("quickPanel.title", "Quick Panel")
            )
        case .runExtension(let extensionID, _):
            guard let descriptor = BuiltInExtensionCatalog.descriptor(id: extensionID) else {
                return .unavailable(L10n.string(
                    "actions.extension.unavailable",
                    "Dieses lokale Werkzeug ist nicht verfügbar."
                ))
            }
            guard container.settingsStore.settings.extensions.state(for: extensionID).isEnabled else {
                return featureAvailability(isEnabled: false, title: descriptor.title)
            }
            return requiredPermissionAvailability(descriptor.requiredPermissions)
        default:
            return .available
        }
    }

    func performActionAwaitingCompletion(
        _ request: DisplayPilotActionRequest
    ) async -> DisplayPilotActionResult {
        if case .openSettings = request {
            return performAction(request)
        }
        guard allowsSessionSensitiveActions else { return sessionSecurityActionFailure }
        guard requireCommercialProductAccess(commercialCapability(for: request)) else {
            return commercialAccessFailure
        }
        let availability = commandAvailability(for: request)
        guard availability.isExecutable else {
            return .failure(availability.message ?? L10n.string(
                "actions.feature.unavailable",
                "Diese Funktion ist derzeit nicht verfügbar."
            ))
        }

        if case .snapFocusedWindow(let action) = request {
            let success = await windowLayoutStore.snapFocusedWindowAwaitingCompletion(action)
            guard success else {
                return .failure(windowLayoutStore.lastError ?? WindowRecoveryError.geometryNotApplied.localizedDescription)
            }
            return .success(windowLayoutStore.lastMessage ?? action.title)
        }
        if case .applyDisplayPreset(let presetID) = request {
            guard let preset = DisplayPreset.preset(withID: presetID), let store else {
                return .failure(L10n.string("actions.display.notFound", "Display-Preset nicht gefunden."))
            }
            return await store.applyAwaitingCompletion(preset)
        }

        if case .applyWorkspace(let profileID) = request {
            guard let profile = workspaceProfileStore.profile(withID: profileID) else {
                return .failure(L10n.string("actions.workspace.notFound", "Workspace nicht gefunden."))
            }
            return await container.workspaceAutopilotStore.applyAwaitingCompletion(profile)
        }

        if case .runAutomation(let ruleID) = request {
            return await runAutomationActionAwaitingCompletion(ruleID: ruleID)
        }

        if case .copyGeneratedText(let text, let title) = request {
            do {
                try await ClipboardCopyCenter.shared.copyGeneratedText(text, title: title)
                try Task.checkCancellation()
                guard allowsSessionSensitiveActions else { return sessionSecurityActionFailure }
                return .success(L10n.string("image.reference.copied", "Kopiert"))
            } catch {
                return .failure(L10n.string("image.text.copyFailed", "Der Text konnte nicht kopiert werden."))
            }
        }
        guard case .runExtension(let extensionID, let commandID) = request else {
            return performAction(request)
        }
        let extensionStore = container.extensionPlatformStore
        await extensionStore.start(reservedShortcuts: extensionReservedShortcuts())
        let state = extensionStore.state(for: extensionID)
        guard state.isEnabled else {
            return .failure(L10n.string("actions.extension.disabled", "Diese Erweiterung ist deaktiviert."))
        }
        do {
            _ = try await extensionStore.executeAndWait(
                extensionID: extensionID,
                commandID: commandID,
                source: .runtimeQA
            )
            return .success(L10n.string(
                "actions.extension.completed",
                "Erweiterungsaktion abgeschlossen."
            ))
        } catch DisplayPilotExtensionError.cancelled {
            return .failure(L10n.string("actions.extension.cancelled", "Erweiterungsaktion abgebrochen."))
        } catch ScreenSelectionError.cancelled {
            return .failure(L10n.string("actions.extension.cancelled", "Erweiterungsaktion abgebrochen."))
        } catch {
            extensionStore.present(error: error, operation: commandID.rawValue)
            return .failure(PrivacyRedactor.redactSensitiveText(error.localizedDescription))
        }
    }
}
