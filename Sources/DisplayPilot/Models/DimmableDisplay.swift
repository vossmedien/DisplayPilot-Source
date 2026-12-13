import CoreGraphics
import Foundation

struct DimmableDisplay: Identifiable, Hashable, Sendable {
    let id: UInt32
    let persistentID: String?
    let name: String
    let frame: CGRect
    let isBuiltIn: Bool
    let vendorID: UInt32?
    let productID: UInt32?

    init(
        id: UInt32,
        persistentID: String?,
        name: String,
        frame: CGRect,
        isBuiltIn: Bool,
        vendorID: UInt32? = nil,
        productID: UInt32? = nil
    ) {
        self.id = id
        self.persistentID = persistentID
        self.name = name
        self.frame = frame
        self.isBuiltIn = isBuiltIn
        self.vendorID = vendorID
        self.productID = productID
    }

    var isMirrored: Bool {
        CGDisplayIsInMirrorSet(id) != 0 || CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay
    }

    var isMirrorSecondary: Bool {
        CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay
    }

    var subtitle: String {
        let width = Int(frame.width.rounded())
        let height = Int(frame.height.rounded())
        if isBuiltIn {
            return L10n.format("display.subtitle.internal", "Intern · %dx%d", width, height)
        }

        return L10n.format("display.subtitle.external", "Extern · %dx%d", width, height)
    }

    func renamed(to name: String) -> DimmableDisplay {
        DimmableDisplay(
            id: id,
            persistentID: persistentID,
            name: name,
            frame: frame,
            isBuiltIn: isBuiltIn,
            vendorID: vendorID,
            productID: productID
        )
    }
}
