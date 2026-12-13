import Foundation

enum DisplayPilotFeatureCatalog {
    static let coreDescriptors: [DisplayPilotFeatureDescriptor] = platformFeatureDescriptors + [
        DisplayPilotFeatureDescriptor(
            id: .adaptiveDisplay,
            titleKey: "feature.core.adaptiveDisplay.title",
            fallbackTitle: "Adaptive Displays",
            summaryKey: "feature.core.adaptiveDisplay.summary",
            fallbackSummary: "Externe Displays lokal nach Referenzdisplay, Zeitplan oder Kontext anpassen.",
            systemImage: "sun.max",
            category: .displays,
            energyProfile: .periodic,
            resources: [.timerOrPolling],
            permissions: [],
            activationTarget: .adaptiveDisplay,
            settingsSection: .displays,
            dependencies: [.displayControl],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardHistory,
            titleKey: "feature.core.clipboard.title",
            fallbackTitle: "Zwischenablage",
            summaryKey: "feature.core.clipboard.summary",
            fallbackSummary: "Verlauf, Shelf, Snippets, Smart Paste und geschützte Inhalte.",
            systemImage: "list.clipboard",
            category: .clipboard,
            energyProfile: .periodic,
            resources: [.timerOrPolling],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .operationScoped)
            ],
            activationTarget: .clipboard,
            settingsSection: .clipboard,
            shortcutIDs: ["clipboard.shelf"]
        ),
        DisplayPilotFeatureDescriptor(
            id: .windowSwitcher,
            titleKey: "feature.core.windowSwitcher.title",
            fallbackTitle: "Fensterwechsel",
            summaryKey: "feature.core.windowSwitcher.summary",
            fallbackSummary: "Fenster suchen, als Vorschau sehen und sicher fokussieren.",
            systemImage: "rectangle.stack",
            category: .windows,
            energyProfile: .eventDriven,
            resources: [.globalHotKey, .accessibilityObserver, .screenCapture],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .required),
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .required),
                DisplayPilotFeaturePermissionUse(kind: .screenRecording, scope: .optional)
            ],
            activationTarget: .windowSwitcher,
            settingsSection: .windowSwitcher,
            shortcutIDs: ["window-switcher.primary"]
        ),
        DisplayPilotFeatureDescriptor(
            id: .menuBarControl,
            titleKey: "feature.core.menuBar.title",
            fallbackTitle: "Menüleistensteuerung",
            summaryKey: "feature.core.menuBar.summary",
            fallbackSummary: "Statussymbole gruppieren, ausblenden und pro Display organisieren.",
            systemImage: "menubar.rectangle",
            category: .system,
            energyProfile: .eventDriven,
            resources: [.accessibilityObserver],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .required)
            ],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .menuBar,
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .privacyGuard,
            titleKey: "feature.core.privacyGuard.title",
            fallbackTitle: "Präsentationsschutz",
            summaryKey: "feature.core.privacyGuard.summary",
            fallbackSummary: "Sensible Fenster in Vorschauen und Bildschirmfreigaben schützen.",
            systemImage: "shield.lefthalf.filled",
            category: .system,
            energyProfile: .onDemand,
            resources: [],
            permissions: [],
            activationTarget: .privacyGuard,
            settingsSection: .permissions
        ),
        DisplayPilotFeatureDescriptor(
            id: .quickPanel,
            titleKey: "feature.core.quickPanel.title",
            fallbackTitle: "Quick Panel",
            summaryKey: "feature.core.quickPanel.summary",
            fallbackSummary: "Angeheftete Befehle kompakt per Shortcut und Zahlentaste ausführen.",
            systemImage: "square.grid.2x2",
            category: .productivity,
            energyProfile: .eventDriven,
            resources: [.globalHotKey],
            permissions: [],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .shortcuts,
            dependencies: [.commandPalette],
            shortcutIDs: ["quick-panel"],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .systemHealth,
            titleKey: "feature.core.systemHealth.title",
            fallbackTitle: "Systemzustände",
            summaryKey: "feature.core.systemHealth.summary",
            fallbackSummary: "Akku, Thermal State, Speicherdruck, freier Speicher und Netzwerk als schlanke Automationssignale.",
            systemImage: "gauge.with.dots.needle.50percent",
            category: .automation,
            energyProfile: .eventDriven,
            resources: [.timerOrPolling, .networkConnection, .systemEventObservation],
            permissions: [],
            activationTarget: .persistentOverride(defaultEnabled: false),
            settingsSection: .automation,
            minimumTier: .pro
        )
    ] + windowFeatureDescriptors + clipboardFeatureDescriptors + systemFeatureDescriptors

}
