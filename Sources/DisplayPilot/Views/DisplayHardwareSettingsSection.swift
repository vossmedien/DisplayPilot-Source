import SwiftUI

struct DisplayHardwareSettingsSection: View {
    @ObservedObject var hardwareStore: DisplayHardwareStore
    @ObservedObject var dimmingStore: DimmingStore
    @ObservedObject var scalingStore: DisplayScalingStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var adaptiveDisplayStore: AdaptiveDisplayStore
    let isFeatureEnabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if !isFeatureEnabled {
                StatusMessageView(
                    message: L10n.string(
                        "hardware.featureDisabled",
                        "Display-Steuerung ist im Funktionsbaukasten deaktiviert. Einstellungen und erkannte Daten bleiben erhalten; Regler und Hardware-Prüfungen sind pausiert."
                    ),
                    style: .warning,
                    showsCopyButton: false
                )
            }

            AdaptiveDisplaySettingsCard(store: adaptiveDisplayStore, displays: dimmingStore.displays)
                .id(DisplayPilotFeatureID.adaptiveDisplay.rawValue)

            Toggle(L10n.string("scaling.showExtended", "Erweiterte Auflösungen"), isOn: showsExtendedResolutionsBinding)
                .id(DisplayPilotFeatureID.extendedResolutions.rawValue)
                .toggleStyle(.switch)
                .help(L10n.string(
                    "scaling.showExtended.help",
                    "Zeigt auch Modi, die macOS in den Standard-Displays-Einstellungen normalerweise ausblendet."
                ))

            mediaKeyFocusControls
                .id(DisplayPilotFeatureID.focusedBrightnessKeys.rawValue)

            if dimmingStore.displays.isEmpty {
                Text(L10n.string("display.error.noDisplays", "Keine Displays gefunden."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HardwareCompatibilityStrip(
                    summary: compatibilitySummary,
                    isProbing: hardwareStore.isProbingDDCControls || inputSwitchStore.isProbingDDC,
                    onProbe: probeHardware
                )

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(dimmingStore.displays.enumerated()), id: \.element.id) { index, display in
                        HardwareDisplayRow(
                            display: display,
                            device: device(for: display),
                            compatibility: compatibility(at: index),
                            softwareBrightness: dimmingStore.visualBrightness(for: display.id),
                            scalingOptions: scalingStore.scaleOptions(
                                for: display,
                                includesExtendedResolutions: settingsStore.settings.showsExtendedResolutions
                            ),
                            currentScaleOption: scalingStore.currentOption(for: display),
                            ddcControls: hardwareStore.ddcControls(for: display),
                            nativeBrightness: hardwareStore.nativeBrightness(for: display),
                            brightnessWriteStatus: hardwareStore.brightnessWriteStatus(for: display),
                            volumeControl: inputSwitchStore.volumeControl(
                                for: display,
                                ddcControls: hardwareStore.ddcControls(for: display)
                            ),
                            isScalingDisabled: scalingStore.isWorking,
                            isDDCWorkingID: hardwareStore.workingControlID,
                            isWebOSVolumeWorking: inputSwitchStore.isWorkingLGVolume,
                            onBrightness: { value in
                                adaptiveDisplayStore.userSetBrightness(value, for: display)
                            },
                            onSystemVolume: { value in
                                inputSwitchStore.setSystemVolume(value)
                            },
                            onWebOSVolume: { value in
                                inputSwitchStore.setLGVolume(value)
                            },
                            onWebOSMuted: { isMuted in
                                inputSwitchStore.setLGMuted(isMuted)
                            },
                            onScale: { option in
                                scalingStore.apply(option, to: display) {
                                    refreshAll()
                                }
                            },
                            onDDCControl: { feature, value in
                                hardwareStore.setDDCControl(feature, normalizedValue: value, for: display)
                            }
                        )

                        if index < dimmingStore.displays.count - 1 {
                            Divider()
                                .padding(.vertical, 10)
                        }
                    }
                }
            }

            if let message = hardwareStore.lastMessage {
                StatusMessageView(message: message, style: .info, showsCopyButton: false)
            }

            if let error = hardwareStore.lastError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .disabled(!isFeatureEnabled)
        .onAppear {
            if isFeatureEnabled {
                refreshAll()
            }
        }
    }

    private var header: some View {
        HStack {
            SectionHeader(title: L10n.string("hardware.title", "Displays & Hardware"), systemImage: "display.and.arrow.down")

            Spacer()

            Button {
                probeHardware()
            } label: {
                if hardwareStore.isProbingDDCControls || inputSwitchStore.isProbingDDC {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label(L10n.string("hardware.probe", "Hardware prüfen"), systemImage: "waveform.path.ecg")
                }
            }
            .buttonStyle(.glass)
            .disabled(
                !isFeatureEnabled || hardwareStore.isProbingDDCControls || inputSwitchStore.isProbingDDC
            )
            .help(L10n.string("hardware.probe.help", "Liest DDC/CI-Capabilities und aktuelle Hardwarewerte, soweit der Monitor das erlaubt."))
        }
    }

}
