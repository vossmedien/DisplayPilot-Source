import Foundation

extension DisplayHardwareStore {
    static func sliderValue(_ normalizedValue: Double, maximumValue: UInt16) -> UInt16 {
        let clampedValue = min(max(normalizedValue, 0), 1)
        return UInt16((clampedValue * Double(maximumValue)).rounded())
    }

    static func ddcWriteValue(
        _ normalizedValue: Double,
        maximumValue: UInt16?,
        feature: DDCVCPFeature
    ) -> UInt16 {
        let writeMaximum = maximumValue.flatMap { $0 > 0 ? $0 : nil } ?? feature.defaultMaximum
        return sliderValue(normalizedValue, maximumValue: writeMaximum)
    }
}
