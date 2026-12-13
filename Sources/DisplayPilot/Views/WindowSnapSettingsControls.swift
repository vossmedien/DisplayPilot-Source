import SwiftUI

struct WindowSnapSettingsControls: View {
    @Binding var settings: WindowManagementSettings
    @State private var pendingWindowActionClickModifier: WindowActionClickModifier?
    @State private var confirmsCommandModifier = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle(L10n.string("windows.snap.hud.enabled", "Snap-HUD per Shortcut"), isOn: $settings.isSnapHUDEnabled)
                .id(DisplayPilotFeatureID.windowSnapHUD.rawValue)
                .toggleStyle(.switch)
                .help(L10n.string(
                    "windows.snap.hud.enabled.help",
                    "Zeigt eine kompakte Palette zum schnellen Ausrichten des fokussierten Fensters."
                ))

            Toggle(
                L10n.string("windows.windowActionClick.enabled", "Fenster-HUD direkt an der Titelleiste"),
                isOn: $settings.isWindowActionClickEnabled
            )
            .toggleStyle(.switch)
            .help(L10n.string(
                "windows.windowActionClick.enabled.help",
                "Öffnet DisplayPilots Snap-HUD für genau das angeklickte fremde Fenster. Normale Klicks bleiben unverändert."
            ))
            .accessibilityIdentifier("window-action-click-enabled")
            .id(DisplayPilotFeatureID.windowTitleBarActions.rawValue)

            if settings.isWindowActionClickEnabled {
                HStack(spacing: 10) {
                    Text(L10n.string("windows.windowActionClick.modifier", "Auslöser"))
                    Spacer()
                    Picker(
                        L10n.string("windows.windowActionClick.modifier", "Auslöser"),
                        selection: windowActionClickModifierSelection
                    ) {
                        ForEach(WindowActionClickModifier.allCases, id: \.rawValue) { modifier in
                            Text(modifier.displayTitle)
                                .accessibilityLabel(accessibilityTitle(for: modifier))
                                .tag(modifier)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 130)
                    .accessibilityLabel(L10n.string(
                        "windows.windowActionClick.modifier.accessibility",
                        "Tastenkombination für den Titelleistenklick"
                    ))
                    .accessibilityValue(accessibilityTitle(for: settings.windowActionClickModifier))
                    .accessibilityHint(L10n.string(
                        "windows.windowActionClick.modifier.help",
                        "Control plus Option ist der Standard. Command muss wegen möglicher Konflikte ausdrücklich bestätigt werden."
                    ))
                    .accessibilityIdentifier("window-action-click-modifier")
                }
                Label(
                    settings.windowActionClickModifier == .command
                        ? L10n.string(
                            "windows.windowActionClick.command.warning",
                            "⌘-Klick kann mit nativen Dokumentpfad-Menüs und dem bestehenden Command-Drag-Lock kollidieren. Empfohlen ist ⌃⌥."
                        )
                        : L10n.string(
                            "windows.windowActionClick.controlOption.detail",
                            "⌃⌥-Klick auf eine Fenstertitelleiste ist der konfliktarme Standard."
                        ),
                    systemImage: settings.windowActionClickModifier == .command
                        ? "exclamationmark.triangle.fill"
                        : "checkmark.circle"
                )
                .font(.caption2)
                .foregroundStyle(settings.windowActionClickModifier == .command ? Color.orange : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("window-action-click-modifier-status")
            }

            Toggle(
                L10n.string("windows.windowShake.enabled", "Fenster schütteln öffnet das HUD"),
                isOn: $settings.isWindowShakeEnabled
            )
            .toggleStyle(.switch)
            .help(L10n.string(
                "windows.windowShake.enabled.help",
                "Optional: Zeigt das Ziel-HUD während des gehaltenen Fenster-Drags. Ziehe auf eine Zielkachel und lasse dort los."
            ))
            .accessibilityIdentifier("window-shake-enabled")
            .id(DisplayPilotFeatureID.windowShake.rawValue)

            WindowDragToEdgeSettingsControls(settings: $settings)
                .id(DisplayPilotFeatureID.windowDragSnap.rawValue)

            Toggle(L10n.string("windows.snap.spacing.enabled", "Abstand beim Snapping"), isOn: $settings.usesSnapSpacing)
                .toggleStyle(.switch)
                .help(L10n.string(
                    "windows.snap.spacing.enabled.help",
                    "Fügt beim Ausrichten von Fenstern einen Rand zwischen Bildschirmkante und Fenster ein."
                ))

            if settings.usesSnapSpacing {
                HStack(spacing: 10) {
                    Slider(
                        value: $settings.snapSpacing,
                        in: 0...WindowManagementSettings.maximumSnapSpacing,
                        step: 2
                    )
                    Text(L10n.format("windows.snap.spacing.value", "%d px", Int(settings.effectiveSnapSpacing.rounded())))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 54, alignment: .trailing)
                }
            }

            Text(L10n.string(
                "windows.snap.spacing.detail",
                "Gilt für Fenster-Snaps aus Einstellungen, Fensterwechsler und Automationen. Verschieben auf das nächste Display behält die Fenstergröße bei."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog(
            L10n.string(
                "windows.windowActionClick.command.confirm.title",
                "Command-Klick wirklich verwenden?"
            ),
            isPresented: $confirmsCommandModifier,
            titleVisibility: .visible
        ) {
            Button(L10n.string(
                "windows.windowActionClick.command.confirm.action",
                "⌘-Klick verwenden"
            )) {
                if let pendingWindowActionClickModifier {
                    settings.windowActionClickModifier = pendingWindowActionClickModifier
                }
                pendingWindowActionClickModifier = nil
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {
                pendingWindowActionClickModifier = nil
            }
        } message: {
            Text(L10n.string(
                "windows.windowActionClick.command.confirm.message",
                "Command-Klick wird von manchen Apps für Dokumentpfade verwendet und kann mit dem DisplayPilot Command-Drag-Lock kollidieren. Control plus Option bleibt die empfohlene Einstellung."
            ))
        }
    }

    private var windowActionClickModifierSelection: Binding<WindowActionClickModifier> {
        Binding(
            get: { settings.windowActionClickModifier },
            set: { modifier in
                guard modifier != settings.windowActionClickModifier else { return }
                guard modifier.requiresConflictConfirmation else {
                    settings.windowActionClickModifier = modifier
                    return
                }

                pendingWindowActionClickModifier = modifier
                confirmsCommandModifier = true
            }
        )
    }

    private func accessibilityTitle(for modifier: WindowActionClickModifier) -> String {
        switch modifier {
        case .controlOption:
            L10n.string("windows.windowActionClick.controlOption.accessibility", "Control plus Option")
        case .command:
            L10n.string("windows.windowActionClick.command.accessibility", "Command")
        }
    }

}
