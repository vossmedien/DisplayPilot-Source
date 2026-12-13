import Foundation

extension InputRoutingProfile {
    static func defaultProfiles(
        localDeviceName: String,
        localSourceIDByDeviceID: [String: String] = defaultSourceIDs(role: .local),
        otherSourceIDByDeviceID: [String: String] = defaultSourceIDs(role: .other)
    ) -> [InputRoutingProfile] {
        [
            InputRoutingProfile(
                id: localID,
                name: localDeviceName,
                systemImage: "laptopcomputer",
                deviceKind: .thisMac,
                sourceIDByDeviceID: localSourceIDByDeviceID,
                isProtected: true
            )
        ]
    }

    static func generatedTemplateProfiles(
        otherSourceIDByDeviceID: [String: String] = defaultSourceIDs(role: .other)
    ) -> [InputRoutingProfile] {
        [
            InputRoutingProfile(
                id: otherID,
                name: L10n.string("input.profile.secondMac", "Zweiter Mac"),
                systemImage: "desktopcomputer",
                deviceKind: .secondMac,
                sourceIDByDeviceID: otherSourceIDByDeviceID,
                isProtected: false
            ),
            InputRoutingProfile(
                id: gamingPCID,
                name: L10n.string("input.profile.gamingPC", "Gaming-PC"),
                systemImage: "desktopcomputer",
                deviceKind: .gamingPC,
                sourceIDByDeviceID: defaultSourceIDs(kind: .gamingPC),
                isProtected: false
            ),
            InputRoutingProfile(
                id: consoleID,
                name: L10n.string("input.profile.console", "Konsole"),
                systemImage: "gamecontroller",
                deviceKind: .console,
                sourceIDByDeviceID: defaultSourceIDs(kind: .console),
                isProtected: false
            )
        ]
    }

    static func defaultSourceIDs(role: InputRoutingProfileRole) -> [String: String] {
        [
            DisplayInputDevice.lgWebOS.id: defaultSourceID(for: .lgWebOS, role: role),
            DisplayInputDevice.ultrawideDDC.id: defaultSourceID(for: .ultrawideDDC, role: role)
        ]
    }

    static func defaultSourceIDs(kind: WorkspaceProfileDeviceKind) -> [String: String] {
        [
            DisplayInputDevice.lgWebOS.id: defaultSourceID(for: .lgWebOS, kind: kind),
            DisplayInputDevice.ultrawideDDC.id: defaultSourceID(for: .ultrawideDDC, kind: kind)
        ]
    }

    static func defaultDeviceKind(forID id: String, systemImage: String) -> WorkspaceProfileDeviceKind {
        if id == localID {
            return .thisMac
        }
        if id == otherID {
            return .secondMac
        }
        if id == gamingPCID || systemImage == "pc" {
            return .gamingPC
        }
        if id == consoleID || systemImage == "gamecontroller" {
            return .console
        }
        if systemImage == "appletv" || systemImage == "sparkles.tv" {
            return .mediaDevice
        }
        return .computer
    }

    static func defaultSourceID(for device: DisplayInputDevice, role: InputRoutingProfileRole) -> String {
        switch role {
        case .local:
            return device.sources.first?.id ?? ""
        case .other:
            return device.sources.dropFirst().first?.id ?? device.sources.first?.id ?? ""
        }
    }

    static func defaultSourceID(for device: DisplayInputDevice, kind: WorkspaceProfileDeviceKind) -> String {
        switch kind {
        case .thisMac:
            return device.sources.first?.id ?? ""
        case .secondMac, .computer, .custom:
            return device.sources.dropFirst().first?.id ?? device.sources.first?.id ?? ""
        case .gamingPC:
            return device.sources.dropFirst(2).first?.id ?? device.sources.dropFirst().first?.id ?? device.sources.first?.id ?? ""
        case .console, .mediaDevice:
            return device.sources.last?.id ?? ""
        }
    }
}
