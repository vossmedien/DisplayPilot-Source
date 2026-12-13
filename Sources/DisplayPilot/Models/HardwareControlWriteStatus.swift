import Foundation

struct HardwareControlWriteStatus: Equatable, Sendable {
    let backendTitle: String
    let requestedValue: Double?
    let initialConfirmedValue: Double?
    let confirmedValue: Double?
    let message: String?
    let error: String?
    let isWorking: Bool

    var isVisible: Bool {
        isWorking || requestedValue != nil || confirmedValue != nil || error != nil
    }

    var hasConfirmedMismatch: Bool {
        guard !isWorking,
              error == nil,
              let requestedValue,
              let confirmedValue
        else {
            return false
        }

        return abs(requestedValue - confirmedValue) > 0.025
    }

    var summary: String {
        if let error, !error.isEmpty {
            return error
        }

        var parts = [backendTitle].filter { !$0.isEmpty }
        if isWorking {
            parts.append(L10n.string("hardware.writeStatus.setting", "Wird gesetzt"))
        }
        if let requestedValue {
            parts.append(Self.valueLabel("hardware.writeStatus.target", "Ziel %d%%", requestedValue))
        }
        if let confirmedValue {
            parts.append(Self.valueLabel("hardware.writeStatus.confirmed", "Bestätigt %d%%", confirmedValue))
        }
        if hasConfirmedMismatch {
            parts.append(L10n.string("hardware.writeStatus.mismatch", "Gerät meldet anderen Wert"))
        }
        if let message, !message.isEmpty {
            parts.append(message)
        }

        return parts.joined(separator: " · ")
    }

    private static func valueLabel(_ key: String, _ fallback: String, _ value: Double) -> String {
        L10n.format(key, fallback, Int((min(max(value, 0), 1) * 100).rounded()))
    }
}
