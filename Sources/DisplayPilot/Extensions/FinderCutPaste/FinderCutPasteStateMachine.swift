import Foundation

enum FinderCutPasteState: Equatable, Sendable {
    case idle
    case awaitingFinderCopy(initialChangeCount: Int)
    case armed(changeCount: Int)
    case moving
}

enum FinderCutPasteFocusContext: String, Equatable, Sendable {
    case finderContent
    case editableText
    case outsideFinder
    case unknown
}

enum FinderCutPasteUserAction: Equatable, Sendable {
    case cut
    case paste
    case copy
    case escape
    case other
}

enum FinderCutPasteDecision: Equatable, Sendable {
    case passThrough
    case synthesizeCopy
    case synthesizeMove
}

private struct FinderCutPasteCutIntent: Equatable, Sendable {
    let initialChangeCount: Int
    let expectedFileSet: FinderCutPasteFileSetDigest
    let finderProcessIdentifier: pid_t
    let focusFingerprint: FinderCutPasteFocusFingerprint
    let createdAtNanoseconds: UInt64
}

private struct FinderCutPasteTransactionToken: Equatable, Sendable {
    let pasteboardGeneration: Int
    let fileSetDigest: FinderCutPasteFileSetDigest
    let finderProcessIdentifier: pid_t
    let focusFingerprint: FinderCutPasteFocusFingerprint
    let createdAtNanoseconds: UInt64

    func rebindingFocus(
        _ fingerprint: FinderCutPasteFocusFingerprint
    ) -> FinderCutPasteTransactionToken {
        FinderCutPasteTransactionToken(
            pasteboardGeneration: pasteboardGeneration,
            fileSetDigest: fileSetDigest,
            finderProcessIdentifier: finderProcessIdentifier,
            focusFingerprint: fingerprint,
            createdAtNanoseconds: createdAtNanoseconds
        )
    }

    func matches(
        pasteboard: FinderCutPastePasteboardSnapshot,
        focus: FinderCutPasteFocusSnapshot,
        nowNanoseconds: UInt64,
        timeToLiveNanoseconds: UInt64
    ) -> Bool {
        pasteboard.changeCount == pasteboardGeneration &&
            pasteboard.fileSetDigest == fileSetDigest &&
            focus.context == .finderContent &&
            focus.finderProcessIdentifier == finderProcessIdentifier &&
            focus.fingerprint == focusFingerprint &&
            FinderCutPasteTime.isWithin(
                now: nowNanoseconds,
                start: createdAtNanoseconds,
                duration: timeToLiveNanoseconds
            )
    }
}

struct FinderCutPasteStateMachine: Sendable {
    private enum Phase: Equatable, Sendable {
        case idle
        case awaiting(FinderCutPasteCutIntent)
        case armed(FinderCutPasteTransactionToken)
        case moving
    }

    private var phase: Phase = .idle

    var state: FinderCutPasteState {
        switch phase {
        case .idle: .idle
        case .awaiting(let intent): .awaitingFinderCopy(
            initialChangeCount: intent.initialChangeCount
        )
        case .armed(let token): .armed(changeCount: token.pasteboardGeneration)
        case .moving: .moving
        }
    }

    mutating func beginCut(
        pasteboard: FinderCutPastePasteboardSnapshot,
        focus: FinderCutPasteFocusSnapshot,
        nowNanoseconds: UInt64
    ) -> Bool {
        guard focus.isSecureFinderContent,
              let processIdentifier = focus.finderProcessIdentifier,
              let fingerprint = focus.fingerprint,
              let selectionDigest = focus.selectionDigest
        else { return false }
        phase = .awaiting(FinderCutPasteCutIntent(
            initialChangeCount: pasteboard.changeCount,
            expectedFileSet: selectionDigest,
            finderProcessIdentifier: processIdentifier,
            focusFingerprint: fingerprint,
            createdAtNanoseconds: nowNanoseconds
        ))
        return true
    }

    mutating func resolveFinderCopy(
        _ snapshot: FinderCutPastePasteboardSnapshot,
        nowNanoseconds: UInt64,
        copyWindowNanoseconds: UInt64,
        isFinalAttempt: Bool
    ) -> Bool {
        guard case .awaiting(let intent) = phase else { return false }
        guard FinderCutPasteTime.isWithin(
            now: nowNanoseconds,
            start: intent.createdAtNanoseconds,
            duration: copyWindowNanoseconds
        ) else {
            phase = .idle
            return false
        }
        let (expectedGeneration, generationOverflow) = intent.initialChangeCount
            .addingReportingOverflow(1)
        guard !generationOverflow,
              snapshot.changeCount == expectedGeneration
        else {
            if snapshot.changeCount != intent.initialChangeCount { phase = .idle }
            if isFinalAttempt { phase = .idle }
            return false
        }
        guard snapshot.fileSetDigest == intent.expectedFileSet,
              let digest = snapshot.fileSetDigest
        else {
            phase = .idle
            return false
        }
        phase = .armed(FinderCutPasteTransactionToken(
            pasteboardGeneration: snapshot.changeCount,
            fileSetDigest: digest,
            finderProcessIdentifier: intent.finderProcessIdentifier,
            focusFingerprint: intent.focusFingerprint,
            createdAtNanoseconds: intent.createdAtNanoseconds
        ))
        return true
    }

    mutating func beginMove(
        _ snapshot: FinderCutPastePasteboardSnapshot,
        focus: FinderCutPasteFocusSnapshot,
        nowNanoseconds: UInt64,
        timeToLiveNanoseconds: UInt64
    ) -> Bool {
        guard case .armed(let token) = phase,
              let destinationFingerprint = focus.fingerprint
        else {
            phase = .idle
            return false
        }
        let destinationToken = token.rebindingFocus(destinationFingerprint)
        guard destinationToken.matches(
            pasteboard: snapshot,
            focus: focus,
            nowNanoseconds: nowNanoseconds,
            timeToLiveNanoseconds: timeToLiveNanoseconds
        ) else {
            phase = .idle
            return false
        }
        phase = .moving
        return true
    }

    mutating func observePasteboard(
        _ snapshot: FinderCutPastePasteboardSnapshot,
        nowNanoseconds: UInt64,
        copyWindowNanoseconds: UInt64
    ) {
        switch phase {
        case .awaiting(let intent) where snapshot.changeCount != intent.initialChangeCount:
            _ = resolveFinderCopy(
                snapshot,
                nowNanoseconds: nowNanoseconds,
                copyWindowNanoseconds: copyWindowNanoseconds,
                isFinalAttempt: false
            )
        case .armed(let token) where
            snapshot.changeCount != token.pasteboardGeneration ||
                snapshot.fileSetDigest != token.fileSetDigest:
            phase = .idle
        default:
            break
        }
    }

    mutating func expire(
        nowNanoseconds: UInt64,
        copyWindowNanoseconds: UInt64,
        timeToLiveNanoseconds: UInt64
    ) {
        switch phase {
        case .awaiting(let intent):
            if !FinderCutPasteTime.isWithin(
                now: nowNanoseconds,
                start: intent.createdAtNanoseconds,
                duration: copyWindowNanoseconds
            ) { phase = .idle }
        case .armed(let token):
            if !FinderCutPasteTime.isWithin(
                now: nowNanoseconds,
                start: token.createdAtNanoseconds,
                duration: timeToLiveNanoseconds
            ) { phase = .idle }
        default:
            break
        }
    }

    mutating func finishMove() {
        if case .moving = phase { phase = .idle }
    }

    mutating func cancel() {
        phase = .idle
    }
}
