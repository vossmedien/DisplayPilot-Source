import Foundation

extension DisplayPilotFeatureCatalog {
    static let windowTabGroupsDescriptor = DisplayPilotFeatureDescriptor(
        id: .windowTabGroups,
        titleKey: "feature.core.windowTabGroups.title",
        fallbackTitle: "Fenster-Tabs",
        summaryKey: "feature.core.windowTabGroups.summary",
        fallbackSummary: "App-Fenster per HUD oder Titelleisten-Drag zu positionierten Stapeln bündeln und als Tabs wechseln.",
        systemImage: "rectangle.stack",
        category: .windows,
        energyProfile: .eventDriven,
        resources: [.accessibilityObserver, .eventTap],
        permissions: [
            DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .required),
            DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .optional)
        ],
        activationTarget: .windowTabGroups,
        settingsSection: .windows,
        dependencies: [.windowManagement],
        minimumTier: .pro
    )

    static let windowFeatureDescriptors: [DisplayPilotFeatureDescriptor] = [
        windowTabGroupsDescriptor,
        DisplayPilotFeatureDescriptor(
            id: .windowSnapHUD,
            titleKey: "feature.core.windowSnapHUD.title",
            fallbackTitle: "Snap-HUD",
            summaryKey: "feature.core.windowSnapHUD.summary",
            fallbackSummary: "Fensterlayouts bewusst per Shortcut öffnen und auf das fokussierte Fenster anwenden.",
            systemImage: "rectangle.grid.2x2",
            category: .windows,
            energyProfile: .eventDriven,
            resources: [.globalHotKey],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .operationScoped)
            ],
            activationTarget: .windowSnapHUD,
            settingsSection: .windows,
            dependencies: [.windowManagement],
            shortcutIDs: ["window.snap-hud"]
        ),
        DisplayPilotFeatureDescriptor(
            id: .windowDragSnap,
            titleKey: "feature.core.windowDragSnap.title",
            fallbackTitle: "Ziehen zum Einrasten",
            summaryKey: "feature.core.windowDragSnap.summary",
            fallbackSummary: "Fenster beim Ziehen an Bildschirmkanten positionieren und Zonen sichtbar machen.",
            systemImage: "arrow.up.left.and.arrow.down.right",
            category: .windows,
            energyProfile: .eventDriven,
            resources: [.accessibilityObserver, .eventTap],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .required),
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .required)
            ],
            activationTarget: .windowDragSnap,
            settingsSection: .windows,
            dependencies: [.windowManagement],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .windowTitleBarActions,
            titleKey: "feature.core.windowTitleBarActions.title",
            fallbackTitle: "Titelleisten-Aktionen",
            summaryKey: "feature.core.windowTitleBarActions.summary",
            fallbackSummary: "Das separate Snap-HUD per konfigurierbarem Modifier-Klick in einer Fenstertitelleiste öffnen.",
            systemImage: "cursorarrow.click.2",
            category: .windows,
            energyProfile: .eventDriven,
            resources: [.eventTap, .accessibilityObserver],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .required),
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .required)
            ],
            activationTarget: .windowTitleBarActions,
            settingsSection: .windows,
            dependencies: [.windowManagement],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .windowShake,
            titleKey: "feature.core.windowShake.title",
            fallbackTitle: "Schüttel-HUD",
            summaryKey: "feature.core.windowShake.summary",
            fallbackSummary: "Beim bewussten Schütteln eines Fensters das interaktive Snap-HUD einblenden.",
            systemImage: "waveform.path",
            category: .windows,
            energyProfile: .eventDriven,
            resources: [.eventTap, .accessibilityObserver],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .required),
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .required)
            ],
            activationTarget: .windowShake,
            settingsSection: .windows,
            dependencies: [.windowManagement],
            minimumTier: .pro
        )
    ]

}
