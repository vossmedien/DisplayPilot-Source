import Foundation

enum ClosedDisplayRequirement: String, CaseIterable, Equatable, Sendable {
    case macLaptop
    case externalDisplay
    case externalPower
}

struct ClosedDisplayReadiness: Equatable, Sendable {
    let isMacLaptop: Bool
    let externalDisplayCount: Int
    let isConnectedToExternalPower: Bool

    var missingRequirements: [ClosedDisplayRequirement] {
        var result: [ClosedDisplayRequirement] = []
        if !isMacLaptop { result.append(.macLaptop) }
        if externalDisplayCount == 0 { result.append(.externalDisplay) }
        if !isConnectedToExternalPower { result.append(.externalPower) }
        return result
    }

    var isReady: Bool {
        missingRequirements.isEmpty
    }
}
