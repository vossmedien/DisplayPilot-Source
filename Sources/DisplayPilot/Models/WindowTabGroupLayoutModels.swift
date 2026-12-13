import Foundation

struct WindowTabGroupLayoutRestoreResult: Equatable, Sendable {
    var restoredGroups = 0
    var missingGroups = 0
    var failedGroups = 0
    var revealedWindows = 0
    var unavailableWindows = 0
    var movedBetweenSpaces = 0
    var unresolvedSpaces = 0
    var didApplySnapshot = false

    var succeeded: Bool {
        failedGroups == 0
    }

    var message: String {
        guard didApplySnapshot else {
            return L10n.string(
                "windows.layout.stacks.legacy",
                "Dieses ältere Layout verändert vorhandene Fensterstapel nicht."
            )
        }
        return L10n.format(
            "windows.layout.stacks.result",
            "%d Stapel wiederhergestellt, %d nicht verfügbar, %d fehlgeschlagen.",
            restoredGroups,
            missingGroups,
            failedGroups
        )
    }
}

@MainActor
protocol WindowTabGroupLayoutManaging: AnyObject {
    func captureGroupsForWindowLayout() -> [WindowTabGroup]
    func cancelPendingWindowLayoutRestore()
    func restoreGroupsFromWindowLayout(
        _ groups: [WindowTabGroup],
        includesWindowTabGroups: Bool
    ) async -> WindowTabGroupLayoutRestoreResult
}

extension WindowTabGroupLayoutManaging {
    func cancelPendingWindowLayoutRestore() {}
}
