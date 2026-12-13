import Foundation

enum InputRoutingProfileRole: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case local
    case other

    var id: String { rawValue }
}

struct InputRoutingProfile: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var name: String
    var systemImage: String
    var deviceKind: WorkspaceProfileDeviceKind
    var sourceIDByDeviceID: [String: String]
    var isProtected: Bool

    var role: InputRoutingProfileRole? {
        InputRoutingProfileRole(rawValue: id)
    }

    func title(localDeviceName: String) -> String {
        switch role {
        case .local:
            name.isEmpty ? localDeviceName : name
        case .other, nil:
            name
        }
    }

    var symbolName: String {
        systemImage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? deviceKind.defaultSymbolName
            : systemImage
    }

    var deviceKindTitle: String {
        deviceKind.title
    }

    var isLocalDevice: Bool {
        id == Self.localID || deviceKind == .thisMac
    }

    var isQuickSwitchCandidate: Bool {
        switch deviceKind {
        case .thisMac, .secondMac, .computer, .custom:
            true
        case .gamingPC, .console, .mediaDevice:
            false
        }
    }

    func defaultSourceID(for device: DisplayInputDevice) -> String {
        if let role {
            return Self.defaultSourceID(for: device, role: role)
        }

        return Self.defaultSourceID(for: device, kind: deviceKind)
    }

    init(
        id: String,
        name: String,
        systemImage: String,
        deviceKind: WorkspaceProfileDeviceKind,
        sourceIDByDeviceID: [String: String],
        isProtected: Bool
    ) {
        self.id = id
        self.name = name
        self.systemImage = systemImage
        self.deviceKind = deviceKind
        self.sourceIDByDeviceID = sourceIDByDeviceID
        self.isProtected = isProtected
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case systemImage
        case deviceKind
        case sourceIDByDeviceID
        case isProtected
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? "profile-\(UUID().uuidString)"
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage) ?? "rectangle.connected.to.line.below"
        self.deviceKind = try container.decodeIfPresent(WorkspaceProfileDeviceKind.self, forKey: .deviceKind)
            ?? Self.defaultDeviceKind(forID: id, systemImage: systemImage)
        self.sourceIDByDeviceID = try container.decodeIfPresent([String: String].self, forKey: .sourceIDByDeviceID) ?? [:]
        self.isProtected = try container.decodeIfPresent(Bool.self, forKey: .isProtected) ?? false
    }
}

extension InputRoutingProfile {
    static let localID = InputRoutingProfileRole.local.rawValue
    static let otherID = InputRoutingProfileRole.other.rawValue
    static let secondMacID = otherID
    static let gamingPCID = "gaming-pc"
    static let consoleID = "console"
}
