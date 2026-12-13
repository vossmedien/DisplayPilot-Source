import CoreGraphics
import Foundation

extension NativeDisplayClient {
    func externalDisplayTargets() -> [ManagedExternalDisplay: DisplayTarget] {
        let onlineDisplays = (try? onlineDisplayIDs()) ?? []
        return Dictionary(uniqueKeysWithValues: ManagedExternalDisplay.allCases.compactMap { display in
            // macOS can assign a new UUID to the same monitor (other port or
            // adapter); the vendor/product signature still identifies it.
            guard let displayID = onlineDisplays.first(where: { persistentID(for: $0) == display.identity.id })
                ?? onlineDisplays.first(where: {
                    CGDisplayIsBuiltin($0) == 0 && DisplayIdentity.identity(
                        forVendorID: CGDisplayVendorNumber($0),
                        productID: CGDisplayModelNumber($0)
                    ) == display.identity
                })
            else {
                return nil
            }

            return (
                display,
                DisplayTarget(
                    id: displayID,
                    width: nil,
                    height: nil,
                    refreshRate: nil,
                    origin: CGDisplayBounds(displayID).origin
                )
            )
        })
    }
}
