import Combine
import Foundation

@MainActor
extension ExtensionPlatformStore {
    func makeContext(
        descriptor: DisplayPilotExtensionDescriptor,
        dataStore: any ExtensionDataStoring
    ) -> DisplayPilotExtensionContext {
        let clipboard = ExtensionClipboardIngestionService(
            extensionID: descriptor.id,
            extensionName: descriptor.title,
            localDevice: settingsStore.localDevice,
            settingsStore: settingsStore,
            repositoryProvider: repositoryProvider,
            featureRuntimeAccessProvider: clipboardFeatureRuntimeAccessProvider
        ) { [weak repositoryProvider] in
            guard repositoryProvider != nil else { return }
            NotificationCenter.default.post(name: .displayPilotExtensionClipboardChanged, object: nil)
        }
        let settingsStore = settingsStore
        return DisplayPilotExtensionContext(
            extensionID: descriptor.id,
            capabilities: descriptor.capabilities,
            dataStore: dataStore,
            permissionResolver: SystemExtensionPermissionResolver(checker: permissionChecker),
            clipboard: clipboard,
            overlayPresenter: TransientExtensionOverlayPresenter(coordinator: overlayCoordinator),
            screenCapture: screenCaptureService,
            configuration: {
                await MainActor.run {
                    settingsStore.settings.extensions.state(for: descriptor.id).configuration
                }
            }
        )
    }

    func configureHotKeys(reservedShortcuts: Set<AppHotKey>) {
        guard !pausesAppShortcuts, isStarted, wantsToRun, !isStopping, !isSessionSecuritySuspended else {
            unregisterHotKeys()
            return
        }
        let eligibleCommands = Set<ExtensionShortcutCommand>(descriptors.flatMap { descriptor in
            descriptor.commands.compactMap { command -> ExtensionShortcutCommand? in
                let capability = ExtensionProductAccessPolicy.capability(
                    extensionID: descriptor.id,
                    commandID: command.id
                )
                guard productAccessProvider(capability), featureAccessProvider(descriptor) else { return nil }
                return ExtensionShortcutCommand(
                    extensionID: descriptor.id,
                    commandID: command.id
                )
            }
        })
        let plan = ExtensionShortcutPlanner.plan(
            descriptors: descriptors,
            settings: settingsStore.settings.extensions,
            runtimeStates: runtimeStates,
            reservedShortcuts: reservedShortcuts,
            eligibleCommands: eligibleCommands
        )
        let signature = hotKeySignature(for: plan)
        guard signature != hotKeyConfigurationSignature else { return }
        unregisterHotKeys()
        var conflicts = plan.conflicts
        var identifier: UInt32 = 2_500

        for registration in plan.registrations {
            let service = HotKeyService(
                descriptor: .init(shortcut: registration.shortcut, identifier: identifier)
            ) { [weak self] in
                Task { @MainActor in
                    self?.execute(
                        extensionID: registration.extensionID,
                        commandID: registration.commandID,
                        source: .hotKey
                    )
                }
            }
            identifier += 1
            do {
                try service.register()
                hotKeyServices.append(service)
            } catch {
                conflicts.append(ExtensionShortcutConflict(
                    extensionID: registration.extensionID,
                    commandID: registration.commandID,
                    shortcut: registration.shortcut,
                    conflictingOwner: "macOS"
                ))
            }
        }
        hotKeyConfigurationSignature = signature
        replaceShortcutConflicts(conflicts)
    }

    func unregisterHotKeys() {
        hotKeyServices.forEach { $0.unregister() }
        hotKeyServices.removeAll()
        hotKeyConfigurationSignature = nil
    }

    private func hotKeySignature(for plan: ExtensionShortcutPlan) -> String {
        let registrations = plan.registrations.map {
            "r:\($0.extensionID.rawValue):\($0.commandID.rawValue):\($0.shortcut.keyCode):\($0.shortcut.modifiers)"
        }
        let conflicts = plan.conflicts.map {
            "c:\($0.extensionID.rawValue):\($0.commandID.rawValue):\($0.shortcut.keyCode):\($0.shortcut.modifiers):\($0.conflictingOwner)"
        }
        return (registrations + conflicts).sorted().joined(separator: "|")
    }

    func registerOverlayCancellation() {
        overlayCoordinator.register(.extension(.colorSampler)) { [weak colorSessionController] in
            colorSessionController?.cancel()
        }
        overlayCoordinator.register(.extension(.screenTextCapture)) { [weak textSessionController] in
            textSessionController?.cancel()
        }
        overlayCoordinator.register(.extension(.screenshotClipper)) { [weak screenshotSessionController] in
            screenshotSessionController?.cancel()
        }
    }

    func installSettingsObserver() {
        observedEnabledExtensionIDs = enabledExtensionIDs(in: settingsStore.settings.extensions)
        settingsCancellable = settingsStore.$settings
            .map(\.extensions)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] settings in
                self?.scheduleSettingsReconcile(settings)
            }
    }

    func descriptor(_ id: DisplayPilotExtensionID) throws -> DisplayPilotExtensionDescriptor {
        guard let descriptor = BuiltInExtensionCatalog.descriptor(id: id) else {
            throw DisplayPilotExtensionError.unavailable(id)
        }
        return descriptor
    }

    func present(error: Error, operation: String) {
        let redacted = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        replacePresentedError(ExtensionPlatformPresentedError(operation: operation, message: redacted))
        DisplayPilotLog.app.error(
            "Extension operation \(operation, privacy: .public) failed: \(redacted, privacy: .public)"
        )
    }
}
