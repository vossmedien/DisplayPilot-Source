import Foundation

enum DefaultsKey {
    static let settings = "displayPilot.settings.v1"
    static let legacyAlwaysAwakeEnabled = "displayPilot.alwaysAwake.isEnabled"
    static let legacyDisplayNamePrefix = "displayPilot.displayName."
    static let legacyVisualBrightnessPrefix = "displayPilot.visualBrightness."
    static let legacyFollowsFocusedDisplay = "displayPilot.brightness.followsFocusedDisplayForBrightnessKeys"
    static let legacyShowsExtendedResolutions = "displayPilot.scaling.showExtendedResolutions"
    static let legacyLGHost = "displayPilot.input.lgHost"
    static let legacyLGClientKey = "displayPilot.input.lgClientKey"
    static let legacyLGMACAddress = "displayPilot.input.lgMACAddress"
    static let legacyLGUsesSecureWebSocket = "displayPilot.input.lgUsesSecureWebSocket"
    static let legacyUltrawideUsesPhysicalPower = "displayPilot.power.ultrawideUsesPhysicalPower"
    static let legacyUltrawidePhysicalPowerStrategy = "displayPilot.power.ultrawidePhysicalPowerStrategy"
    static let legacyPowerStateByTargetID = "displayPilot.power.stateByTargetID"

    static func legacyRoutingProfiles(localDeviceID: String) -> String {
        "displayPilot.input.routingProfiles.\(localDeviceID)"
    }

    static func legacyLocalSourceIDs(localDeviceID: String) -> String {
        "displayPilot.input.localSourceIDByDeviceID.\(localDeviceID)"
    }

    static func legacyOtherSourceIDs(localDeviceID: String) -> String {
        "displayPilot.input.otherSourceIDByDeviceID.\(localDeviceID)"
    }
}
