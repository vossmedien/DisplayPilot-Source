import DisplayPilotPowerIPC
import Foundation
import IOKit.ps
import SystemConfiguration

enum PowerEnvironment {
    static func validate(owner: uid_t, allowsBattery: Bool) throws {
        var consoleUID = uid_t.max
        guard let user = SCDynamicStoreCopyConsoleUser(nil, &consoleUID, nil) as String?,
              user != "loginwindow", consoleUID == owner, owner >= 501
        else { throw PowerHelperFailure.userSessionEnded }
        let thermal = ProcessInfo.processInfo.thermalState
        guard thermal == .nominal || thermal == .fair else { throw PowerHelperFailure.thermalLimit }
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { throw PowerHelperFailure.unsupported }
        let batteries = sources.compactMap { source -> [String: Any]? in
            guard let value = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  value[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { return nil }
            return value
        }
        guard let battery = batteries.first else { throw PowerHelperFailure.notLaptop }
        guard let state = battery[kIOPSPowerSourceStateKey] as? String,
              state == kIOPSACPowerValue || state == kIOPSBatteryPowerValue,
              let capacity = battery[kIOPSCurrentCapacityKey] as? Int,
              let maximum = battery[kIOPSMaxCapacityKey] as? Int, maximum > 0
        else { throw PowerHelperFailure.unsupported }
        if state != kIOPSACPowerValue {
            guard allowsBattery else { throw PowerHelperFailure.batteryPermissionRequired }
            guard Double(capacity) / Double(maximum) * 100 > Double(PowerHelperLimits.minimumBatteryPercent) else {
                throw PowerHelperFailure.batteryLow
            }
        }
    }
}
