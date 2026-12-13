import Combine
import Foundation
import RecorderCore

extension RecorderProjectEditorStore {
    func split(at timeMs: Int64) throws {
        let checkpoint = now()
        try mutate(touchDocument: false) { candidate in
            try TimelineEditor.split(document: &candidate, at: timeMs, checkpointAt: checkpoint)
        }
    }

    func splitAtPlayhead() throws {
        try split(at: playheadMs)
    }

    func rippleDelete(_ range: MillisecondRange) throws {
        let checkpoint = now()
        try mutate(touchDocument: false) { candidate in
            try TimelineEditor.rippleDelete(document: &candidate, range: range, checkpointAt: checkpoint)
        }
    }

    func reorderLinkedGroups(_ orderedGroupIDs: [UUID]) throws {
        let checkpoint = now()
        try mutate(touchDocument: false) { candidate in
            try TimelineEditor.reorderLinkedGroups(
                document: &candidate,
                orderedGroupIDs: orderedGroupIDs,
                checkpointAt: checkpoint
            )
        }
    }

    func undo() throws {
        try requireEditingAccess()
        guard let current = document else { throw RecorderProjectEditorStoreError.projectNotLoaded }
        var candidateHistory = history
        guard var previous = candidateHistory.undo(current: current) else { return }
        touch(&previous, newerThan: current)
        do {
            try RecorderProjectValidator.validate(previous)
            history = candidateHistory
            commitRestoredDocument(previous)
        } catch {
            setFailure("Die Änderung konnte nicht rückgängig gemacht werden.")
            throw error
        }
    }

    func redo() throws {
        try requireEditingAccess()
        guard let current = document else { throw RecorderProjectEditorStoreError.projectNotLoaded }
        var candidateHistory = history
        guard var next = candidateHistory.redo(current: current) else { return }
        touch(&next, newerThan: current)
        do {
            try RecorderProjectValidator.validate(next)
            history = candidateHistory
            commitRestoredDocument(next)
        } catch {
            setFailure("Die Änderung konnte nicht wiederholt werden.")
            throw error
        }
    }

}
