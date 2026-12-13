import Foundation

extension DisplayHardwareStore {
    func nativeBrightnessMessage(
        displayName: String,
        requestedValue: Double,
        confirmedValue: Double
    ) -> String {
        let requestedPercent = Self.brightnessPercent(requestedValue)
        let confirmedPercent = Self.brightnessPercent(confirmedValue)
        guard requestedPercent != confirmedPercent,
              abs(requestedValue - confirmedValue) >= 0.015
        else {
            return L10n.format(
                "hardware.nativeBrightness.applied",
                "Display-Helligkeit für %@ gesetzt.",
                displayName
            )
        }

        return L10n.format(
            "hardware.nativeBrightness.appliedWithReadback",
            "Display-Helligkeit für %@ gesetzt: Ziel %d%%, bestätigt %d%%.",
            displayName,
            requestedPercent,
            confirmedPercent
        )
    }

    static func brightnessPercent(_ value: Double) -> Int {
        Int((min(max(value, 0), 1) * 100).rounded())
    }
}
