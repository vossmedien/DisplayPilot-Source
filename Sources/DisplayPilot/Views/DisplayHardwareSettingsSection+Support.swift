import SwiftUI

extension DisplayHardwareSettingsSection {
    var compatibilitySummary: DiagnosticsCompatibilitySummary {
        DiagnosticsReportService.compatibilitySummary(
            displays: dimmingStore.displays,
            hardwareDevicesByID: Dictionary(uniqueKeysWithValues: hardwareStore.devices.map { ($0.displayID, $0) }),
            inputDevices: inputSwitchStore.connectedDevices(for: dimmingStore.displays),
            ddcDiagnostics: inputSwitchStore.ddcDiagnostics
        )
    }

    var showsExtendedResolutionsBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.settings.showsExtendedResolutions },
            set: { settingsStore.setShowsExtendedResolutions($0) }
        )
    }

    var mediaKeyFocusControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if focusedBrightnessFeatureIsAvailable {
                Toggle(
                    L10n.string("brightness.cursorFocus", "Helligkeitstasten folgen Cursor-Monitor"),
                    isOn: $dimmingStore.followsFocusedDisplayForBrightnessKeys
                )
                .toggleStyle(.switch)
                .help(L10n.string(
                    "brightness.cursorFocus.help",
                    "Die normalen Helligkeitstasten steuern den Monitor unter dem Cursor. Beim internen MacBook-Display lässt DisplayPilot macOS steuern."
                ))
            }

            if focusedVolumeFeatureIsAvailable {
                if hasHardwareVolumeTarget {
                    Toggle(
                        L10n.string("volume.cursorFocus", "Mac-Lautstärketasten an TV/Monitor unter dem Cursor senden"),
                        isOn: $inputSwitchStore.followsFocusedDisplayForVolumeKeys
                    )
                    .toggleStyle(.switch)
                    .help(L10n.string(
                        "volume.cursorFocus.help",
                        "Optionales Tastenrouting für die physischen Mac-Tasten Lauter, Leiser und Stumm. Das ändert nur TV-/Monitor-Audio über webOS oder DDC/CI, nicht die normale macOS-Systemlautstärke."
                    ))

                    Text(L10n.string(
                        "volume.cursorFocus.caption",
                        "Nur auf einem kompatiblen TV oder Monitor fängt DisplayPilot Lauter, Leiser und Stumm ab und sendet sie an dieses Gerät. Auf dem MacBook oder bei nicht unterstützten Monitoren bleiben die Tasten bei macOS."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Text(L10n.string(
                        "volume.cursorFocus.unavailable",
                        "Diese Option erscheint erst, wenn ein angeschlossener TV oder Monitor Lautstärke per webOS oder DDC/CI anbietet."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    var focusedBrightnessFeatureIsAvailable: Bool {
        DisplayPilotFeatureCatalog.isEnabled(
            .focusedBrightnessKeys,
            settings: settingsStore.settings
        )
    }

    var focusedVolumeFeatureIsAvailable: Bool {
        DisplayPilotFeatureCatalog.isEnabled(
            .focusedVolumeKeys,
            settings: settingsStore.settings
        )
    }

    var hasHardwareVolumeTarget: Bool {
        dimmingStore.displays.contains { display in
            inputSwitchStore.volumeControl(
                for: display,
                ddcControls: hardwareStore.ddcControls(for: display)
            )
            .usesHardware
        }
    }

    func device(for display: DimmableDisplay) -> DisplayHardwareDevice? {
        hardwareStore.devices.first { $0.id == DisplayHardwareStore.displayKey(for: display) }
    }

    func compatibility(at index: Int) -> DiagnosticsDisplayCompatibility? {
        let displays = compatibilitySummary.displays
        guard displays.indices.contains(index) else {
            return nil
        }

        return displays[index]
    }

    func probeHardware() {
        guard isFeatureEnabled else { return }
        inputSwitchStore.probeDDCBridge(displays: dimmingStore.displays)
        inputSwitchStore.refreshLGVolumeIfAvailable(for: dimmingStore.displays, force: true)
        hardwareStore.probeDDCControls(
            displays: dimmingStore.displays,
            scalingStore: scalingStore,
            inputSwitchStore: inputSwitchStore
        )
    }

    func refreshAll() {
        guard isFeatureEnabled else { return }
        if dimmingStore.displays.isEmpty {
            dimmingStore.refreshDisplays()
        }
        scalingStore.refresh(displays: dimmingStore.displays)
        inputSwitchStore.refreshLGVolumeIfAvailable(for: dimmingStore.displays)
        hardwareStore.refresh(
            displays: dimmingStore.displays,
            scalingStore: scalingStore,
            inputSwitchStore: inputSwitchStore
        )
    }
}
