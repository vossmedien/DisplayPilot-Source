import Foundation

extension WindowRecoveryService {
    func focusedWindowSpaceTargets() -> [WindowSpaceTransferItem] {
        guard isAccessibilityTrusted(prompt: false),
              windowSpaceController.isAvailable,
              let window = focusedWindow(),
              let windowID = windowSpaceController.windowID(for: window)
        else {
            return []
        }

        let currentReference = windowSpaceController.spaceReference(for: windowID)
        return windowSpaceController.availableSpaces().map { reference in
            WindowSpaceTransferItem(
                reference: reference,
                title: reference.displayName,
                isSelected: Self.sameSpace(reference, currentReference)
            )
        }
    }

    func moveFocusedWindow(toSpace reference: WindowSpaceReference) throws -> WindowSpaceMoveResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }
        guard let window = focusedWindow(),
              let windowID = windowSpaceController.windowID(for: window)
        else {
            return WindowSpaceMoveResult(reference: reference, outcome: .failed)
        }

        return WindowSpaceMoveResult(
            reference: reference,
            outcome: windowSpaceController.restore(windowID: windowID, to: reference)
        )
    }

    private static func sameSpace(
        _ lhs: WindowSpaceReference,
        _ rhs: WindowSpaceReference?
    ) -> Bool {
        guard let rhs, !lhs.isOnAllSpaces, !rhs.isOnAllSpaces else {
            return false
        }
        if let lhsID = lhs.managedSpaceID, let rhsID = rhs.managedSpaceID {
            return lhsID == rhsID
        }
        return lhs.stableIdentifier == rhs.stableIdentifier
    }
}
