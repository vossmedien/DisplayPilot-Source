import Foundation

struct DisplayDevice: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String
    var persistentID: String?
    var name: String
    var kind: DisplayDeviceKind
    var capabilities: Set<DisplayCapability>
    var backendState: DisplayBackendState
}

enum DisplayDeviceKind: String, Codable, CaseIterable, Sendable {
    case builtIn
    case external
    case television
    case virtual
    case unknown
}

enum DisplayCapability: String, Codable, CaseIterable, Sendable {
    case layout
    case scaling
    case refreshRate
    case hdr
    case brightness
    case contrast
    case volume
    case inputSwitching
    case power
    case ddc
    case webOS
}

enum DisplayBackendState: String, Codable, CaseIterable, Sendable {
    case available
    case unavailable
    case permissionRequired
    case unsupported
    case unknown
}
