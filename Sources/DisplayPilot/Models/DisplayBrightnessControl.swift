import Foundation

struct DisplayBrightnessControl: Equatable, Sendable {
    enum Backend: Equatable, Sendable {
        case native(Double)
        case ddc(DDCControlState)
        case software(Double)
    }

    let backend: Backend

    static func resolve(
        nativeBrightness: Double?,
        ddcControls: [DDCControlState],
        softwareBrightness: Double
    ) -> DisplayBrightnessControl {
        if let nativeBrightness {
            return DisplayBrightnessControl(backend: .native(nativeBrightness))
        }

        if let ddcBrightness = ddcControls.first(where: { state in
            state.feature == .brightness &&
                state.isWritable &&
                state.hasReadableSliderValue
        }) {
            return DisplayBrightnessControl(backend: .ddc(ddcBrightness))
        }

        return DisplayBrightnessControl(backend: .software(softwareBrightness))
    }

    var usesHardware: Bool {
        switch backend {
        case .native, .ddc:
            true
        case .software:
            false
        }
    }

    var presentation: DisplayBrightnessControlPresentation {
        switch backend {
        case .native:
            DisplayBrightnessControlPresentation(
                title: L10n.string("hardware.nativeBrightness.title", "Display-Helligkeit"),
                detail: L10n.string(
                    "hardware.nativeBrightness.detail",
                    "Ändert die native macOS-Helligkeit dieses Displays."
                ),
                backendTitle: L10n.string("hardware.nativeBrightness.short", "Hardware"),
                isNativeHardware: true
            )
        case .ddc(let state):
            DisplayBrightnessControlPresentation(
                title: DDCVCPFeature.brightness.title,
                detail: state.message ?? state.backend.title,
                backendTitle: state.backend.title,
                isNativeHardware: true
            )
        case .software:
            DisplayBrightnessControlPresentation(
                title: L10n.string("hardware.brightness.software.short", "Software-Abdunklung"),
                detail: L10n.string(
                    "hardware.brightness.software.detail",
                    "Dunkelt per Overlay ab und kann den Mauszeiger sichtbar lassen. Für echte Helligkeit nutze native oder DDC/CI-Regler."
                ),
                backendTitle: L10n.string("hardware.backend.softwareDimming", "Software-Abdunklung"),
                isNativeHardware: false
            )
        }
    }

    var value: Double {
        switch backend {
        case .native(let value), .software(let value):
            min(max(value, 0), 1)
        case .ddc(let state):
            state.normalizedValue
        }
    }
}

private extension DDCControlState {
    var hasReadableSliderValue: Bool {
        guard feature.isSliderControl,
              currentValue != nil,
              let maximumValue,
              maximumValue > 0
        else {
            return false
        }

        return true
    }
}

struct DisplayBrightnessControlPresentation: Equatable, Sendable {
    let title: String
    let detail: String
    let backendTitle: String
    let isNativeHardware: Bool
}
