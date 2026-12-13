import Foundation

struct FocusedWindowToolAction: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case snap(WindowSnapAction)
        case undoLastChange
    }

    let kind: Kind
    let title: String
    let detail: String
    let symbolName: String
    let shortcut: AppHotKey?

    var id: String {
        switch kind {
        case .snap(let action):
            "snap-\(action.rawValue)"
        case .undoLastChange:
            "undo-last-change"
        }
    }

    static var recommended: [FocusedWindowToolAction] {
        [
            snap(.center, shortcut: .windowSnapCenter, detail: L10n.string(
                "windows.tool.center.detail",
                "Fokussiertes Fenster sauber auf dem aktuellen Display ausrichten."
            )),
            snap(.grow, shortcut: .windowSnapGrow, detail: L10n.string(
                "windows.tool.grow.detail",
                "Fenster um eine Stufe vergrößern, ohne den sichtbaren Bereich zu verlassen."
            )),
            snap(.shrink, shortcut: .windowSnapShrink, detail: L10n.string(
                "windows.tool.shrink.detail",
                "Fenster um eine Stufe verkleinern und um die aktuelle Mitte halten."
            )),
            snap(.nextDisplay, shortcut: .windowSnapNextDisplay, detail: L10n.string(
                "windows.tool.nextDisplay.detail",
                "Fenster auf das nächste sichtbare Display verschieben."
            )),
            snap(.previousDisplay, shortcut: .windowSnapPreviousDisplay, detail: L10n.string(
                "windows.tool.previousDisplay.detail",
                "Fenster auf das vorherige sichtbare Display verschieben."
            )),
            FocusedWindowToolAction(
                kind: .undoLastChange,
                title: L10n.string("windows.undo", "Rückgängig"),
                detail: L10n.string(
                    "windows.tool.undo.detail",
                    "Letzte DisplayPilot-Fensteränderung zurücknehmen."
                ),
                symbolName: "arrow.uturn.backward",
                shortcut: .windowUndoLastChange
            )
        ]
    }

    static func snap(
        _ action: WindowSnapAction,
        shortcut: AppHotKey,
        detail: String
    ) -> FocusedWindowToolAction {
        FocusedWindowToolAction(
            kind: .snap(action),
            title: action.title,
            detail: detail,
            symbolName: action.symbolName,
            shortcut: shortcut
        )
    }

    func isDisabled(isWorking: Bool, canUndo: Bool) -> Bool {
        if isWorking {
            return true
        }

        if kind == .undoLastChange {
            return !canUndo
        }

        return false
    }
}
