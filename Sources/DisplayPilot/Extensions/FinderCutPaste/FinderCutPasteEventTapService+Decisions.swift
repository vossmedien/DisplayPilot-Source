import CoreGraphics
import Foundation

struct FinderCutPasteResolvedInput: Equatable, Sendable {
    let focus: FinderCutPasteFocusSnapshot
    let pasteboard: FinderCutPastePasteboardSnapshot
}

extension FinderCutPasteEventTapService {
    func resolveStableInput(
        for action: FinderCutPasteUserAction
    ) -> FinderCutPasteResolvedInput? {
        let first = resolveInput(for: action)
        guard deferredActionGate.token() != nil else { return nil }
        let second = resolveInput(for: action)
        return first == second ? second : nil
    }

    func applyResolvedAction(
        _ action: FinderCutPasteUserAction,
        resolved: FinderCutPasteResolvedInput,
        identifier: FinderCutPastePendingActionOwner.Identifier,
        gateToken: FinderCutPasteDeferredActionGate.Token
    ) {
        let didApply = deferredActionGate.performIfValid(gateToken) {
            applyWhileGateIsValid(
                action,
                resolved: resolved,
                identifier: identifier
            )
        }
        guard didApply else {
            replayPendingAction(identifier)
            coordinator.cancel()
            return
        }
    }

    private func applyWhileGateIsValid(
        _ action: FinderCutPasteUserAction,
        resolved: FinderCutPasteResolvedInput,
        identifier: FinderCutPastePendingActionOwner.Identifier
    ) {
        guard hasRequiredPermissions(),
              contextResolver.currentFinderProcessIdentifier() ==
                resolved.focus.finderProcessIdentifier,
              pasteboardReader.snapshot() == resolved.pasteboard
        else {
            replayPendingAction(identifier)
            coordinator.cancel()
            return
        }

        switch pendingActionOwner.claim(
            identifier,
            nowNanoseconds: clock.nowNanoseconds()
        ) {
        case .missing:
            coordinator.cancel()
        case .expired(let shortcut):
            postPassthrough(shortcut)
            coordinator.cancel()
        case .active(let shortcut):
            let stateBefore = coordinator.state
            let decision = coordinator.handle(
                action: action,
                focus: resolved.focus,
                pasteboard: resolved.pasteboard
            )
            logDecision(action: action, input: resolved, stateBefore: stateBefore, decision: decision)
            applyOwnedDecision(decision, shortcut: shortcut)
        }
    }

    private func resolveInput(for action: FinderCutPasteUserAction) -> FinderCutPasteResolvedInput {
        FinderCutPasteResolvedInput(
            focus: action == .cut || action == .paste
                ? contextResolver.focusedSnapshot()
                : .outsideFinder,
            pasteboard: pasteboardReader.snapshot()
        )
    }

    private func applyOwnedDecision(
        _ decision: FinderCutPasteDecision,
        shortcut: FinderCutPasteOriginalShortcut
    ) {
        switch decision {
        case .passThrough:
            postPassthrough(shortcut)
        case .synthesizeCopy:
            performCopy(fallback: shortcut)
        case .synthesizeMove:
            performMove(fallback: shortcut)
        }
    }

    private func postPassthrough(_ shortcut: FinderCutPasteOriginalShortcut) {
        LocalHealthMetricsStore.shared.increment(.finderPassthroughReplays)
        do {
            try shortcutPoster.postPassthrough(
                keyCode: shortcut.keyCode,
                flags: shortcut.flags
            )
        } catch {
            coordinator.cancel()
            DisplayPilotLog.app.error("Finder Cut & Paste could not replay original shortcut")
        }
    }

    func performCopy(fallback: FinderCutPasteOriginalShortcut?) {
        do {
            try shortcutPoster.postCopy()
            scheduleCopyConfirmation()
        } catch {
            coordinator.cancel()
            if let fallback { postPassthrough(fallback) }
            DisplayPilotLog.app.error("Finder Cut & Paste could not post Finder copy")
        }
    }

    func performMove(fallback: FinderCutPasteOriginalShortcut?) {
        defer { coordinator.finishMove() }
        do {
            try shortcutPoster.postMove()
        } catch {
            if let fallback { postPassthrough(fallback) }
            DisplayPilotLog.app.error("Finder Cut & Paste could not post Finder move")
        }
    }

    func scheduleCopyConfirmation() {
        let delays: [TimeInterval] = [0.02, 0.06, 0.14, 0.30]
        for (index, delay) in delays.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                let armed = self.coordinator.resolveFinderCopy(
                    self.pasteboardReader.snapshot(),
                    isFinalAttempt: index == delays.indices.last
                )
                guard armed,
                      let processIdentifier = self.contextResolver.currentFinderProcessIdentifier()
                else { return }
                Task { @MainActor in
                    ClipboardCutConfirmationFeedbackService.shared.confirm(
                        .finderArmed(processIdentifier: processIdentifier)
                    )
                }
            }
        }
    }

    private func logDecision(
        action: FinderCutPasteUserAction,
        input: FinderCutPasteResolvedInput,
        stateBefore: FinderCutPasteState,
        decision: FinderCutPasteDecision
    ) {
        let actionText = String(describing: action)
        let contextText = String(describing: input.focus.context)
        let stateText = String(describing: stateBefore)
        let decisionText = String(describing: decision)
        DisplayPilotLog.app.info(
            """
            Finder Cut & Paste action=\(actionText, privacy: .public) \
            context=\(contextText, privacy: .public) state=\(stateText, privacy: .public) \
            clipboardFiles=\(input.pasteboard.containsFileURLs, privacy: .public) \
            decision=\(decisionText, privacy: .public)
            """
        )
    }
}
