import Carbon.HIToolbox
import Foundation

enum BuiltInExtensionCatalog {
    static let descriptors: [DisplayPilotExtensionDescriptor] = [
        DisplayPilotExtensionDescriptor(
            id: .colorSampler,
            schemaVersion: 1,
            titleKey: "extension.colorSampler.title",
            fallbackTitle: "Farbpipette",
            summaryKey: "extension.colorSampler.summary",
            fallbackSummary: "Farben vom Bildschirm aufnehmen, umwandeln und in Paletten organisieren.",
            systemImage: "eyedropper",
            category: .colorAndDesign,
            capabilities: [
                .screenCapture, .colorSampling, .clipboardWrite, .clipboardHistoryWrite,
                .globalHotKey, .transientOverlay, .automationAction, .menuBarQuickAction,
                .encryptedPersistence
            ],
            requiredPermissions: [.screenRecording],
            surfaces: [.settings, .menuBarPopover, .transientOverlay, .automation],
            commands: [
                DisplayPilotExtensionCommandDescriptor(
                    id: .pickColor,
                    titleKey: "extension.colorSampler.command.pick",
                    fallbackTitle: "Farbe aufnehmen",
                    systemImage: "eyedropper",
                    defaultShortcut: AppHotKey(
                        keyCode: 35,
                        modifiers: UInt32(shiftKey | cmdKey),
                        keyLabel: "P"
                    ),
                    exposesQuickAction: true
                )
            ],
            isEnabledByDefault: false
        ),
        DisplayPilotExtensionDescriptor(
            id: .screenTextCapture,
            schemaVersion: 1,
            titleKey: "extension.screenTextCapture.title",
            fallbackTitle: "Bildschirmtext",
            summaryKey: "extension.screenTextCapture.summary",
            fallbackSummary: "Text, Tabellen sowie QR- und Barcodes direkt vom Bildschirm erfassen.",
            systemImage: "text.viewfinder",
            category: .capture,
            capabilities: [
                .screenCapture, .opticalCharacterRecognition, .barcodeRecognition,
                .clipboardWrite, .clipboardHistoryWrite, .globalHotKey, .transientOverlay,
                .automationAction, .menuBarQuickAction, .encryptedPersistence
            ],
            requiredPermissions: [.screenRecording],
            surfaces: [.settings, .menuBarPopover, .transientOverlay, .automation],
            commands: [
                DisplayPilotExtensionCommandDescriptor(
                    id: .captureText,
                    titleKey: "extension.screenTextCapture.command.capture",
                    fallbackTitle: "Bildschirmtext erfassen",
                    systemImage: "text.viewfinder",
                    defaultShortcut: AppHotKey(
                        keyCode: 19,
                        modifiers: UInt32(shiftKey | cmdKey),
                        keyLabel: "2"
                    ),
                    exposesQuickAction: true
                ),
                DisplayPilotExtensionCommandDescriptor(
                    id: .captureTextQuick,
                    titleKey: "extension.screenTextCapture.command.quickCopy",
                    fallbackTitle: "Bildschirmtext schnell kopieren",
                    systemImage: "text.viewfinder",
                    defaultShortcut: AppHotKey(
                        keyCode: 19,
                        modifiers: UInt32(optionKey | shiftKey | cmdKey),
                        keyLabel: "2"
                    ),
                    exposesQuickAction: false
                ),
                DisplayPilotExtensionCommandDescriptor(
                    id: .capturePreviousTextRegion,
                    titleKey: "extension.screenTextCapture.command.previous",
                    fallbackTitle: "Letzten Bereich erneut erfassen",
                    systemImage: "rectangle.dashed.badge.record",
                    defaultShortcut: nil,
                    exposesQuickAction: false
                ),
                DisplayPilotExtensionCommandDescriptor(
                    id: .captureCode,
                    titleKey: "extension.screenTextCapture.command.code",
                    fallbackTitle: "QR- oder Barcode erfassen",
                    systemImage: "qrcode.viewfinder",
                    defaultShortcut: nil,
                    exposesQuickAction: false
                )
            ],
            isEnabledByDefault: false
        ),
        DisplayPilotExtensionDescriptor(
            id: .screenshotClipper,
            schemaVersion: 4,
            titleKey: "extension.screenshotClipper.title",
            fallbackTitle: "Screenshot Clipper",
            summaryKey: "extension.screenshotClipper.summary",
            fallbackSummary: "Bereiche, Fenster, Displays und geführte Scrolling-Aufnahmen lokal bearbeiten und sicher ausgeben.",
            systemImage: "rectangle.dashed",
            category: .capture,
            capabilities: [
                .screenCapture, .clipboardWrite, .clipboardHistoryWrite,
                .opticalCharacterRecognition,
                .globalHotKey, .keyboardEventInterception, .transientOverlay,
                .automationAction, .menuBarQuickAction
            ],
            requiredPermissions: [.screenRecording],
            surfaces: [.settings, .menuBarPopover, .transientOverlay, .automation],
            commands: [
                DisplayPilotExtensionCommandDescriptor(
                    id: .captureScreenshot,
                    titleKey: "extension.screenshotClipper.command.capture",
                    fallbackTitle: "Screenshot aufnehmen",
                    systemImage: "rectangle.dashed",
                    defaultShortcut: nil,
                    exposesQuickAction: true
                )
            ],
            isEnabledByDefault: false
        ),
        DisplayPilotExtensionDescriptor(
            id: .finderCutPaste,
            schemaVersion: 1,
            titleKey: "extension.finderCutPaste.title",
            fallbackTitle: "Dateien ausschneiden",
            summaryKey: "extension.finderCutPaste.summary",
            fallbackSummary: "Dateien und Ordner im Finder mit ⌘X ausschneiden und mit ⌘V verschieben.",
            systemImage: "scissors",
            category: .clipboard,
            capabilities: [.clipboardRead, .keyboardEventInterception],
            requiredPermissions: [.accessibility, .inputMonitoring],
            surfaces: [.settings],
            commands: [
                DisplayPilotExtensionCommandDescriptor(
                    id: .cancelFinderCutPaste,
                    titleKey: "extension.finderCutPaste.command.cancel",
                    fallbackTitle: "Ausschneiden abbrechen",
                    systemImage: "xmark.circle",
                    defaultShortcut: nil,
                    exposesQuickAction: false
                )
            ],
            isEnabledByDefault: false
        ),
        DisplayPilotExtensionDescriptor(
            id: .screenRecorder,
            schemaVersion: 3,
            titleKey: "extension.screenRecorder.title",
            fallbackTitle: "Bildschirmrecorder",
            summaryKey: "extension.screenRecorder.summary",
            fallbackSummary: "Bildschirmaufnahmen erstellen, als Schulungsvideo bearbeiten und selbst gehostet veröffentlichen.",
            systemImage: "record.circle",
            category: .capture,
            capabilities: [
                .screenCapture, .audioCapture, .cameraCapture, .speechRecognition,
                .inputEventMetadata, .localAI, .network, .globalHotKey,
                .menuBarQuickAction, .encryptedPersistence
            ],
            // Capture permission is operation-scoped: the library and export
            // remain available when Screen Recording is missing or revoked.
            requiredPermissions: [],
            surfaces: [.settings, .menuBarPopover],
            commands: [
                DisplayPilotExtensionCommandDescriptor(
                    id: .openRecorder,
                    titleKey: "extension.screenRecorder.command.open",
                    fallbackTitle: "Recorder öffnen",
                    systemImage: "record.circle",
                    defaultShortcut: AppHotKey(
                        keyCode: 32,
                        modifiers: UInt32(controlKey | optionKey | cmdKey),
                        keyLabel: "U"
                    ),
                    exposesQuickAction: true
                ),
                DisplayPilotExtensionCommandDescriptor(
                    id: .newRecording,
                    titleKey: "extension.screenRecorder.command.new",
                    fallbackTitle: "Neue Aufnahme",
                    systemImage: "plus.circle",
                    defaultShortcut: nil,
                    exposesQuickAction: false
                ),
                DisplayPilotExtensionCommandDescriptor(
                    id: .pauseOrResumeRecording,
                    titleKey: "extension.screenRecorder.command.pauseOrResume",
                    fallbackTitle: "Aufnahme pausieren oder fortsetzen",
                    systemImage: "pause.circle",
                    defaultShortcut: AppHotKey(
                        keyCode: 43,
                        modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey),
                        keyLabel: ","
                    ),
                    exposesQuickAction: false
                ),
                DisplayPilotExtensionCommandDescriptor(
                    id: .stopRecording,
                    titleKey: "extension.screenRecorder.command.stop",
                    fallbackTitle: "Aufnahme stoppen",
                    systemImage: "stop.circle",
                    defaultShortcut: AppHotKey(
                        keyCode: 47,
                        modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey),
                        keyLabel: "."
                    ),
                    exposesQuickAction: false
                )
            ],
            isEnabledByDefault: false
        )
    ]

    static func descriptor(id: DisplayPilotExtensionID) -> DisplayPilotExtensionDescriptor? {
        descriptors.first { $0.id == id }
    }
}
