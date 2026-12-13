import SwiftUI

extension HardwareDisplayRow {
    var sliderControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            brightnessSlider
            volumeSlider

            ForEach(sliderFeatures) { feature in
                let state = ddcControls.first { $0.feature == feature }
                HardwareValueSlider(
                    title: feature.title,
                    subtitle: subtitle(for: state),
                    value: state?.normalizedValue ?? 1,
                    isDisabled: state?.isWritable != true,
                    isWorking: isDDCWorkingID == DisplayHardwareStore.controlID(feature, display: display)
                ) { value in
                    onDDCControl(feature, value)
                }
            }
        }
    }

    @ViewBuilder
    var volumeSlider: some View {
        let presentation = volumeControl.presentation

        switch volumeControl.backend {
        case .system:
            HardwareValueSlider(
                title: presentation.title,
                subtitle: presentation.detail,
                value: volumeControl.value,
                isDisabled: false,
                isWorking: false,
                backendLabel: presentation.backendTitle,
                commitsContinuously: true,
                allowsInteractionWhileWorking: true,
                onChange: onSystemVolume
            )
        case .webOS:
            HardwareValueSlider(
                title: presentation.title,
                subtitle: presentation.detail,
                value: volumeControl.value,
                isDisabled: false,
                isWorking: isWebOSVolumeWorking,
                backendLabel: presentation.backendTitle,
                commitsContinuously: true,
                allowsInteractionWhileWorking: true,
                action: webOSMuteAction,
                onChange: onWebOSVolume
            )
        case .ddc(let state):
            HardwareValueSlider(
                title: presentation.title,
                subtitle: presentation.detail,
                value: state.normalizedValue,
                isDisabled: false,
                isWorking: isDDCWorkingID == DisplayHardwareStore.controlID(.audioVolume, display: display),
                backendLabel: presentation.backendTitle,
                commitsContinuously: true,
                allowsInteractionWhileWorking: true
            ) { value in
                onDDCControl(.audioVolume, value)
            }
        case .unavailable:
            HardwareValueSlider(
                title: presentation.title,
                subtitle: presentation.detail,
                value: volumeControl.value,
                isDisabled: true,
                isWorking: false,
                backendLabel: presentation.backendTitle,
                onChange: { _ in }
            )
        }
    }

    @ViewBuilder
    var brightnessSlider: some View {
        switch brightnessControl.backend {
        case .native(let value):
            HardwareValueSlider(
                title: L10n.string("hardware.nativeBrightness.title", "Display-Helligkeit"),
                subtitle: L10n.string(
                    "hardware.nativeBrightness.detail",
                    "Ändert die native macOS-Helligkeit dieses Displays."
                ),
                value: value,
                isDisabled: false,
                isWorking: isDDCWorkingID == DisplayHardwareStore.nativeBrightnessControlID(display: display),
                commitsContinuously: true,
                allowsInteractionWhileWorking: true,
                writeStatus: brightnessWriteStatus,
                onChange: onBrightness
            )
        case .ddc(let state):
            HardwareValueSlider(
                title: DDCVCPFeature.brightness.title,
                subtitle: subtitle(for: state),
                value: state.normalizedValue,
                isDisabled: false,
                isWorking: isDDCWorkingID == DisplayHardwareStore.controlID(.brightness, display: display),
                commitsContinuously: true,
                allowsInteractionWhileWorking: true,
                writeStatus: brightnessWriteStatus
            ) { value in
                onBrightness(value)
            }
        case .software(let value):
            HardwareValueSlider(
                title: L10n.string("hardware.brightness.software.short", "Software-Abdunklung"),
                subtitle: L10n.string(
                    "hardware.brightness.software.detail",
                    "Dunkelt per Overlay ab und kann den Mauszeiger sichtbar lassen. Für echte Helligkeit nutze native oder DDC/CI-Regler."
                ),
                value: value,
                isDisabled: false,
                isWorking: false,
                commitsContinuously: true,
                writeStatus: brightnessWriteStatus,
                onChange: onBrightness
            )
        }
    }

    var capabilityBadges: some View {
        let badgeKinds: [DisplayCapability] = [
            .scaling, .refreshRate, .hdr, .ddc, .brightness, .contrast, .volume, .inputSwitching, .power
        ]
        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 58), spacing: 5)],
            alignment: .leading,
            spacing: 5
        ) {
            ForEach(badgeKinds, id: \.self) { kind in
                HardwareCapabilityBadge(capability: device?.capability(kind) ?? fallbackCapability(kind))
            }
        }
    }

    var sliderFeatures: [DDCVCPFeature] {
        display.isBuiltIn ? [] : [.contrast]
    }

    var brightnessControl: DisplayBrightnessControl {
        DisplayBrightnessControl.resolve(
            nativeBrightness: nativeBrightness,
            ddcControls: ddcControls,
            softwareBrightness: softwareBrightness
        )
    }

    var webOSMuteAction: HardwareControlAction? {
        guard case .webOS = volumeControl.backend else {
            return nil
        }

        let isMuted = volumeControl.isMuted ?? false
        return HardwareControlAction(
            symbolName: isMuted ? "speaker.wave.2" : "speaker.slash",
            help: L10n.string(
                isMuted ? "hardware.volume.webOS.unmute.help" : "hardware.volume.webOS.mute.help",
                isMuted ? "LG Ton einschalten" : "LG stummschalten"
            ),
            isActive: isMuted,
            isDisabled: isWebOSVolumeWorking,
            action: { onWebOSMuted(!isMuted) }
        )
    }

    func subtitle(for state: DDCControlState?) -> String {
        guard let state else {
            return L10n.string(
                "hardware.ddc.notProbed",
                "Noch nicht geprüft. Hardware prüfen erkennt, ob dieser Monitor DDC/CI-Regler für Helligkeit, Input oder Power anbietet."
            )
        }

        return state.message ?? state.backend.title
    }

    func fallbackCapability(_ kind: DisplayCapability) -> DisplayHardwareCapability {
        DisplayHardwareCapability(
            kind: kind,
            state: .unknown,
            backend: .unknown,
            detail: L10n.string("hardware.capability.unknown", "Unbekannt")
        )
    }
}
