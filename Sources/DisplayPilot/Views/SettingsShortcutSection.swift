import SwiftUI

extension SettingsView {
    var hotKeysSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            WindowSwitcherSecureInputWarning(health: windowSwitcherStore.keyboardHealth)

            HotKeySettingsRow(
                action: .displayToggle,
                shortcut: Binding(
                    get: { hotKeyStore.displayToggleShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .displayToggle) }
                )
            )

            HotKeySettingsRow(
                action: .brightnessReset,
                shortcut: Binding(
                    get: { hotKeyStore.brightnessResetShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .brightnessReset) }
                )
            )

            HotKeySettingsRow(
                action: .displayArrangement,
                shortcut: Binding(
                    get: { hotKeyStore.displayArrangementShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .displayArrangement) }
                )
            )

            HotKeySettingsRow(
                action: .snapHUD,
                shortcut: Binding(
                    get: { hotKeyStore.snapHUDShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .snapHUD) }
                )
            )

            HotKeySettingsRow(
                action: .presentationMode,
                shortcut: Binding(
                    get: { hotKeyStore.presentationModeShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .presentationMode) }
                )
            )

            HotKeySettingsRow(
                action: .commandPalette,
                shortcut: Binding(
                    get: { hotKeyStore.commandPaletteShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .commandPalette) }
                )
            )
            .id(DisplayPilotFeatureID.commandPalette.rawValue)

            Toggle(
                L10n.string("quickPanel.settings.enabled", "Quick Panel aktivieren"),
                isOn: Binding(
                    get: { settingsStore.settings.commandPalette.isQuickPanelEnabled },
                    set: { enabled in
                        settingsStore.updateCommandPaletteSettings { $0.isQuickPanelEnabled = enabled }
                    }
                )
            )
            .toggleStyle(.switch)
            .padding(.horizontal, 12)
            .id(DisplayPilotFeatureID.quickPanel.rawValue)
            .opacity(quickPanelModuleIsAvailable ? 1 : 0.55)
            .disabled(!quickPanelModuleIsAvailable)

            HotKeySettingsRow(
                action: .quickPanel,
                shortcut: Binding(
                    get: { hotKeyStore.quickPanelShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .quickPanel) }
                )
            )
            .opacity(quickPanelModuleIsAvailable && settingsStore.settings.commandPalette.isQuickPanelEnabled ? 1 : 0.55)
            .disabled(!quickPanelModuleIsAvailable || !settingsStore.settings.commandPalette.isQuickPanelEnabled)

            if !quickPanelModuleIsAvailable {
                Label(
                    L10n.string(
                        "quickPanel.settings.moduleDisabled",
                        "Das Quick-Panel-Modul ist im Funktionsbaukasten deaktiviert. Die Konfiguration bleibt erhalten."
                    ),
                    systemImage: "shippingbox"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
            }

            HotKeySettingsRow(
                action: .switchAudioOutput,
                shortcut: Binding(
                    get: { hotKeyStore.switchAudioOutputShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .switchAudioOutput) }
                )
            )

            HotKeySettingsRow(
                action: .toggleMicrophoneMute,
                shortcut: Binding(
                    get: { hotKeyStore.toggleMicrophoneMuteShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .toggleMicrophoneMute) }
                )
            )

            HotKeySettingsRow(
                action: .pastePlainText,
                shortcut: Binding(
                    get: { hotKeyStore.pastePlainTextShortcut },
                    set: { hotKeyStore.setShortcut($0, for: .pastePlainText) }
                )
            )

            HStack {
                Spacer()

                Button(L10n.string("settings.restoreDefaults", "Standard wiederherstellen")) {
                    hotKeyStore.restoreDefaults()
                }
                .buttonStyle(.glass)
            }
        }
        .task {
            windowSwitcherStore.refreshKeyboardHealth()
        }
    }

    private var quickPanelModuleIsAvailable: Bool {
        DisplayPilotFeatureCatalog.isEnabled(
            .quickPanel,
            settings: settingsStore.settings
        )
    }
}

struct HotKeySettingsRow: View {
    let action: HotKeyAction
    @Binding var shortcut: AppHotKey

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                    .font(.subheadline.weight(.semibold))
                Text(action.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HotKeyRecorder(shortcut: $shortcut)
                .frame(width: 150, height: 30)
                .help(shortcut.accessibilityTitle)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
