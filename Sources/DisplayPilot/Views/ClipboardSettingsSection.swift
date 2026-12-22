import SwiftUI

struct ClipboardSettingsSection: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var captureStore: ClipboardCaptureStore
    @ObservedObject var shelfStore: ClipboardShelfStore
    @ObservedObject var libraryStore: ClipboardLibraryStore
    @ObservedObject var syncStore: ClipboardSyncStore
    @ObservedObject var textExpansionCoordinator: ClipboardTextExpansionCoordinator
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var hotKeyStore: HotKeyStore
    @ObservedObject var automationStore: AutomationStore
    let sensitiveVault: any SensitiveClipboardVaultStoring
    @State private var showsConsentDialog = false

    private var settings: ClipboardSettings { settingsStore.settings.clipboard }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            privacySection
                .id(DisplayPilotFeatureID.clipboardHistory.rawValue)
            ClipboardHygieneSettingsView(settingsStore: settingsStore)
                .id(DisplayPilotFeatureID.clipboardHygiene.rawValue)
            SensitiveClipboardVaultSettingsView(
                settingsStore: settingsStore,
                syncStore: syncStore,
                sensitiveVault: sensitiveVault
            )
            shelfSection
                .id(DisplayPilotFeatureID.clipboardShelf.rawValue)
            ClipboardProductivitySettingsView(
                settingsStore: settingsStore,
                libraryStore: libraryStore,
                textExpansionCoordinator: textExpansionCoordinator,
                permissionStore: permissionStore
            )
            .id("clipboard-productivity")
            ClipboardCustomScriptsSettingsView(settingsStore: settingsStore)
                .id(DisplayPilotFeatureID.clipboardCustomScripts.rawValue)
            ClipboardRetentionSettingsView(settingsStore: settingsStore)
            ClipboardSyncSettingsView(settingsStore: settingsStore, syncStore: syncStore)
                .id(DisplayPilotFeatureID.clipboardSync.rawValue)
        }
        .confirmationDialog(
            L10n.string("clipboard.consent.title", "Zwischenablageverlauf aktivieren?"),
            isPresented: $showsConsentDialog,
            titleVisibility: .visible
        ) {
            Button(L10n.string("clipboard.consent.confirm", "Verschlüsselten Verlauf aktivieren")) {
                settingsStore.updateClipboardSettings {
                    $0.hasAcceptedPrivacyDisclosure = true
                    $0.isEnabled = true
                }
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(L10n.string(
                "clipboard.consent.detail",
                "DisplayPilot beobachtet neue Kopien lokal. Inhalte werden verschlüsselt gespeichert; erkannte Passwörter, Tokens und ausgeschlossene Apps werden nicht übernommen."
            ))
        }
    }

    private var privacySection: some View {
        ClipboardSettingsPanel(
            title: L10n.string("clipboard.settings.history.title", "Verlauf und Datenschutz"),
            systemImage: "hand.raised"
        ) {
            if settings.hasAcceptedPrivacyDisclosure {
                Toggle(
                    L10n.string("clipboard.settings.history.toggle", "Zwischenablageverlauf erfassen"),
                    isOn: settingBinding(\.isEnabled)
                )
                .toggleStyle(.switch)
                captureStatus
                Text(L10n.string(
                    "clipboard.settings.sourceWebURL.detail",
                    "Bei Browser-Kopien zeigt der Verlauf die Seitenadresse, wenn Bedienungshilfen freigegeben sind und der Browser sie bereitstellt. Vertrauliche URL-Parameter werden entfernt."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                ClipboardPrivacyMaintenanceControls(
                    settingsStore: settingsStore,
                    libraryStore: libraryStore
                )
            } else {
                Text(L10n.string(
                    "clipboard.settings.history.disabledDetail",
                    "Der Verlauf ist standardmäßig aus. Erst nach deiner Zustimmung startet die Beobachtung; vorhandene Zwischenablageinhalte werden nicht rückwirkend übernommen."
                ))
                .foregroundStyle(.secondary)
                Button(L10n.string("clipboard.settings.history.enable", "Verlauf einrichten")) {
                    showsConsentDialog = true
                }
                .buttonStyle(.borderedProminent)
            }

            Divider()
            Toggle(
                L10n.string("clipboard.settings.ignoreSecrets", "Erkannte vertrauliche Inhalte überspringen"),
                isOn: settingBinding(\.ignoresConfidentialContent)
            )
            Toggle(
                L10n.string("clipboard.settings.ignoreTransient", "Temporäre App-Inhalte überspringen"),
                isOn: settingBinding(\.ignoresTransientContent)
            )
            Toggle(
                L10n.string("clipboard.settings.webPreviews", "Webvorschauen für Links laden"),
                isOn: settingBinding(\.showsWebPreviews)
            )
            Text(L10n.string(
                "clipboard.settings.webPreviews.detail",
                "Ruft die kopierte HTTPS-Adresse ab, sobald ihre Karte angezeigt wird. Der Server erfährt dabei von dem Zugriff."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var shelfSection: some View {
        ClipboardSettingsPanel(
            title: L10n.string("clipboard.settings.shelf.title", "Schnellzugriff"),
            systemImage: "rectangle.bottomthird.inset.filled"
        ) {
            Toggle(
                L10n.string("clipboard.settings.shelf.enabled", "Shelf-Overlay aktivieren"),
                isOn: settingBinding(\.isShelfEnabled)
            )
            .toggleStyle(.switch)

            LabeledContent(L10n.string("clipboard.settings.shelf.shortcut", "Tastenkombination")) {
                HotKeyRecorder(shortcut: settingBinding(\.shelfHotKey))
                    .frame(width: 128, height: 28)
            }

            if let hotKeyError = shelfStore.hotKeyError {
                StatusMessageView(message: hotKeyError, style: .error)
            }
            ClipboardShortcutConflictNotice(
                settingsStore: settingsStore,
                hotKeyStore: hotKeyStore,
                automationStore: automationStore
            )

            Picker(
                L10n.string("clipboard.settings.shelf.style", "Darstellung"),
                selection: settingBinding(\.overlayStyle)
            ) {
                Text(L10n.string("clipboard.settings.shelf.compact", "Kompakt")).tag(ClipboardOverlayStyle.compact)
                Text(L10n.string("clipboard.settings.shelf.preview", "Große Vorschau")).tag(ClipboardOverlayStyle.preview)
            }
            .pickerStyle(.segmented)

            Stepper(
                L10n.plural(
                    "clipboard.settings.shelf.itemCount",
                    count: settings.maximumShelfItems,
                    zero: "Keine Einträge im Shelf",
                    one: "Ein Eintrag im Shelf",
                    other: "%d Einträge im Shelf"
                ),
                value: settingBinding(\.maximumShelfItems),
                in: 10...100,
                step: 5
            )
            Toggle(
                L10n.string("clipboard.settings.shelf.directPaste", "Auswahl direkt einsetzen"),
                isOn: settingBinding(\.pastesOnSelection)
            )
            Toggle(
                L10n.string("clipboard.settings.shelf.sourceApp", "Quell-App anzeigen"),
                isOn: settingBinding(\.showsSourceApplication)
            )

            Picker(
                L10n.string("clipboard.cutFeedback.setting", "Ausschneidebestätigung"),
                selection: settingBinding(\.cutConfirmationMode)
            ) {
                ForEach(ClipboardCutConfirmationMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .accessibilityIdentifier("clipboard-cut-confirmation-mode")
            Text(L10n.string(
                "clipboard.cutFeedback.detail",
                "Nach einem bestätigten ⌘X erscheint ein kurzer Hinweis. Ein Ton ist optional."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            if settings.pastesOnSelection, !hasAccessibilityPermission {
                HStack(alignment: .firstTextBaseline) {
                    Label(
                        L10n.string("clipboard.settings.shelf.permission", "Ohne Bedienungshilfen wird nur kopiert."),
                        systemImage: "exclamationmark.triangle"
                    )
                    .foregroundStyle(.orange)
                    Spacer()
                    Button(L10n.string("permission.action.request", "Zugriff anfordern")) {
                        permissionStore.request(.accessibility)
                    }
                }
                .font(.caption)
            }

            Button {
                shelfStore.present()
            } label: {
                Label(L10n.string("clipboard.settings.shelf.open", "Shelf öffnen"), systemImage: "rectangle.bottomthird.inset.filled")
            }
            .disabled(!settings.isShelfEnabled)
        }
    }

    @ViewBuilder
    private var captureStatus: some View {
        switch captureStore.state {
        case .disabled:
            if settings.pausedUntil.map({ $0 > Date() }) != true {
                Label(L10n.string("clipboard.state.disabled", "Aus"), systemImage: "pause.circle")
            }
        case .starting: Label(L10n.string("clipboard.state.starting", "Wird gestartet"), systemImage: "clock")
        case .monitoring: Label(L10n.string("clipboard.state.monitoring", "Aktiv und lokal verschlüsselt"), systemImage: "checkmark.shield")
        case .failed: Label(L10n.string("clipboard.state.failed", "Start fehlgeschlagen"), systemImage: "exclamationmark.triangle")
        }
    }

    private var hasAccessibilityPermission: Bool {
        permissionStore.items.first { $0.kind == .accessibility }?.state == .granted
    }

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<ClipboardSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settingsStore.settings.clipboard[keyPath: keyPath] },
            set: { value in settingsStore.updateClipboardSettings { $0[keyPath: keyPath] = value } }
        )
    }

}
