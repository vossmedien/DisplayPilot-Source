import Foundation

extension DisplayPilotFeatureCatalog {
    static func activeResources(
        for descriptor: DisplayPilotFeatureDescriptor,
        runtimeState: DisplayPilotFeatureRuntimeDisplayState,
        observedResources: Set<DisplayPilotFeatureRuntimeResource>? = nil
    ) -> [DisplayPilotFeatureRuntimeResource] {
        if let observedResources { return observedResources.sorted { $0.rawValue < $1.rawValue } }
        // Declared capabilities do not establish current resource ownership.
        return []
    }

    static func permissionUsages(
        for kind: PermissionKind,
        settings: DisplayPilotSettings,
        context: DisplayPilotPermissionUsageContext = DisplayPilotPermissionUsageContext(),
        extensionDescriptors: [DisplayPilotExtensionDescriptor] = BuiltInExtensionCatalog.descriptors
    ) -> [DisplayPilotFeaturePermissionUsage] {
        var usages: [DisplayPilotFeaturePermissionUsage] = all(extensionDescriptors: extensionDescriptors)
            .filter {
                isEnabled($0, settings: settings) &&
                    hasActiveRuntimeConfiguration($0, settings: settings)
            }
            .flatMap { descriptor -> [DisplayPilotFeaturePermissionUsage] in
                descriptor.permissions.compactMap { use -> DisplayPilotFeaturePermissionUsage? in
                    guard use.kind == kind else { return nil }
                    let isScreenshotOverride = descriptor.activationTarget == .builtInExtension(.screenshotClipper)
                        && ScreenshotClipperConfiguration(
                            configuration: settings.extensions.state(for: .screenshotClipper).configuration
                        ).replacesSystemScreenshotShortcuts
                    if descriptor.activationTarget == .builtInExtension(.screenshotClipper),
                       kind == .inputMonitoring,
                       !isScreenshotOverride {
                        return nil
                    }
                    return DisplayPilotFeaturePermissionUsage(
                        featureID: descriptor.id,
                        featureTitle: descriptor.title,
                        scope: isScreenshotOverride && (kind == .accessibility || kind == .inputMonitoring)
                            ? .required
                            : use.scope
                    )
                }
            }

        func append(
            _ featureID: DisplayPilotFeatureID,
            titleKey: String,
            fallbackTitle: String,
            scope: DisplayPilotFeaturePermissionScope
        ) {
            guard !usages.contains(where: { $0.featureID == featureID && $0.scope == scope }) else { return }
            usages.append(DisplayPilotFeaturePermissionUsage(
                featureID: featureID,
                featureTitle: L10n.string(titleKey, fallbackTitle),
                scope: scope
            ))
        }

        let windowManagementEnabled = isEnabled(.windowManagement, settings: settings)
        let windowGesturesEnabled = windowManagementEnabled && (
            settings.windowManagement.isDragToEdgeSnapEnabled ||
                settings.windowManagement.isWindowActionClickEnabled ||
                settings.windowManagement.isWindowShakeEnabled
        )

        switch kind {
        case .accessibility:
            if isEnabled(.commandPalette, settings: settings) {
                append(
                    .commandPalette,
                    titleKey: "permission.feature.commandPaletteMenus",
                    fallbackTitle: "Command Palette: App-Menübefehle",
                    scope: .operationScoped
                )
            }
            if windowGesturesEnabled {
                append(
                    .windowManagement,
                    titleKey: "permission.feature.windowGestures",
                    fallbackTitle: "Fenstergesten und Snapping",
                    scope: .required
                )
            } else if windowManagementEnabled && settings.windowManagement.isSnapHUDEnabled {
                append(
                    .windowManagement,
                    titleKey: "permission.feature.windowSnapping",
                    fallbackTitle: "Fenster-Snapping",
                    scope: .operationScoped
                )
            }
            if isEnabled(.automation, settings: settings) &&
                settings.automation.rules.requiresAccessibilityForWindowFocus {
                append(
                    .windowFocusAutomation,
                    titleKey: "permission.feature.windowFocusAutomations",
                    fallbackTitle: "Fenster-Fokus-Automationen",
                    scope: .required
                )
            }

        case .inputMonitoring:
            if windowGesturesEnabled {
                append(
                    .windowManagement,
                    titleKey: "permission.feature.windowGestures",
                    fallbackTitle: "Fenstergesten und Snapping",
                    scope: .required
                )
            }
            if (isEnabled(.focusedBrightnessKeys, settings: settings) &&
                settings.followsFocusedDisplayForBrightnessKeys) ||
                (isEnabled(.focusedVolumeKeys, settings: settings) &&
                 settings.followsFocusedDisplayForVolumeKeys) ||
                (isEnabled(.adaptiveDisplay, settings: settings) && settings.adaptiveDisplay.syncsExternalDisplays) {
                append(
                    .focusedMediaKeys,
                    titleKey: "permission.feature.focusedMediaKeys",
                    fallbackTitle: "Cursorbezogene Helligkeits- und Lautstärketasten",
                    scope: .required
                )
            }

        case .loginItems:
            if context.launchAtLoginEnabled {
                append(
                    .launchAtLogin,
                    titleKey: "permission.feature.launchAtLogin",
                    fallbackTitle: "Beim Login starten",
                    scope: .required
                )
            }

        case .localNetwork:
            if isEnabled(.localNetworkControl, settings: settings) &&
                !settings.input.lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                append(
                    .localNetworkControl,
                    titleKey: "permission.feature.lgNetworkControl",
                    fallbackTitle: "LG- und Netzwerksteuerung",
                    scope: .required
                )
            }

        case .screenRecording, .microphone, .camera, .speechRecognition:
            break
        }

        return usages.sorted {
            let comparison = $0.featureTitle.localizedStandardCompare($1.featureTitle)
            return comparison == .orderedSame
                ? $0.scope.rawValue < $1.scope.rawValue
                : comparison == .orderedAscending
        }
    }

}
