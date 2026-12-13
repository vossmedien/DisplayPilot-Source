import AppKit
import CoreGraphics
import DisplayHardwareIPC
import Foundation

struct DDCInputSwitchingService: DDCControlling {
    struct DDCDisplayDescriptor: Sendable {
        let busIdentifier: String
        let vendorID: UInt32
        let productID: UInt32
        let serialNumber: UInt32
    }

    let bridgeClient: any DDCBridgeClient
    let displayDescriptorProvider: @Sendable (DisplayIdentity) -> DDCDisplayDescriptor?
    let directDescriptorProvider: @Sendable (CGDirectDisplayID, String) throws -> DDCDisplayDescriptor
    let probeSettleNanoseconds: UInt64

    init(
        bridgeClient: any DDCBridgeClient = XPCDDCBridgeClient(),
        displayDescriptorProvider: @escaping @Sendable (DisplayIdentity) -> DDCDisplayDescriptor? = DDCInputSwitchingService.defaultDescriptorForIdentity,
        directDescriptorProvider: @escaping @Sendable (CGDirectDisplayID, String) throws -> DDCDisplayDescriptor = DDCInputSwitchingService.defaultDescriptorForDisplayID,
        probeSettleNanoseconds: UInt64 = 520_000_000
    ) {
        self.bridgeClient = bridgeClient
        self.displayDescriptorProvider = displayDescriptorProvider
        self.directDescriptorProvider = directDescriptorProvider
        self.probeSettleNanoseconds = probeSettleNanoseconds
    }
}
