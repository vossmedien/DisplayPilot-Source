import SwiftUI

struct HardwareDisplayRow: View {
    let display: DimmableDisplay
    let device: DisplayHardwareDevice?
    let compatibility: DiagnosticsDisplayCompatibility?
    let softwareBrightness: Double
    let scalingOptions: [DisplayScaleOption]
    let currentScaleOption: DisplayScaleOption?
    let ddcControls: [DDCControlState]
    let nativeBrightness: Double?
    let brightnessWriteStatus: HardwareControlWriteStatus?
    let volumeControl: DisplayVolumeControl
    let isScalingDisabled: Bool
    let isDDCWorkingID: String?
    let isWebOSVolumeWorking: Bool
    let onBrightness: (Double) -> Void
    let onSystemVolume: (Double) -> Void
    let onWebOSVolume: (Double) -> Void
    let onWebOSMuted: (Bool) -> Void
    let onScale: (DisplayScaleOption) -> Void
    let onDDCControl: (DDCVCPFeature, Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            HardwareScalingSlider(
                options: scalingOptions,
                currentOption: currentScaleOption,
                isDisabled: isScalingDisabled
            ) { option in
                onScale(option)
            }

            if let hdrCapability = device?.capability(.hdr),
               hdrCapability.state != .unknown {
                HardwareHDRControl(
                    title: device?.hdrStatusTitle ?? L10n.string("hardware.hdr.unknown", "HDR unbekannt"),
                    mode: device?.hdrMode ?? .unknown,
                    capability: hdrCapability
                )
            }

            sliderControls
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: display.isBuiltIn ? "macbook" : "display")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 4) {
                Text(display.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text(statusLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                HardwareDisplayCompatibilityLine(compatibility: compatibility)
                HardwareControlSummaryGrid(device: device, fallback: fallbackCapability)
                capabilityBadges
            }

            Spacer()
        }
    }

    private var statusLine: String {
        guard let device else {
            return display.subtitle
        }

        return [
            device.currentModeTitle,
            device.scaleKindTitle,
            device.refreshRateTitle,
            device.hdrStatusTitle
        ].joined(separator: " · ")
    }

}
