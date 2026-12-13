import Foundation

extension DisplayCapability {
    var title: String {
        switch self {
        case .layout:
            L10n.string("hardware.capability.layout", "Layout")
        case .scaling:
            L10n.string("hardware.capability.scaling", "Skalierung")
        case .refreshRate:
            "Hz"
        case .hdr:
            "HDR"
        case .brightness:
            L10n.string("hardware.capability.brightness", "Helligkeit")
        case .contrast:
            L10n.string("hardware.capability.contrast", "Kontrast")
        case .volume:
            L10n.string("hardware.capability.volume", "Lautstärke")
        case .inputSwitching:
            L10n.string("hardware.capability.input", "Input")
        case .power:
            L10n.string("hardware.capability.power", "Power")
        case .ddc:
            "DDC/CI"
        case .webOS:
            "webOS"
        }
    }
}

enum DisplayCapabilityState: String, Codable, Sendable {
    case supported
    case unsupported
    case experimental
    case unavailable
    case unknown

    var title: String {
        switch self {
        case .supported:
            L10n.string("hardware.capability.supported", "Verfügbar")
        case .unsupported:
            L10n.string("hardware.capability.unsupported", "Nicht unterstützt")
        case .experimental:
            L10n.string("hardware.capability.experimental", "Experimentell")
        case .unavailable:
            L10n.string("hardware.capability.unavailable", "Nicht verfügbar")
        case .unknown:
            L10n.string("hardware.capability.unknown", "Unbekannt")
        }
    }
}

enum DisplayCapabilityBackend: String, Codable, Sendable {
    case macOS
    case coreGraphics
    case softwareDimming
    case ddcCI
    case webOS
    case wakeOnLAN
    case unsupported
    case unknown

    var title: String {
        switch self {
        case .macOS:
            "macOS"
        case .coreGraphics:
            "CoreGraphics"
        case .softwareDimming:
            L10n.string("hardware.backend.softwareDimming", "Software-Abdunklung")
        case .ddcCI:
            "DDC/CI"
        case .webOS:
            "webOS"
        case .wakeOnLAN:
            "Wake-on-LAN"
        case .unsupported:
            L10n.string("hardware.backend.unsupported", "Nicht unterstützt")
        case .unknown:
            L10n.string("hardware.backend.unknown", "Unbekannt")
        }
    }
}
