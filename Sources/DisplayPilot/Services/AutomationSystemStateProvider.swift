import CoreWLAN
import Foundation
import IOKit.ps

enum AutomationSystemStateProvider {
    static func currentSSID() -> String? {
        CWWiFiClient.shared().interface()?.ssid()?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func currentPowerSource() -> AutomationPowerSource? {
        guard let unmanaged = IOPSCopyPowerSourcesInfo() else { return nil }
        let info = unmanaged.takeRetainedValue()
        guard let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return nil }
        return source == (kIOPSACPowerValue as String) ? .externalPower : .battery
    }
}
