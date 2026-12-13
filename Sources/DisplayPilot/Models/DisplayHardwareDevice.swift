import Foundation

struct DisplayHardwareDevice: Identifiable, Hashable, Sendable {
    let id: String
    let displayID: UInt32
    let name: String
    let subtitle: String
    let isBuiltIn: Bool
    let currentModeTitle: String
    let refreshRateTitle: String
    let scaleKindTitle: String
    let hdrStatusTitle: String
    let hdrMode: DisplayHDRMode
    let capabilities: [DisplayHardwareCapability]

    func capability(_ kind: DisplayCapability) -> DisplayHardwareCapability? {
        capabilities.first { $0.kind == kind }
    }
}

struct DisplayHardwareCapability: Identifiable, Codable, Hashable, Sendable {
    let kind: DisplayCapability
    let state: DisplayCapabilityState
    let backend: DisplayCapabilityBackend
    let detail: String

    var id: String { kind.rawValue }
}
