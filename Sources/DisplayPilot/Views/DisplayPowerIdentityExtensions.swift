import Foundation

extension DimmableDisplay {
    var isLGDisplay: Bool {
        DisplayIdentity.knownIdentity(for: self) == .lg
    }

    var managedExternalDisplay: ManagedExternalDisplay? {
        if DisplayIdentity.knownIdentity(for: self) == .lg {
            return .lg
        }

        if DisplayIdentity.knownIdentity(for: self) == .ultrawide {
            return .ultrawide
        }

        return nil
    }
}

extension DisplayConnection {
    var managedExternalDisplay: ManagedExternalDisplay? {
        guard let persistentID else {
            return nil
        }

        if persistentID == DisplayIdentity.lg.id {
            return .lg
        }

        if persistentID == DisplayIdentity.ultrawide.id {
            return .ultrawide
        }

        return nil
    }
}
