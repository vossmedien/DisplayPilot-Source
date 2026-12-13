import Foundation

extension DisplayPilotFeatureCatalog {
    static let systemFeatureDescriptors: [DisplayPilotFeatureDescriptor] = [
        DisplayPilotFeatureDescriptor(
            id: .alwaysAwake,
            titleKey: "feature.core.alwaysAwake.title",
            fallbackTitle: "Mac wach halten",
            summaryKey: "feature.core.alwaysAwake.summary",
            fallbackSummary: "Halte deinen Mac für die gewählte Dauer wach.",
            systemImage: "cup.and.heat.waves",
            category: .displays,
            energyProfile: .eventDriven,
            resources: [.powerAssertion],
            permissions: [],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .general
        ),
        DisplayPilotFeatureDescriptor(
            id: .focusedBrightnessKeys,
            titleKey: "feature.core.focusedBrightnessKeys.title",
            fallbackTitle: "Helligkeit am fokussierten Display",
            summaryKey: "feature.core.focusedBrightnessKeys.summary",
            fallbackSummary: "Helligkeitstasten an das Display unter dem aktiven Fenster leiten.",
            systemImage: "sun.max",
            category: .system,
            energyProfile: .eventDriven,
            resources: [.eventTap],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .required)
            ],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .displays,
            dependencies: [.displayControl],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .focusedVolumeKeys,
            titleKey: "feature.core.focusedVolumeKeys.title",
            fallbackTitle: "Lautstärke am fokussierten Display",
            summaryKey: "feature.core.focusedVolumeKeys.summary",
            fallbackSummary: "Lautstärketasten an den Audioausgang des fokussierten Displays leiten.",
            systemImage: "speaker.wave.2",
            category: .displays,
            energyProfile: .eventDriven,
            resources: [.eventTap],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .required)
            ],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .displays,
            dependencies: [.displayControl],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .appVolume,
            titleKey: "feature.core.appVolume.title",
            fallbackTitle: "Lautstärke pro App",
            summaryKey: "feature.core.appVolume.summary",
            fallbackSummary: "Einzelne Apps lauter, leiser oder stumm stellen; die Einstellung gilt beim nächsten Start wieder.",
            systemImage: "slider.vertical.3",
            category: .system,
            energyProfile: .eventDriven,
            resources: [.systemEventObservation, .audioCapture],
            permissions: [],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .audio
        ),
        DisplayPilotFeatureDescriptor(
            id: .multiOutputAudio,
            titleKey: "feature.core.multiOutputAudio.title",
            fallbackTitle: "Gemeinsame Wiedergabe",
            summaryKey: "feature.core.multiOutputAudio.summary",
            fallbackSummary: "Ton gleichzeitig und zeitlich abgeglichen über mehrere Ausgabegeräte abspielen.",
            systemImage: "hifispeaker.2",
            category: .system,
            energyProfile: .onDemand,
            resources: [.audioCapture],
            permissions: [],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .audio
        )
    ]

    static func category(
        for extensionCategory: DisplayPilotExtensionCategory
    ) -> DisplayPilotFeatureCategory {
        switch extensionCategory {
        case .capture: .capture
        case .clipboard: .clipboard
        case .colorAndDesign: .design
        case .windows: .windows
        case .system, .development: .system
        }
    }

    static func energyProfile(for extensionID: DisplayPilotExtensionID) -> DisplayPilotFeatureEnergyProfile {
        switch extensionID {
        case .finderCutPaste: .eventDriven
        case .screenRecorder: .captureOrExport
        default: .onDemand
        }
    }

    static func resources(
        for descriptor: DisplayPilotExtensionDescriptor
    ) -> Set<DisplayPilotFeatureRuntimeResource> {
        var result: Set<DisplayPilotFeatureRuntimeResource> = []
        let capabilities = descriptor.capabilities
        if capabilities.contains(.globalHotKey) { result.insert(.globalHotKey) }
        if capabilities.contains(.keyboardEventInterception) || capabilities.contains(.inputEventMetadata) {
            result.insert(.eventTap)
        }
        if capabilities.contains(.screenCapture) { result.insert(.screenCapture) }
        if capabilities.contains(.audioCapture) { result.insert(.audioCapture) }
        if capabilities.contains(.cameraCapture) { result.insert(.cameraCapture) }
        if capabilities.contains(.network) { result.insert(.networkConnection) }
        if descriptor.id == .screenRecorder { result.insert(.backgroundJob) }
        return result
    }

    static func permissionUses(
        for descriptor: DisplayPilotExtensionDescriptor
    ) -> Set<DisplayPilotFeaturePermissionUse> {
        var result = Set(descriptor.requiredPermissions.map {
            DisplayPilotFeaturePermissionUse(kind: $0, scope: .required)
        })
        if descriptor.id == .screenRecorder {
            result.formUnion([
                DisplayPilotFeaturePermissionUse(kind: .screenRecording, scope: .operationScoped),
                DisplayPilotFeaturePermissionUse(kind: .microphone, scope: .operationScoped),
                DisplayPilotFeaturePermissionUse(kind: .camera, scope: .operationScoped),
                DisplayPilotFeaturePermissionUse(kind: .speechRecognition, scope: .optional),
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .optional),
                DisplayPilotFeaturePermissionUse(kind: .localNetwork, scope: .operationScoped)
            ])
        }
        if descriptor.id == .screenshotClipper {
            result.formUnion([
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .operationScoped),
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .operationScoped)
            ])
        }
        return result
    }
}
