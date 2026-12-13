import Foundation

extension DisplayStore {
    nonisolated static func logSummary(for snapshot: DisplaySnapshot) -> String {
        let onlineExternalCount = snapshot.onlineExternalDisplayKeys.count
        let activeExternalCount = snapshot.activeExternalDisplayKeys.count
        let activeDisplayCount = snapshot.displays.filter(\.isWorkspaceActive).count
        return "activeDisplays=\(activeDisplayCount) activeExternal=\(activeExternalCount)/\(onlineExternalCount) state=\(stateLogID(snapshot.state))"
    }

    nonisolated static func successMessage(
        for preset: DisplayPreset,
        snapshot: DisplaySnapshot
    ) -> String? {
        switch preset.kind {
        case .workspace(.builtInOnly):
            L10n.string("display.apply.builtInOnly.done", "Nur das MacBook-Display ist aktiv.")
        case .workspace(.all):
            L10n.format(
                "display.apply.all.done",
                "%d Displays sind aktiv.",
                snapshot.displays.filter(\.isWorkspaceActive).count
            )
        case .workspace:
            L10n.format(
                "display.apply.partial.done",
                "%d externe Displays sind aktiv.",
                snapshot.activeExternalDisplayKeys.count
            )
        case .displaySet:
            L10n.format(
                "display.apply.displaySet.done",
                "%d externe Displays sind aktiv.",
                snapshot.activeExternalDisplayKeys.count
            )
        }
    }

    nonisolated static func validationError(
        for preset: DisplayPreset,
        snapshot: DisplaySnapshot
    ) -> String? {
        switch preset.kind {
        case .workspace(.builtInOnly):
            return builtInSingleDisplayValidationError(snapshot: snapshot)
        case .workspace(.all):
            return allDisplaysValidationError(snapshot: snapshot)
        case .workspace:
            return nil
        case .displaySet(let selection):
            return displaySetValidationError(selection: selection, snapshot: snapshot)
        }
    }

    nonisolated static func singleDisplaySuccessMessage(
        displayID: UInt32,
        snapshot: DisplaySnapshot
    ) -> String? {
        let displayName = displayName(displayID: displayID, snapshot: snapshot)
        return L10n.format(
            "display.apply.single.done",
            "%@ ist die einzige Arbeitsfläche.",
            displayName
        )
    }

    nonisolated static func singleDisplayValidationError(
        displayID: UInt32,
        snapshot: DisplaySnapshot
    ) -> String? {
        guard snapshot.activeDisplayIDs == [displayID], !snapshot.hasMirroredDisplays else {
            return L10n.format(
                "display.apply.single.mismatch",
                "macOS meldet nicht den erwarteten Zielmonitor als einzig aktives Display. Erwartet: %u, aktiv: %@.",
                displayID,
                snapshot.activeDisplayIDs.sorted().map(String.init).joined(separator: ", ")
            )
        }

        return nil
    }

    nonisolated static func builtInSingleDisplaySuccessMessage(snapshot: DisplaySnapshot) -> String? {
        let builtInID = snapshot.displays.first(where: \.isBuiltIn)?.displayID
        return singleDisplaySuccessMessage(displayID: builtInID ?? 0, snapshot: snapshot)
    }

    nonisolated static func builtInDisplayActionSuccessMessage(snapshot: DisplaySnapshot) -> String? {
        if snapshot.activeExternalDisplayKeys.isEmpty {
            return builtInSingleDisplaySuccessMessage(snapshot: snapshot)
        }

        return L10n.string(
            "display.apply.builtInOnly.bestEffort",
            "Fenster werden auf das MacBook geholt. macOS hat die Display-Umschaltung blockiert."
        )
    }

    nonisolated static func builtInSingleDisplayValidationError(snapshot: DisplaySnapshot) -> String? {
        guard let builtInID = snapshot.displays.first(where: \.isBuiltIn)?.displayID else {
            return L10n.string(
                "display.apply.builtInOnly.missing",
                "macOS meldet kein internes MacBook-Display."
            )
        }

        return singleDisplayValidationError(displayID: builtInID, snapshot: snapshot)
    }

    private nonisolated static func displayName(displayID: UInt32, snapshot: DisplaySnapshot) -> String {
        guard let display = snapshot.displays.first(where: { $0.displayID == displayID }) else {
            return L10n.format("display.unnamed", "Display %u", displayID)
        }

        return display.isBuiltIn
            ? L10n.string("display.builtIn.short", "MacBook")
            : L10n.format("display.unnamed", "Display %u", display.displayID)
    }

    private nonisolated static func stateLogID(_ state: DisplayLayoutState) -> String {
        switch state {
        case .unknown:
            "unknown"
        case .builtInMirrored:
            "builtInOnly"
        case .builtInAndLG:
            "builtInAndLG"
        case .builtInAndUltrawide:
            "builtInAndUltrawide"
        case .extended:
            "extended"
        case .partial(let activeDisplayCount, let totalExternalDisplayCount):
            "partial:\(activeDisplayCount)/\(totalExternalDisplayCount)"
        }
    }

    private nonisolated static func allDisplaysValidationError(snapshot: DisplaySnapshot) -> String? {
        let onlineExternalCount = snapshot.onlineExternalDisplayKeys.count
        let activeExternalCount = snapshot.activeExternalDisplayKeys.count
        guard !snapshot.isAllConnectedDisplaysExtended else {
            return nil
        }

        return L10n.format(
            "display.apply.all.mismatch",
            "%d von %d externen Displays sind als unabhängige Arbeitsflächen aktiv. Spiegelung oder überlappende Anordnungen sind für ‚Alle Displays‘ nicht zulässig.",
            activeExternalCount,
            onlineExternalCount
        )
    }

    private nonisolated static func displaySetValidationError(
        selection: DisplaySelection,
        snapshot: DisplaySnapshot
    ) -> String? {
        let requestedOnlineKeys = selection.activeDisplayKeys.intersection(snapshot.onlineExternalDisplayKeys)
        let actualKeys = snapshot.activeExternalDisplayKeys
        let builtInIsIndependentlyActive = snapshot.displays.contains { $0.isBuiltIn && $0.isWorkspaceActive }
        guard requestedOnlineKeys != actualKeys || !builtInIsIndependentlyActive || snapshot.hasMirroredDisplays else {
            return nil
        }

        let mismatchCount = requestedOnlineKeys.symmetricDifference(actualKeys).count
        return L10n.format(
            "display.apply.displaySet.mismatch",
            "%d Displays entsprechen nicht dem gewählten Set. Spiegelung ist für Display-Sets nicht zulässig.",
            mismatchCount
        )
    }
}
