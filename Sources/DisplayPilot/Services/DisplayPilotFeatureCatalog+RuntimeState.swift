import Foundation
extension DisplayPilotFeatureCatalog {
    static func coreDescriptor(id: DisplayPilotFeatureID) -> DisplayPilotFeatureDescriptor? {
        coreDescriptors.first { $0.id == id }
    }

    static func isEnabled(_ id: DisplayPilotFeatureID, settings: DisplayPilotSettings) -> Bool {
        guard let descriptor = coreDescriptor(id: id) else { return false }
        return isEnabled(descriptor, settings: settings)
    }

    static func all(extensionDescriptors: [DisplayPilotExtensionDescriptor]) -> [DisplayPilotFeatureDescriptor] {
        coreDescriptors + extensionDescriptors.map(featureDescriptor)
    }

    static func featureDescriptor(
        for descriptor: DisplayPilotExtensionDescriptor
    ) -> DisplayPilotFeatureDescriptor {
        DisplayPilotFeatureDescriptor(
            id: .extensionFeature(descriptor.id),
            titleKey: descriptor.titleKey,
            fallbackTitle: descriptor.fallbackTitle,
            summaryKey: descriptor.summaryKey,
            fallbackSummary: descriptor.fallbackSummary,
            systemImage: descriptor.systemImage,
            category: category(for: descriptor.category),
            energyProfile: energyProfile(for: descriptor.id),
            resources: resources(for: descriptor),
            permissions: permissionUses(for: descriptor),
            activationTarget: .builtInExtension(descriptor.id),
            settingsSection: .extensions,
            shortcutIDs: descriptor.commands.map { "extension:\(descriptor.id.rawValue):\($0.id.rawValue)" },
            minimumTier: descriptor.id == .screenRecorder ? .free : .pro
        )
    }

    static func isConfiguredEnabled(
        _ descriptor: DisplayPilotFeatureDescriptor,
        settings: DisplayPilotSettings
    ) -> Bool {
        switch descriptor.activationTarget {
        case .persistentOverride(let defaultEnabled):
            settings.featureOverridesByID[descriptor.id.rawValue] ?? defaultEnabled
        case .extendedResolutions: settings.showsExtendedResolutions
        case .clipboard: settings.clipboard.isEnabled
        case .clipboardShelf: settings.clipboard.isShelfEnabled
        case .clipboardOCR: settings.clipboard.isOCREnabled
        case .clipboardTextExpansion: settings.clipboard.isTextExpansionEnabled
        case .clipboardCategorization: settings.clipboard.isOnDeviceCategorizationEnabled
        case .clipboardMCP: settings.clipboard.isMCPEnabled
        case .clipboardSmartPaste: settings.clipboard.smartPaste.isEnabled
        case .adaptiveDisplay: settings.adaptiveDisplay.isEnabled
        case .windowSnapHUD: settings.windowManagement.isSnapHUDEnabled
        case .windowDragSnap: settings.windowManagement.isDragToEdgeSnapEnabled
        case .windowTitleBarActions: settings.windowManagement.isWindowActionClickEnabled
        case .windowShake: settings.windowManagement.isWindowShakeEnabled
        case .windowTabGroups: settings.windowManagement.isWindowTabGroupsEnabled
        case .windowSwitcher: settings.windowSwitcher.isEnabled
        case .privacyGuard: settings.privacyGuard.isEnabled
        case .builtInExtension(let extensionID): settings.extensions.state(for: extensionID).isEnabled
        }
    }

    static func isEnabled(_ descriptor: DisplayPilotFeatureDescriptor, settings: DisplayPilotSettings) -> Bool {
        isEnabled(descriptor, settings: settings, visited: [])
    }

    static func unmetDependencies(
        for descriptor: DisplayPilotFeatureDescriptor,
        settings: DisplayPilotSettings
    ) -> [DisplayPilotFeatureDescriptor] {
        descriptor.dependencies.compactMap { dependencyID in
            guard let dependency = coreDescriptors.first(where: { $0.id == dependencyID }),
                  !isEnabled(dependency, settings: settings)
            else { return nil }
            return dependency
        }
    }

    /// Returns every dependency that must be activated before `descriptor`,
    /// ordered from the deepest prerequisite to the direct dependency. The
    /// order lets the toolbox preflight the complete commercial chain before
    /// mutating any persisted setting and then apply it deterministically.
    static func dependencyActivationOrder(
        for descriptor: DisplayPilotFeatureDescriptor,
        settings: DisplayPilotSettings
    ) -> [DisplayPilotFeatureDescriptor] {
        var visited: Set<DisplayPilotFeatureID> = []
        var result: [DisplayPilotFeatureDescriptor] = []

        func visit(_ dependencyID: DisplayPilotFeatureID) {
            guard visited.insert(dependencyID).inserted,
                  let dependency = coreDescriptor(id: dependencyID)
            else { return }

            dependency.dependencies.forEach(visit)
            if !isEnabled(dependency, settings: settings) {
                result.append(dependency)
            }
        }

        descriptor.dependencies.forEach(visit)
        return result
    }

    private static func isEnabled(
        _ descriptor: DisplayPilotFeatureDescriptor,
        settings: DisplayPilotSettings,
        visited: Set<DisplayPilotFeatureID>
    ) -> Bool {
        guard isConfiguredEnabled(descriptor, settings: settings),
              meetsOperationalRequirement(descriptor, settings: settings),
              !visited.contains(descriptor.id)
        else { return false }
        if descriptor.activationTarget == .clipboard,
           !settings.clipboard.canAccessHistory {
            return false
        }
        var nextVisited = visited
        nextVisited.insert(descriptor.id)
        return descriptor.dependencies.allSatisfy { dependencyID in
            guard let dependency = coreDescriptors.first(where: { $0.id == dependencyID }) else { return false }
            return isEnabled(dependency, settings: settings, visited: nextVisited)
        }
    }

    static func meetsOperationalRequirement(
        _ descriptor: DisplayPilotFeatureDescriptor,
        settings: DisplayPilotSettings
    ) -> Bool {
        switch descriptor.operationalRequirement {
        case .none:
            true
        case .clipboardSyncProvider:
            settings.clipboard.syncProvider.isEnabled
        case .clipboardCustomScriptConsent:
            settings.clipboard.isCustomScriptExecutionEnabled
        }
    }

    /// A feature can remain available in the toolbox while its own behavior is
    /// configured off. This keeps the module bit independent from settings that
    /// workspaces, automations and the dedicated settings screens may change.
    static func hasActiveRuntimeConfiguration(
        _ descriptor: DisplayPilotFeatureDescriptor,
        settings: DisplayPilotSettings
    ) -> Bool {
        switch descriptor.id {
        case .focusedBrightnessKeys:
            settings.followsFocusedDisplayForBrightnessKeys
        case .focusedVolumeKeys:
            settings.followsFocusedDisplayForVolumeKeys
        case .menuBarControl:
            settings.menuBarControl.isEnabled
        case .quickPanel:
            settings.commandPalette.isQuickPanelEnabled
        default:
            true
        }
    }

    @MainActor
    static func setEnabled(
        _ enabled: Bool,
        descriptor: DisplayPilotFeatureDescriptor,
        settingsStore: DisplayPilotSettingsStore
    ) -> Bool {
        var updated = settingsStore.settings
        guard setConfiguredEnabled(enabled, descriptor: descriptor, settings: &updated) else { return false }
        updated = updated.normalized(localDevice: settingsStore.localDevice)
        settingsStore.mutateSettings { $0 = updated }
        settingsStore.persist()
        return true
    }

}
