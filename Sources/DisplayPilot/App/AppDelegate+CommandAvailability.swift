import Foundation

extension AppDelegate {
    func featureDescriptor(
        for request: DisplayPilotActionRequest
    ) -> DisplayPilotFeatureDescriptor? {
        let featureID: DisplayPilotFeatureID?
        switch request {
        case .setPresentationMode, .togglePresentationMode:
            featureID = .privacyGuard
        case .applyWorkspace, .undoWorkspace:
            featureID = .workspaceAutopilot
        case .showProjectWorkflow:
            featureID = .workspaces
        case .applyDisplayPreset:
            featureID = .displayControl
        case .switchInput:
            featureID = .inputProfiles
        case .restoreWindowLayout:
            featureID = .windowLayouts
        case .snapFocusedWindow:
            featureID = .windowManagement
        case .showClipboardShelf:
            featureID = .clipboardShelf
        case .showSmartPaste:
            featureID = .clipboardSmartPaste
        case .showCleanURL:
            featureID = .clipboardCleanURL
        case .showQuickPanel:
            featureID = .quickPanel
        case .setClipboardCapturePaused, .openClipboardCollection, .copyClipboardSnippet:
            featureID = .clipboardHistory
        case .focusWindow, .showWindowSwitcher:
            featureID = .windowSwitcher
        case .selectWindowTab, .selectRelativeWindowTab:
            featureID = .windowTabGroups
        case .runAutomation:
            featureID = .automation
        case .setAlwaysAwake:
            featureID = .alwaysAwake
        case .setAppVolume:
            featureID = .appVolume
        case .runExtension(let extensionID, _):
            guard let descriptor = BuiltInExtensionCatalog.descriptor(id: extensionID) else { return nil }
            return DisplayPilotFeatureCatalog.featureDescriptor(for: descriptor)
        case .openSettings, .openApplication, .openFile,
             .performApplicationMenuCommand, .copyGeneratedText, .showProjectAssets:
            featureID = nil
        }
        return featureID.flatMap(DisplayPilotFeatureCatalog.coreDescriptor(id:))
    }

    func featureAvailability(
        for descriptor: DisplayPilotFeatureDescriptor
    ) -> DisplayPilotCommandAvailability {
        switch container.commercialStateStore.featureAccessState(for: descriptor) {
        case .included:
            break
        case .requiresTier(let tier):
            return .unavailable(L10n.format(
                "feature.access.locked",
                "Konfiguration bleibt erhalten; %@-Zugriff ist für die Laufzeit erforderlich.",
                tier.title
            ))
        }
        return featureAvailability(
            isEnabled: DisplayPilotFeatureCatalog.isEnabled(
                descriptor,
                settings: container.settingsStore.settings
            ),
            title: descriptor.title
        )
    }

    func featureAvailability(
        isEnabled: Bool,
        title: String
    ) -> DisplayPilotCommandAvailability {
        isEnabled ? .available : .unavailable(L10n.format(
            "commandPalette.availability.featureDisabled",
            "%@ ist im Funktionsbaukasten deaktiviert.",
            title
        ))
    }

    func requiredPermissionAvailability(
        _ permissions: some Sequence<PermissionKind>
    ) -> DisplayPilotCommandAvailability {
        let missing = permissions.filter { kind in
            container.permissionStore.items.first(where: { $0.kind == kind })?.state != .granted
        }
        guard !missing.isEmpty else { return .available }
        return .unavailable(L10n.format(
            "commandPalette.availability.permissionsMissing",
            "Fehlende Freigabe: %@.",
            missing.map(\.title).joined(separator: ", ")
        ))
    }
}
