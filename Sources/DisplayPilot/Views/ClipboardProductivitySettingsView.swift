import SwiftUI

struct ClipboardProductivitySettingsView: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var libraryStore: ClipboardLibraryStore
    @ObservedObject var textExpansionCoordinator: ClipboardTextExpansionCoordinator
    @ObservedObject var permissionStore: PermissionStore

    private var settings: ClipboardSettings { settingsStore.settings.clipboard }
    private var isCleanURLFeatureEnabled: Bool {
        DisplayPilotFeatureCatalog.isEnabled(
            .clipboardCleanURL,
            settings: settingsStore.settings
        )
    }

    var body: some View {
        ClipboardSettingsPanel(
            title: L10n.string("clipboard.settings.productivity.title", "Produktivität"),
            systemImage: "wand.and.stars"
        ) {
            Toggle(
                L10n.string("clipboard.settings.ocr", "Text in Bildern lokal erkennen"),
                isOn: settingBinding(\.isOCREnabled)
            )
            .id(DisplayPilotFeatureID.clipboardOCR.rawValue)
            .toggleStyle(.switch)
            Text(L10n.string(
                "clipboard.settings.ocr.detail",
                "Vision verarbeitet neue Bilder ausschließlich auf diesem Mac. Erkannter Text wird verschlüsselt gespeichert und durchsuchbar gemacht."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            Divider()
            Toggle(
                L10n.string("clipboard.settings.categorization", "Einträge lokal automatisch kategorisieren"),
                isOn: settingBinding(\.isOnDeviceCategorizationEnabled)
            )
            .id(DisplayPilotFeatureID.clipboardCategorization.rawValue)
            .toggleStyle(.switch)
            .disabled(!settings.hasAcceptedPrivacyDisclosure || !FoundationModelClipboardClassifier.isModelAvailable)
            Text(L10n.string(
                "clipboard.settings.categorization.detail",
                "Apple Intelligence ordnet neue, nicht sensible Texte lokal Kategorien wie Aufgaben, Finanzen, Reise oder Referenz zu. Capture und Suche warten nicht auf das Modell."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            if !FoundationModelClipboardClassifier.isModelAvailable {
                Label(
                    L10n.string(
                        "clipboard.settings.categorization.unavailable",
                        "Apple Intelligence ist auf diesem Mac derzeit nicht verfügbar."
                    ),
                    systemImage: "exclamationmark.circle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Divider()
            Toggle(
                L10n.string("smartPaste.settings.enabled", "Context-aware Smart Paste aktivieren"),
                isOn: smartPasteBinding(\.isEnabled)
            )
            .id(DisplayPilotFeatureID.clipboardSmartPaste.rawValue)
            .toggleStyle(.switch)
            Text(L10n.string(
                "smartPaste.settings.detail",
                "Prüft Ziel-App, Fokus und Secrets, zeigt Quelle und Ergebnis in einer Vorschau und fügt nativ ein. Inhalte verlassen diesen Mac nicht."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            Toggle(
                L10n.string("smartPaste.settings.localModel", "Lokale Apple-Intelligence-Transformationen erlauben"),
                isOn: smartPasteBinding(\.allowsLocalModel)
            )
            .disabled(!settings.smartPaste.isEnabled || !FoundationModelSmartPasteTransformer.isModelAvailable)
            Toggle(
                L10n.string("smartPaste.settings.quickMode", "Sicheren Schnellmodus für ausdrücklich freigegebene Apps erlauben"),
                isOn: smartPasteBinding(\.usesSafeQuickMode)
            )
            .disabled(!settings.smartPaste.isEnabled)
            Text(L10n.string(
                "smartPaste.settings.quickMode.detail",
                "Schnellmodus gilt nie für Modelle, Secrets, mehrzeilige Terminal-Inhalte oder App-Regeln mit Pflichtvorschau."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            if !FoundationModelSmartPasteTransformer.isModelAvailable {
                Label(
                    L10n.string(
                        "smartPaste.settings.modelUnavailable",
                        "Apple Intelligence ist nicht verfügbar. Alle deterministischen Transformationen funktionieren weiterhin; es gibt keinen Netzwerk-Fallback."
                    ),
                    systemImage: "exclamationmark.circle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Divider()
            Toggle(
                L10n.string("clipboard.settings.expansion", "Kürzel automatisch ersetzen"),
                isOn: settingBinding(\.isTextExpansionEnabled)
            )
            .id(DisplayPilotFeatureID.clipboardTextExpansion.rawValue)
            .toggleStyle(.switch)
            .disabled(!settings.hasAcceptedPrivacyDisclosure)
            Text(L10n.string(
                "clipboard.settings.expansion.detail",
                "Ersetzt aktivierte Snippet-Kürzel lokal. Sichere Eingabefelder, ausgeschlossene Apps und Snippets mit Rückfragen werden immer übersprungen."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            if settings.isTextExpansionEnabled { textExpansionStatus }

            Divider()
            Toggle(
                L10n.string("clipboard.settings.mcp", "Lokalen MCP-Zugriff aktivieren"),
                isOn: settingBinding(\.isMCPEnabled)
            )
            .id(DisplayPilotFeatureID.clipboardMCP.rawValue)
            .toggleStyle(.switch)
            .disabled(!settings.hasAcceptedPrivacyDisclosure)
            Text(L10n.string(
                "clipboard.settings.mcp.detail",
                "KI-Tools können ausschließlich Snippets aus Ordnern lesen, die du einzeln dafür freigibst. Verlauf und aktuelle Zwischenablage bleiben immer ausgeschlossen."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            if settings.isMCPEnabled {
                LabeledContent(L10n.string("clipboard.settings.mcp.command", "MCP-Startbefehl")) {
                    Text("/Applications/DisplayPilot.app/Contents/MacOS/DisplayPilot --clipboard-mcp")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }

            Divider()
            ClipboardAppRulesSettingsView(
                rules: settings.appRules,
                sourceApplications: libraryStore.sourceApplications,
                isCleanURLFeatureEnabled: isCleanURLFeatureEnabled,
                save: saveAppRule,
                delete: deleteAppRule
            )
        }
    }

    @ViewBuilder
    private var textExpansionStatus: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            statusLabel
            Spacer()
            if textExpansionCoordinator.state == .missingPermissions {
                Button(L10n.string("permission.accessibility.title", "Bedienungshilfen")) {
                    requestPermission(.accessibility)
                }
                Button(L10n.string("permission.inputMonitoring.title", "Eingabeüberwachung")) {
                    requestPermission(.inputMonitoring)
                }
            }
        }
        .font(.caption)
        if let error = textExpansionCoordinator.lastError,
           textExpansionCoordinator.state != .ready {
            Text(error)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch textExpansionCoordinator.state {
        case .disabled:
            Label(L10n.string("clipboard.expansion.state.disabled", "Aus"), systemImage: "pause.circle")
        case .loading:
            Label(L10n.string("clipboard.expansion.state.loading", "Snippets werden geladen"), systemImage: "clock")
        case .ready:
            Label(
                L10n.format(
                    "clipboard.expansion.state.ready",
                    "%d Kürzel aktiv",
                    textExpansionCoordinator.enabledSnippetCount
                ),
                systemImage: "checkmark.circle"
            )
            .foregroundStyle(.green)
        case .missingPermissions:
            Label(
                L10n.string("clipboard.expansion.state.permissions", "Berechtigungen fehlen"),
                systemImage: "exclamationmark.triangle"
            )
            .foregroundStyle(.orange)
        case .failed:
            Label(L10n.string("clipboard.expansion.state.failed", "Nicht verfügbar"), systemImage: "xmark.circle")
                .foregroundStyle(.red)
        }
    }

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<ClipboardSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settingsStore.settings.clipboard[keyPath: keyPath] },
            set: { value in settingsStore.updateClipboardSettings { $0[keyPath: keyPath] = value } }
        )
    }

    private func smartPasteBinding<Value>(_ keyPath: WritableKeyPath<SmartPasteSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settingsStore.settings.clipboard.smartPaste[keyPath: keyPath] },
            set: { value in
                settingsStore.updateClipboardSettings { $0.smartPaste[keyPath: keyPath] = value }
            }
        )
    }

    private func requestPermission(_ kind: PermissionKind) {
        permissionStore.request(kind)
        textExpansionCoordinator.retryAfterPermissionChange()
    }

    private func saveAppRule(_ rule: ClipboardAppRule) {
        settingsStore.updateClipboardSettings { settings in
            settings.appRules.removeAll { $0.matches(bundleIdentifier: rule.bundleIdentifier) }
            settings.appRules.append(rule)
        }
    }

    private func deleteAppRule(_ rule: ClipboardAppRule) {
        settingsStore.updateClipboardSettings { settings in
            settings.appRules.removeAll { $0.id == rule.id }
        }
    }
}
