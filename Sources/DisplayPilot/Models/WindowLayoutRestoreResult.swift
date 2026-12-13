import Foundation

struct WindowLayoutRestoreResult: Equatable, Sendable {
    let restoredWindows: Int
    let missingWindows: Int
    let skippedWindows: Int
    let movedBetweenSpaces: Int
    let unresolvedSpaces: Int
    /// Apps whose saved monitor is not connected; their windows stay where they are.
    let appsWithoutDisplay: [String]
    /// Lay-out items that had no live window in this pass. Used for the bounded
    /// follow-up pass while applications are still launching.
    let missingItemIDs: [String]
    /// Matched windows the user minimized. They keep their state; setting a
    /// frame for them would be a silent, invisible change.
    let minimizedWindows: Int
    /// Exact item coverage per pass, so follow-up passes count every saved
    /// window once instead of adding the restored windows again.
    let restoredItemIDs: [String]
    let minimizedItemIDs: [String]
    let skippedItemIDs: [String]

    init(
        restoredWindows: Int,
        missingWindows: Int,
        skippedWindows: Int,
        movedBetweenSpaces: Int = 0,
        unresolvedSpaces: Int = 0,
        appsWithoutDisplay: [String] = [],
        missingItemIDs: [String] = [],
        minimizedWindows: Int = 0,
        restoredItemIDs: [String] = [],
        minimizedItemIDs: [String] = [],
        skippedItemIDs: [String] = []
    ) {
        self.restoredWindows = restoredWindows
        self.missingWindows = missingWindows
        self.skippedWindows = skippedWindows
        self.movedBetweenSpaces = movedBetweenSpaces
        self.unresolvedSpaces = unresolvedSpaces
        self.appsWithoutDisplay = appsWithoutDisplay
        self.missingItemIDs = missingItemIDs
        self.minimizedWindows = minimizedWindows
        self.restoredItemIDs = restoredItemIDs
        self.minimizedItemIDs = minimizedItemIDs
        self.skippedItemIDs = skippedItemIDs
    }

    var message: String {
        guard !appsWithoutDisplay.isEmpty else { return countsMessage }
        return [
            countsMessage,
            L10n.format(
                "windows.layout.restore.displayMissing",
                "Monitor nicht verbunden für: %@.",
                appsWithoutDisplay.joined(separator: ", ")
            )
        ].joined(separator: " ")
    }

    private var countsMessage: String {
        if restoredWindows == 0,
           missingWindows == 0,
           skippedWindows == 0,
           unresolvedSpaces == 0 {
            return L10n.string("windows.layout.restore.none", "Keine Fenster im Layout")
        }

        if missingWindows > 0 || skippedWindows > 0 || unresolvedSpaces > 0 {
            return L10n.format(
                "windows.layout.restore.partialSpaces",
                "%d Fenster wiederhergestellt, %d nicht gefunden, %d übersprungen, %d Space-Zuordnungen nicht verfügbar",
                restoredWindows,
                missingWindows,
                skippedWindows,
                unresolvedSpaces
            )
        }

        if movedBetweenSpaces > 0 {
            return L10n.format(
                "windows.layout.restore.withSpaces",
                "%d Fenster wiederhergestellt, %d davon auf ihre Spaces zurückgesetzt",
                restoredWindows,
                movedBetweenSpaces
            )
        }

        return L10n.plural(
            "windows.layout.restore.count",
            count: restoredWindows,
            zero: "Keine Fenster wiederhergestellt",
            one: "Ein Fenster wiederhergestellt",
            other: "%d Fenster wiederhergestellt"
        )
    }
}
