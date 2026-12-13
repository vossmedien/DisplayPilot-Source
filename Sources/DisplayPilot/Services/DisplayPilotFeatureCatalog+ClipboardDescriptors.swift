import Foundation

extension DisplayPilotFeatureCatalog {
    static let clipboardFeatureDescriptors: [DisplayPilotFeatureDescriptor] = [
        DisplayPilotFeatureDescriptor(
            id: .clipboardShelf,
            titleKey: "feature.core.clipboardShelf.title",
            fallbackTitle: "Clipboard Shelf",
            summaryKey: "feature.core.clipboardShelf.summary",
            fallbackSummary: "Den lokalen Verlauf als schnelle, durchsuchbare Ablage über Fenstern öffnen.",
            systemImage: "tray.full",
            category: .clipboard,
            energyProfile: .eventDriven,
            resources: [.globalHotKey],
            permissions: [],
            activationTarget: .clipboardShelf,
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory],
            shortcutIDs: ["clipboard.shelf"]
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardSequentialPaste,
            titleKey: "feature.core.clipboardSequentialPaste.title",
            fallbackTitle: "Sequenzielles Einfügen",
            summaryKey: "feature.core.clipboardSequentialPaste.summary",
            fallbackSummary: "Aktive Clipboard-Stapel nacheinander über einen lokalen Tastatur-Listener einfügen.",
            systemImage: "list.number",
            category: .clipboard,
            energyProfile: .eventDriven,
            resources: [.eventTap],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .required),
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .required)
            ],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardHygiene,
            titleKey: "feature.core.clipboardHygiene.title",
            fallbackTitle: "Clipboard-Schutz und Auto-Clear",
            summaryKey: "feature.core.clipboardHygiene.summary",
            fallbackSummary: "Sensible Zwischenablageinhalte erkennen und nach den lokalen Regeln automatisch entfernen.",
            systemImage: "shield.checkered",
            category: .clipboard,
            energyProfile: .periodic,
            resources: [.timerOrPolling],
            permissions: [],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory]
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardCleanURL,
            titleKey: "feature.core.clipboardCleanURL.title",
            fallbackTitle: "Clean URL",
            summaryKey: "feature.core.clipboardCleanURL.summary",
            fallbackSummary: "Tracking-Parameter lokal prüfen, in einer Vorschau entfernen und bewusst übernehmen.",
            systemImage: "link.badge.plus",
            category: .clipboard,
            energyProfile: .onDemand,
            resources: [],
            permissions: [],
            activationTarget: .persistentOverride(defaultEnabled: true),
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory]
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardTextExpansion,
            titleKey: "feature.core.clipboardTextExpansion.title",
            fallbackTitle: "Texterweiterung",
            summaryKey: "feature.core.clipboardTextExpansion.summary",
            fallbackSummary: "Freigegebene Kürzel lokal erkennen und sicher durch Snippets ersetzen.",
            systemImage: "text.badge.plus",
            category: .clipboard,
            energyProfile: .eventDriven,
            resources: [.eventTap],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .required),
                DisplayPilotFeaturePermissionUse(kind: .inputMonitoring, scope: .required)
            ],
            activationTarget: .clipboardTextExpansion,
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardSync,
            titleKey: "feature.core.clipboardSync.title",
            fallbackTitle: "Geräte-Sync",
            summaryKey: "feature.core.clipboardSync.summary",
            fallbackSummary: "Ausgewählte Clipboard-Daten Ende-zu-Ende-verschlüsselt zwischen eigenen Geräten abgleichen.",
            systemImage: "arrow.triangle.2.circlepath.icloud",
            category: .clipboard,
            energyProfile: .periodic,
            resources: [.networkConnection, .backgroundJob],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .localNetwork, scope: .operationScoped)
            ],
            activationTarget: .persistentOverride(defaultEnabled: true),
            operationalRequirement: .clipboardSyncProvider,
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardOCR,
            titleKey: "feature.core.clipboardOCR.title",
            fallbackTitle: "Bildtext-Erkennung",
            summaryKey: "feature.core.clipboardOCR.summary",
            fallbackSummary: "Text in neu erfassten Clipboard-Bildern lokal und nur bei Bedarf erkennen.",
            systemImage: "text.viewfinder",
            category: .clipboard,
            energyProfile: .onDemand,
            resources: [.backgroundJob],
            permissions: [],
            activationTarget: .clipboardOCR,
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardCategorization,
            titleKey: "feature.core.clipboardCategorization.title",
            fallbackTitle: "Lokale Kategorisierung",
            summaryKey: "feature.core.clipboardCategorization.summary",
            fallbackSummary: "Neue Clipboard-Einträge auf dem Mac automatisch in passende Kategorien einordnen.",
            systemImage: "tag",
            category: .clipboard,
            energyProfile: .onDemand,
            resources: [.backgroundJob],
            permissions: [],
            activationTarget: .clipboardCategorization,
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardSmartPaste,
            titleKey: "feature.core.clipboardSmartPaste.title",
            fallbackTitle: "Smart Paste",
            summaryKey: "feature.core.clipboardSmartPaste.summary",
            fallbackSummary: "Text für die Ziel-App lokal prüfen, umformen, vorschauen und transaktional einsetzen.",
            systemImage: "text.badge.checkmark",
            category: .clipboard,
            energyProfile: .onDemand,
            resources: [.backgroundJob],
            permissions: [
                DisplayPilotFeaturePermissionUse(kind: .accessibility, scope: .operationScoped)
            ],
            activationTarget: .clipboardSmartPaste,
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardCustomScripts,
            titleKey: "feature.core.clipboardCustomScripts.title",
            fallbackTitle: "Eigene Clipboard-Skripte",
            summaryKey: "feature.core.clipboardCustomScripts.summary",
            fallbackSummary: "Explizit angelegte lokale Transformationen in der isolierten Script-Runner-Grenze ausführen.",
            systemImage: "chevron.left.forwardslash.chevron.right",
            category: .clipboard,
            energyProfile: .onDemand,
            resources: [.backgroundJob],
            permissions: [],
            activationTarget: .persistentOverride(defaultEnabled: true),
            operationalRequirement: .clipboardCustomScriptConsent,
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory],
            minimumTier: .pro
        ),
        DisplayPilotFeatureDescriptor(
            id: .clipboardMCP,
            titleKey: "feature.core.clipboardMCP.title",
            fallbackTitle: "Lokale MCP-Schnittstelle",
            summaryKey: "feature.core.clipboardMCP.summary",
            fallbackSummary: "Den freigegebenen Clipboard-Funktionsumfang über eine lokale, zugriffsgesteuerte Schnittstelle bereitstellen.",
            systemImage: "point.3.connected.trianglepath.dotted",
            category: .clipboard,
            energyProfile: .eventDriven,
            resources: [.networkConnection],
            permissions: [],
            activationTarget: .clipboardMCP,
            settingsSection: .clipboard,
            dependencies: [.clipboardHistory],
            minimumTier: .pro
        )
    ]

}
