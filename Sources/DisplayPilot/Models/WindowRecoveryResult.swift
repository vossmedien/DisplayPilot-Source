import Foundation

struct WindowRecoveryResult: Equatable, Sendable {
    let movedWindows: Int
    let inspectedWindows: Int

    var message: String {
        if movedWindows == 0 {
            if inspectedWindows == 0 {
                return L10n.string("windows.recover.noneFound", "Keine verschiebbaren Fenster gefunden.")
            }

            return L10n.format(
                "windows.recover.noneVisible",
                "%d Fenster geprüft, alle liegen bereits auf sichtbaren Displays.",
                inspectedWindows
            )
        }

        return L10n.plural(
            "windows.recover.count",
            count: movedWindows,
            zero: "Keine Fenster zurückgeholt",
            one: "Ein Fenster zurückgeholt",
            other: "%d Fenster zurückgeholt"
        )
    }
}

struct WindowRestoreResult: Equatable, Sendable {
    let restoredWindows: Int
    let missingWindows: Int

    var message: String {
        if restoredWindows == 0, missingWindows == 0 {
            return L10n.string("windows.restore.none", "Keine gespeicherten Fensterpositionen")
        }

        if missingWindows > 0 {
            return L10n.format(
                "windows.restore.partial",
                "%d Fenster zurückgeschickt, %d nicht mehr gefunden",
                restoredWindows,
                missingWindows
            )
        }

        return L10n.plural(
            "windows.restore.result.count",
            count: restoredWindows,
            zero: "Keine Fenster zurückgeschickt",
            one: "Ein Fenster zurückgeschickt",
            other: "%d Fenster zurückgeschickt"
        )
    }
}

struct WindowSnapResult: Equatable, Sendable {
    let action: WindowSnapAction
    let didMove: Bool

    var message: String {
        didMove
            ? L10n.format("windows.snap.done", "Fenster auf %@ gesetzt.", action.title)
            : L10n.string("windows.snap.none", "Kein fokussiertes Fenster gefunden.")
    }
}

struct WindowMoveResult: Equatable, Sendable {
    let displayID: String
    let didMove: Bool

    var message: String {
        didMove
            ? L10n.string("windows.move.done", "Fokussiertes Fenster wurde auf das Display verschoben.")
            : L10n.string("windows.move.none", "Kein fokussiertes Fenster oder Ziel-Display gefunden.")
    }
}

struct WindowSpaceMoveResult: Equatable, Sendable {
    let reference: WindowSpaceReference
    let outcome: WindowSpaceRestoreOutcome

    var message: String {
        switch outcome {
        case .moved:
            L10n.format(
                "windows.space.move.done",
                "Fokussiertes Fenster auf %@ verschoben.",
                reference.displayName
            )
        case .unchanged:
            L10n.format(
                "windows.space.move.unchanged",
                "Das Fenster befindet sich bereits auf %@.",
                reference.displayName
            )
        case .targetUnavailable:
            L10n.string(
                "windows.space.move.unavailable",
                "Der gewählte Space ist nicht mehr verfügbar."
            )
        case .unsupported:
            L10n.string(
                "windows.space.move.unsupported",
                "Diese macOS-Version unterstützt das direkte Verschieben zwischen Spaces nicht."
            )
        case .failed:
            L10n.string(
                "windows.space.move.failed",
                "Das fokussierte Fenster konnte nicht auf den gewählten Space verschoben werden."
            )
        }
    }
}

struct WindowUndoResult: Equatable, Sendable {
    let didRestore: Bool
    let missingWindow: Bool

    var message: String {
        if didRestore {
            return L10n.string("windows.undo.done", "Fensterposition zurückgesetzt.")
        }

        if missingWindow {
            return L10n.string("windows.undo.missing", "Das ursprüngliche Fenster ist nicht mehr verfügbar.")
        }

        return L10n.string("windows.undo.none", "Keine Fensteränderung zum Rückgängigmachen vorhanden.")
    }
}

struct WindowSnapPresetResult: Equatable, Sendable {
    let preset: WindowSnapPreset
    let didApply: Bool

    var message: String {
        didApply
            ? L10n.format("windows.customSnap.applied", "Fensterposition angewendet: %@.", preset.displayName)
            : L10n.string("windows.snap.none", "Kein fokussiertes Fenster gefunden.")
    }
}

enum WindowSnapAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case topLeftQuarter
    case topRightQuarter
    case bottomLeftQuarter
    case bottomRightQuarter
    case leftThird
    case centerThird
    case rightThird
    case leftTwoThirds
    case rightTwoThirds
    case topThird
    case middleThird
    case bottomThird
    case topTwoThirds
    case bottomTwoThirds
    case center
    case grow
    case shrink
    case maximize
    case almostMaximize
    case maximizeWidth
    case maximizeHeight
    case nextDisplay
    case previousDisplay
    case cycleHalves
    case cycleThirds
    case cycleVerticalThirds
    case cycleTwoThirds
    case cycleQuarters

    var id: String { rawValue }
}
