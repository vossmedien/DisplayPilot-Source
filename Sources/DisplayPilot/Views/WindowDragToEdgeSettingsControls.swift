import AppKit
import SwiftUI

struct WindowDragToEdgeSettingsControls: View {
    @Binding var settings: WindowManagementSettings
    @State private var overlapsSystemTiling = false

    var body: some View {
        Group {
            Toggle(
                L10n.string("windows.snap.drag.enabled", "DisplayPilot Drag-to-Edge (experimentell)"),
                isOn: $settings.isDragToEdgeSnapEnabled
            )
            .toggleStyle(.switch)
            .help(L10n.string(
                "windows.snap.drag.enabled.help",
                "Normalerweise übernimmt macOS das Ziehen an Bildschirmkanten. Diesen DisplayPilot-Fallback nur aktivieren, wenn du die native Funktion bewusst ersetzen möchtest."
            ))
            .accessibilityIdentifier("window-drag-snap-enabled")

            if settings.isDragToEdgeSnapEnabled {
                VStack(alignment: .leading, spacing: 7) {
                    Text(L10n.string(
                        "windows.snap.drag.experimental.detail",
                        "Kann sich mit macOS-Kanten-Snapping überlagern. Für den Alltag empfohlen: ausgeschaltet lassen und DisplayPilot für Shortcuts, HUD und Presets nutzen."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                    if overlapsSystemTiling {
                        Label(
                            L10n.string(
                                "windows.snap.drag.systemTiling",
                                "Das macOS-Kanten-Snapping ist eingeschaltet, beide reagieren auf dasselbe Ziehen. Schalte es in den Systemeinstellungen unter „Schreibtisch & Dock“ > „Fenster“ aus oder lass Drag-to-Edge ausgeschaltet."
                            ),
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.caption2)
                        .foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("window-drag-snap-system-tiling-hint")
                    }

                    HStack(spacing: 10) {
                        Text(L10n.string("windows.snap.drag.threshold.label", "Randzone"))
                        Slider(
                            value: $settings.dragToEdgeThreshold,
                            in: WindowManagementSettings.minimumDragToEdgeThreshold...WindowManagementSettings.maximumDragToEdgeThreshold,
                            step: 2
                        )
                        .accessibilityLabel(L10n.string(
                            "windows.snap.drag.threshold.label",
                            "Randzone"
                        ))
                        .accessibilityValue(L10n.format(
                            "windows.snap.drag.threshold",
                            "%d px",
                            Int(settings.effectiveDragToEdgeThreshold.rounded())
                        ))
                        .accessibilityIdentifier("window-drag-snap-threshold")
                        Text(L10n.format(
                            "windows.snap.drag.threshold",
                            "%d px",
                            Int(settings.effectiveDragToEdgeThreshold.rounded())
                        ))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 54, alignment: .trailing)
                    }

                    HStack(spacing: 10) {
                        Text(L10n.string("windows.snap.drag.activationDelay", "Haltezeit"))
                        Slider(
                            value: $settings.dragToEdgeActivationDelay,
                            in: WindowManagementSettings.minimumDragToEdgeActivationDelay...WindowManagementSettings.maximumDragToEdgeActivationDelay,
                            step: 0.05
                        )
                        .accessibilityLabel(L10n.string(
                            "windows.snap.drag.activationDelay.accessibility",
                            "Haltezeit bis zur Einrastvorschau"
                        ))
                        .accessibilityValue(dragSnapActivationDelayAccessibilityValue)
                        .accessibilityIdentifier("window-drag-snap-activation-delay")
                        Text(L10n.format(
                            "windows.snap.drag.activationDelay.value",
                            "%.2f s",
                            settings.effectiveDragToEdgeActivationDelay
                        ))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 62, alignment: .trailing)
                    }

                    HStack(spacing: 10) {
                        Text(L10n.string("windows.snap.drag.instantModifier", "Sofort anzeigen mit"))
                        Spacer()
                        Picker(
                            L10n.string(
                                "windows.snap.drag.instantModifier.accessibility",
                                "Zusatztaste für sofortige Einrastvorschau"
                            ),
                            selection: $settings.dragToEdgeInstantActivationModifier
                        ) {
                            ForEach(WindowDragSnapInstantActivationModifier.allCases, id: \.rawValue) { modifier in
                                Text(dragSnapInstantModifierTitle(for: modifier))
                                    .tag(modifier)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(minWidth: 180)
                        .accessibilityLabel(L10n.string(
                            "windows.snap.drag.instantModifier.accessibility",
                            "Zusatztaste für sofortige Einrastvorschau"
                        ))
                        .accessibilityValue(dragSnapInstantModifierTitle(
                            for: settings.dragToEdgeInstantActivationModifier
                        ))
                        .accessibilityHint(dragSnapActivationHelp)
                        .accessibilityIdentifier("window-drag-snap-instant-modifier")
                    }

                    Text(dragSnapActivationHelp)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Toggle(
                        L10n.string("windows.snap.drag.preview", "Vorschau beim Ziehen anzeigen"),
                        isOn: $settings.showsDragToEdgePreview
                    )
                    .toggleStyle(.checkbox)

                    Toggle(
                        L10n.string("windows.snap.drag.lockDisplay", "⌘ hält den Startmonitor beim Ziehen"),
                        isOn: $settings.keepsDragSnapOnStartDisplayWithModifier
                    )
                    .toggleStyle(.checkbox)
                    .disabled(settings.reservesCommandForWindowDragging)
                    .help(L10n.string(
                        "windows.snap.drag.lockDisplay.help",
                        "Wenn du beim Fensterziehen Command hältst, bleibt die Snap-Fläche auf dem Monitor, auf dem der Drag begonnen hat."
                    ))

                    if settings.reservesCommandForWindowDragging {
                        Text(dragSnapCommandReservationDetail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 2)
                .onAppear { overlapsSystemTiling = SystemEdgeTiling.isEnabled() }
                // The user changes this in System Settings and then returns.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    overlapsSystemTiling = SystemEdgeTiling.isEnabled()
                }
            }
        }
    }

    private var dragSnapActivationHelp: String {
        let delay = dragSnapActivationDelayAccessibilityValue
        let modifier = settings.dragToEdgeInstantActivationModifier
        guard modifier != .disabled else {
            return L10n.format(
                "windows.snap.drag.activation.help",
                "Halte das Fenster %@ am selben Randziel. Vorheriges Loslassen verschiebt es frei bis an den Rand.",
                delay
            )
        }
        return L10n.format(
            "windows.snap.drag.activation.help.modifier",
            "Halte das Fenster %@ am selben Randziel oder halte %@ für die sofortige Vorschau. Vorheriges Loslassen verschiebt es frei bis an den Rand.",
            delay,
            modifier.displaySymbol
        )
    }

    private var dragSnapActivationDelayAccessibilityValue: String {
        L10n.format(
            "windows.snap.drag.activationDelay.inlineValue",
            "%.2f Sekunden",
            settings.effectiveDragToEdgeActivationDelay
        )
    }

    private var dragSnapCommandReservationDetail: String {
        if settings.reservesCommandForWindowTabGroupDragging,
           settings.reservesCommandForDragSnapInstantActivation {
            return L10n.string(
                "windows.snap.drag.commandLockConflict.both",
                "⌘ ist fürs Stapeln und die sofortige Einrastvorschau reserviert. Der ⌘-Startmonitor-Lock pausiert deshalb."
            )
        }
        if settings.reservesCommandForWindowTabGroupDragging {
            return L10n.string(
                "windows.snap.drag.commandLockConflict.tabGroups",
                "⌘ ist fürs Stapeln reserviert. Der ⌘-Startmonitor-Lock pausiert deshalb."
            )
        }
        return L10n.string(
            "windows.snap.drag.commandLockConflict.instantSnap",
            "⌘ ist für die sofortige Einrastvorschau reserviert. Der ⌘-Startmonitor-Lock pausiert deshalb."
        )
    }

    private func dragSnapInstantModifierTitle(
        for modifier: WindowDragSnapInstantActivationModifier
    ) -> String {
        switch modifier {
        case .disabled:
            L10n.string("windows.snap.drag.instantModifier.disabled", "Aus")
        case .command:
            L10n.string("windows.snap.drag.instantModifier.command", "⌘ Befehlstaste")
        case .option:
            L10n.string("windows.snap.drag.instantModifier.option", "⌥ Wahltaste")
        case .shift:
            L10n.string("windows.snap.drag.instantModifier.shift", "⇧ Umschalttaste")
        case .control:
            L10n.string("windows.snap.drag.instantModifier.control", "⌃ Control-Taste")
        }
    }
}
