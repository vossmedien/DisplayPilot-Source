import AppKit
import CoreGraphics

extension DDCInputSwitchingService {
    func descriptor(for display: DisplayIdentity) -> DDCDisplayDescriptor? {
        displayDescriptorProvider(display)
    }

    func descriptor(for displayID: CGDirectDisplayID, displayName: String) throws -> DDCDisplayDescriptor {
        try directDescriptorProvider(displayID, displayName)
    }

    static func defaultDescriptorForIdentity(_ display: DisplayIdentity) -> DDCDisplayDescriptor? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            return nil
        }

        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displayIDs, &count) == .success else {
            return nil
        }

        for displayID in displayIDs.prefix(Int(count)) {
            guard defaultPersistentID(for: displayID) == display.id else {
                continue
            }

            return DDCDisplayDescriptor(
                busIdentifier: display.id,
                vendorID: CGDisplayVendorNumber(displayID),
                productID: CGDisplayModelNumber(displayID),
                serialNumber: CGDisplaySerialNumber(displayID)
            )
        }

        return nil
    }

    static func defaultDescriptorForDisplayID(
        _ displayID: CGDirectDisplayID,
        _ displayName: String
    ) throws -> DDCDisplayDescriptor {
        let descriptor = DDCDisplayDescriptor(
            busIdentifier: defaultPersistentID(for: displayID) ?? "display-\(displayID)",
            vendorID: CGDisplayVendorNumber(displayID),
            productID: CGDisplayModelNumber(displayID),
            serialNumber: CGDisplaySerialNumber(displayID)
        )

        guard descriptor.vendorID != 0, descriptor.productID != 0 else {
            throw InputSwitchError.ddcDisplayNotConnected(displayName)
        }

        return descriptor
    }

    static func displayKey(for display: DimmableDisplay) -> String {
        display.persistentID ?? "display-\(display.id)"
    }

    private static func defaultPersistentID(for displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid)
        else {
            return nil
        }

        return string as String
    }
}
