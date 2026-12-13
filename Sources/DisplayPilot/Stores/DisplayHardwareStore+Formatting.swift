import AppKit
import Foundation

@MainActor
extension DisplayHardwareStore {
    func refreshRateSummary(_ refreshRates: [Double]) -> String {
        guard !refreshRates.isEmpty else {
            return L10n.string("hardware.refresh.unknown", "Hz unbekannt")
        }

        return refreshRates
            .map { "\(Int($0.rounded())) Hz" }
            .joined(separator: " / ")
    }

    func scaleKindTitle(for option: DisplayScaleOption?) -> String {
        guard let option else {
            return L10n.string("hardware.scaleKind.unknown", "Skalierung unbekannt")
        }

        return option.isHiDPIScaledMode
            ? L10n.string("hardware.scaleKind.hidpi", "HiDPI")
            : L10n.string("hardware.scaleKind.lowdpi", "LowDPI")
    }

    func hdrStatus(for display: DimmableDisplay) -> DisplayHDRStatus {
        guard let screen = NSScreen.screens.first(where: { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }

            return number.uint32Value == display.id
        }) else {
            return DisplayHDRStatus(currentHeadroom: nil, potentialHeadroom: nil)
        }

        return DisplayHDRStatus(
            currentHeadroom: screen.maximumExtendedDynamicRangeColorComponentValue,
            potentialHeadroom: screen.maximumPotentialExtendedDynamicRangeColorComponentValue
        )
    }
}
