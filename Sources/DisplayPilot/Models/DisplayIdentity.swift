import Foundation

struct DisplayIdentity: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let role: DisplayRole

    func renamed(to name: String) -> DisplayIdentity {
        DisplayIdentity(id: id, name: name, role: role)
    }
}

struct DisplayHardwareSignature: Hashable, Sendable {
    let vendorID: UInt32
    let productID: UInt32
}

enum DisplayRole: String, Hashable, Sendable {
    case builtIn
    case external
}

extension DisplayIdentity {
    static let builtIn = DisplayIdentity(
        id: "37D8832A-2D66-02CA-B9F7-8F30A301B230",
        name: "MacBook",
        role: .builtIn
    )

    static let lg = DisplayIdentity(
        id: "2B041E93-C54B-4233-A608-125E2507379B",
        name: "LG CX",
        role: .external
    )

    static let ultrawide = DisplayIdentity(
        id: "3C043449-F740-41DC-BF32-75CAA0EACBB1",
        name: "34 Zoll",
        role: .external
    )

    static let known: [DisplayIdentity] = [.builtIn, .lg, .ultrawide]

    static let lgHardwareSignature = DisplayHardwareSignature(vendorID: 0x1E6D, productID: 0x83CD)
    static let ultrawideHardwareSignature = DisplayHardwareSignature(vendorID: 0x4D67, productID: 0x3418)

    static func identity(forPersistentID persistentID: String) -> DisplayIdentity? {
        known.first { $0.id.caseInsensitiveCompare(persistentID) == .orderedSame }
    }

    static func identity(forVendorID vendorID: UInt32, productID: UInt32) -> DisplayIdentity? {
        let signature = DisplayHardwareSignature(vendorID: vendorID, productID: productID)
        if signature == lgHardwareSignature {
            return .lg
        }

        if signature == ultrawideHardwareSignature {
            return .ultrawide
        }

        return nil
    }

    static func knownIdentity(for display: DimmableDisplay) -> DisplayIdentity? {
        if let persistentID = display.persistentID,
           let identity = identity(forPersistentID: persistentID) {
            return identity
        }

        if let vendorID = display.vendorID,
           let productID = display.productID,
           let identity = identity(forVendorID: vendorID, productID: productID) {
            return identity
        }

        return display.isBuiltIn ? .builtIn : nil
    }

    static func identity(for display: DimmableDisplay) -> DisplayIdentity {
        if let knownIdentity = knownIdentity(for: display) {
            return knownIdentity.renamed(to: display.name)
        }

        return DisplayIdentity(
            id: display.persistentID ?? "display-\(display.id)",
            name: display.name,
            role: display.isBuiltIn ? .builtIn : .external
        )
    }
}
