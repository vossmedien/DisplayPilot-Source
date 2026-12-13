import Foundation

enum DDCVCPFeature: UInt8, CaseIterable, Codable, Identifiable, Sendable {
    case brightness = 0x10
    case contrast = 0x12
    case audioVolume = 0x62
    case inputSource = 0x60
    case powerMode = 0xD6

    var id: UInt8 { rawValue }

    var title: String {
        switch self {
        case .brightness:
            L10n.string("hardware.ddc.brightness", "Hardware-Helligkeit")
        case .contrast:
            L10n.string("hardware.ddc.contrast", "Kontrast")
        case .audioVolume:
            L10n.string("hardware.ddc.volume", "Lautstärke")
        case .inputSource:
            L10n.string("hardware.ddc.input", "Input")
        case .powerMode:
            L10n.string("hardware.ddc.power", "Power")
        }
    }

    var symbolName: String {
        switch self {
        case .brightness:
            "sun.max"
        case .contrast:
            "circle.lefthalf.filled"
        case .audioVolume:
            "speaker.wave.2"
        case .inputSource:
            "cable.connector"
        case .powerMode:
            "powerplug"
        }
    }

    var defaultMaximum: UInt16 {
        switch self {
        case .brightness, .contrast, .audioVolume:
            100
        case .inputSource, .powerMode:
            UInt16.max
        }
    }

    var isSliderControl: Bool {
        switch self {
        case .brightness, .contrast, .audioVolume:
            true
        case .inputSource, .powerMode:
            false
        }
    }

    var permitsReversibleWriteProbe: Bool {
        switch self {
        case .brightness, .contrast, .audioVolume:
            true
        case .inputSource, .powerMode:
            false
        }
    }
}

enum DDCCapabilityState: String, Codable, Sendable {
    case readable
    case writableConfirmed
    case flaky
    case quarantined
    case unsupported
    case temporarilyUnavailable

    var presentationState: DisplayCapabilityState {
        switch self {
        case .writableConfirmed:
            .supported
        case .readable, .flaky:
            .experimental
        case .quarantined, .temporarilyUnavailable:
            .unavailable
        case .unsupported:
            .unsupported
        }
    }

    init(legacyPresentationState state: DisplayCapabilityState) {
        switch state {
        case .supported:
            self = .writableConfirmed
        case .experimental:
            self = .readable
        case .unavailable:
            self = .temporarilyUnavailable
        case .unsupported:
            self = .unsupported
        case .unknown:
            self = .flaky
        }
    }
}

struct DDCFeatureValue: Equatable, Sendable {
    let feature: DDCVCPFeature
    let currentValue: UInt16
    let maximumValue: UInt16

    var normalizedValue: Double {
        guard maximumValue > 0 else {
            return 0
        }

        return min(max(Double(currentValue) / Double(maximumValue), 0), 1)
    }
}

struct DDCControlState: Identifiable, Equatable, Sendable {
    let feature: DDCVCPFeature
    let capability: DDCCapabilityState
    var backend: DisplayCapabilityBackend
    var currentValue: UInt16?
    var maximumValue: UInt16?
    var message: String?

    var id: String { String(feature.rawValue) }
    var state: DisplayCapabilityState { capability.presentationState }

    var isWritable: Bool {
        capability == .writableConfirmed
    }

    init(
        feature: DDCVCPFeature,
        capability: DDCCapabilityState,
        backend: DisplayCapabilityBackend,
        currentValue: UInt16?,
        maximumValue: UInt16?,
        message: String?
    ) {
        self.feature = feature
        self.capability = capability
        self.backend = backend
        self.currentValue = currentValue
        self.maximumValue = maximumValue
        self.message = message
    }

    init(
        feature: DDCVCPFeature,
        state: DisplayCapabilityState,
        backend: DisplayCapabilityBackend,
        currentValue: UInt16?,
        maximumValue: UInt16?,
        message: String?
    ) {
        self.init(
            feature: feature,
            capability: DDCCapabilityState(legacyPresentationState: state),
            backend: backend,
            currentValue: currentValue,
            maximumValue: maximumValue,
            message: message
        )
    }

    var normalizedValue: Double {
        guard let currentValue, let maximumValue, maximumValue > 0 else {
            return 1
        }

        return min(max(Double(currentValue) / Double(maximumValue), 0), 1)
    }

    var valueTitle: String {
        guard let currentValue else {
            return L10n.string("hardware.value.unknown", "Unbekannt")
        }

        guard let maximumValue, maximumValue > 0, feature.isSliderControl else {
            return String(format: "0x%02X", currentValue)
        }

        return "\(Int((normalizedValue * 100).rounded()))%"
    }
}
