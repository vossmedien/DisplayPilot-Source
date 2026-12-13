import Foundation

struct DisplayHardwareIdentity: Codable, Equatable, Hashable, Sendable {
    let vendorID: UInt32
    let productID: UInt32
    let serialNumber: UInt32?
    let isBuiltIn: Bool
}
