import Foundation

enum DisplayHDRMode: String, Codable, Hashable, Sendable {
    case unknown
    case sdr
    case availableInactive
    case active

    var isActive: Bool {
        self == .active
    }

    var isReadOnly: Bool {
        switch self {
        case .active, .availableInactive:
            true
        case .sdr, .unknown:
            false
        }
    }
}

struct DisplayHDRStatus: Equatable, Sendable {
    let currentHeadroom: Double?
    let potentialHeadroom: Double?

    var isSupported: Bool {
        guard let potentialHeadroom else {
            return false
        }

        return potentialHeadroom > 1.0
    }

    var isActive: Bool {
        guard let currentHeadroom else {
            return false
        }

        return currentHeadroom > 1.0
    }

    var capabilityState: DisplayCapabilityState {
        guard potentialHeadroom != nil else {
            return .unknown
        }

        return isSupported ? .supported : .unsupported
    }

    var mode: DisplayHDRMode {
        guard potentialHeadroom != nil else {
            return .unknown
        }

        if isActive {
            return .active
        }

        if isSupported {
            return .availableInactive
        }

        return .sdr
    }

    var title: String {
        switch mode {
        case .unknown:
            return L10n.string("hardware.hdr.unknown", "HDR unbekannt")
        case .active:
            return L10n.string("hardware.hdr.active", "HDR aktiv")
        case .availableInactive:
            return L10n.string("hardware.hdr.availableInactive", "HDR verfügbar · SDR aktiv")
        case .sdr:
            return L10n.string("hardware.hdr.sdr", "SDR")
        }
    }

    var detail: String {
        guard let potentialHeadroom else {
            return L10n.string("hardware.hdr.detail.unknown", "HDR/EDR-Status konnte für dieses Display nicht gelesen werden.")
        }

        guard isSupported else {
            return L10n.string("hardware.hdr.detail.sdr", "Dieses Display meldet keinen HDR/EDR-Headroom.")
        }

        let current = currentHeadroom ?? 1.0
        return L10n.format(
            "hardware.hdr.detail.headroom",
            "EDR-Headroom aktuell %.1fx, maximal %.1fx. macOS bietet keinen öffentlichen App-Schalter für den System-HDR-Toggle; ändere HDR bei Bedarf in den Display-Einstellungen.",
            current,
            potentialHeadroom
        )
    }
}
