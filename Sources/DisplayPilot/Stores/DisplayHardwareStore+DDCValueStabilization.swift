import Foundation

extension DisplayHardwareStore {
    func stableMaximumValue(
        previous: UInt16?,
        returned: UInt16,
        feature: DDCVCPFeature
    ) -> UInt16 {
        let fallback = returned > 0 ? returned : previous ?? feature.defaultMaximum
        guard let previous,
              previous > 0,
              previous != feature.defaultMaximum,
              returned == feature.defaultMaximum
        else {
            return fallback
        }

        return previous
    }

    func stableCurrentValue(
        previous: UInt16?,
        previousMaximum: UInt16?,
        requested: UInt16,
        returned: UInt16,
        returnedMaximum: UInt16,
        confirmedMaximum: UInt16,
        feature: DDCVCPFeature
    ) -> UInt16 {
        guard feature.isSliderControl else {
            return returned
        }

        if returned == requested {
            return requested
        }

        let directTolerance = max(1, Int(confirmedMaximum) / 100)
        if abs(Int(returned) - Int(requested)) <= directTolerance {
            return requested
        }

        if let previous, previous == returned, requested != returned {
            return requested
        }

        guard let previousMaximum,
              previousMaximum > 0,
              confirmedMaximum == previousMaximum,
              returnedMaximum == feature.defaultMaximum,
              returnedMaximum > 0,
              returnedMaximum != previousMaximum,
              returned <= returnedMaximum
        else {
            return requested
        }

        let converted = UInt16((Double(returned) / Double(returnedMaximum) * Double(previousMaximum)).rounded())
        let tolerance = max(1, Int(previousMaximum) / 100)
        if abs(Int(converted) - Int(requested)) <= tolerance {
            return requested
        }

        return requested
    }
}
