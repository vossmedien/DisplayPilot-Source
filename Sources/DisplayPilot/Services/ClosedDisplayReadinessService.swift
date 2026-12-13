import CoreGraphics
import Foundation
import IOKit.ps

struct ClosedDisplayReadinessService: ClosedDisplayReadinessChecking {
    func currentReadiness() async -> ClosedDisplayReadiness {
        await Task.detached(priority: .userInitiated) {
            let displays = Self.onlineDisplays()
            return ClosedDisplayReadiness(
                isMacLaptop: Self.isMacLaptop(),
                externalDisplayCount: displays.filter { CGDisplayIsBuiltin($0) == 0 }.count,
                isConnectedToExternalPower: Self.isConnectedToExternalPower()
            )
        }.value
    }

    private static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            return []
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else {
            return []
        }
        return Array(displays.prefix(Int(count)))
    }

    private static func isMacLaptop() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return false
        }

        return sources.contains { source in
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                return false
            }
            return description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }
    }

    private static func isConnectedToExternalPower() -> Bool {
        if IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() != nil {
            return true
        }

        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return false
        }

        return sources.contains { source in
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                return false
            }
            return description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        }
    }
}
