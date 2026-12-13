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
        id: "00000000-0000-4000-8000-000000000001",
        name: "MacBook",
        role: .builtIn
    )

    static let lg = DisplayIdentity(
        id: "00000000-0000-4000-8000-000000000002",
        name: "LG CX",
        role: .external
    )

    static let ultrawide = DisplayIdentity(
        id: "00000000-0000-4000-8000-000000000003",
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
