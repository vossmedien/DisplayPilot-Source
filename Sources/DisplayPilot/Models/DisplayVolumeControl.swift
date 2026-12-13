import Foundation

struct DisplayVolumeControl: Equatable, Sendable {
    enum Backend: Equatable, Sendable {
        case system(value: Double?)
        case webOS(value: Double?, isMuted: Bool?)
        case ddc(DDCControlState)
        case unavailable(DDCControlState?)
    }

    let backend: Backend

    static func resolve(
        usesSystemVolume: Bool = false,
        systemVolume: Double? = nil,
        usesWebOS: Bool,
        webOSVolume: Double?,
        webOSMuted: Bool?,
        ddcControls: [DDCControlState]
    ) -> DisplayVolumeControl {
        if usesSystemVolume {
            return DisplayVolumeControl(backend: .system(value: systemVolume))
        }

        if usesWebOS {
            return DisplayVolumeControl(backend: .webOS(value: webOSVolume, isMuted: webOSMuted))
        }

        let ddcVolume = ddcControls.first { $0.feature == .audioVolume }
        if let ddcVolume, ddcVolume.isWritable {
            return DisplayVolumeControl(backend: .ddc(ddcVolume))
        }

        return DisplayVolumeControl(backend: .unavailable(ddcVolume))
    }

    var value: Double {
        switch backend {
        case .system(let value):
            min(max(value ?? 1, 0), 1)
        case .webOS(let value, _):
            min(max(value ?? 1, 0), 1)
        case .ddc(let state):
            state.normalizedValue
        case .unavailable(let state):
            state?.normalizedValue ?? 1
        }
    }

    var isMuted: Bool? {
        switch backend {
        case .system:
            nil
        case .webOS(_, let isMuted):
            isMuted
        case .ddc, .unavailable:
            nil
        }
    }

    var usesHardware: Bool {
        switch backend {
        case .webOS, .ddc:
            true
        case .system, .unavailable:
            false
        }
    }

    var isControllable: Bool {
        switch backend {
        case .system, .webOS, .ddc:
            true
        case .unavailable:
            false
        }
    }

    var presentation: DisplayVolumeControlPresentation {
        switch backend {
        case .system:
            return DisplayVolumeControlPresentation(
                title: L10n.string("hardware.volume.system.title", "Mac-Lautstärke"),
                detail: L10n.string(
                    "hardware.volume.system.detail",
                    "Ändert die macOS-Systemlautstärke des aktuellen Standard-Ausgabegeräts."
                ),
                backendTitle: DisplayCapabilityBackend.macOS.title,
                isNativeHardware: false
            )
        case .webOS:
            return DisplayVolumeControlPresentation(
                title: L10n.string("hardware.volume.webOS.title", "TV-Lautstärke"),
                detail: L10n.string(
                    "hardware.volume.webOS.nativeDetail",
                    "Native TV-Lautstärke per LG webOS. Das ändert den Fernseher selbst, nicht die macOS-Systemlautstärke."
                ),
                backendTitle: DisplayCapabilityBackend.webOS.title,
                isNativeHardware: true
            )
        case .ddc(let state):
            return DisplayVolumeControlPresentation(
                title: DDCVCPFeature.audioVolume.title,
                detail: state.message ?? L10n.string(
                    "hardware.volume.ddc.nativeDetail",
                    "Native Monitor-Lautstärke per DDC/CI VCP 0x62."
                ),
                backendTitle: state.backend.title,
                isNativeHardware: true
            )
        case .unavailable(let state):
            let detail = state?.message ?? L10n.string(
                state == nil ? "hardware.volume.notProbed.detail" : "hardware.volume.unavailable.detail",
                state == nil
                    ? "Noch nicht geprüft. Hardware prüfen erkennt, ob dieser Monitor native Lautstärke anbietet."
                    : "Keine native Monitor-Lautstärke bestätigt. Die macOS-Systemlautstärke bleibt unverändert."
            )
            return DisplayVolumeControlPresentation(
                title: DDCVCPFeature.audioVolume.title,
                detail: detail,
                backendTitle: state?.backend.title ?? DisplayCapabilityBackend.unknown.title,
                isNativeHardware: false
            )
        }
    }
}

struct DisplayVolumeControlPresentation: Equatable, Sendable {
    let title: String
    let detail: String
    let backendTitle: String
    let isNativeHardware: Bool
}
