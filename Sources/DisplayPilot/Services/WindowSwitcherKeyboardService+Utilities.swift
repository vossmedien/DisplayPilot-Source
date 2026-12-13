import AppKit
import CoreGraphics
import Foundation

extension WindowSwitcherKeyboardService {
    nonisolated func searchableCharacter(from event: CGEvent) -> String? {
        inputState.withLock { searchableCharacterLocked(from: event) }
    }

    // Called only within the callback-state critical section, for an active overlay.
    nonisolated func searchableCharacterLocked(from event: CGEvent) -> String? {
        guard inputState.settings.search.isEnabled,
              let characters = KeyboardLayoutCharacterTranslator.shared.characters(for: event),
              characters.count == 1
        else {
            return nil
        }

        let scalars = characters.unicodeScalars
        guard let scalar = scalars.first,
              CharacterSet.alphanumerics.union(.whitespaces).contains(scalar)
        else {
            return nil
        }

        return String(characters)
    }

    // Caller holds the state lock. No callback ever waits for this UI task.
    nonisolated func enqueueActionLocked(_ action: WindowSwitcherKeyboardState.Action) {
        let generation = inputState.generation
        inputState.pendingActions.append(.init(
            generation: generation, overlayID: inputState.overlayID, action: action
        ))
        guard inputState.drainGeneration == nil else { return }
        inputState.drainGeneration = generation
        scheduleActionDrain(generation: generation)
    }

    private nonisolated func scheduleActionDrain(generation: UInt64) {
        Task { @MainActor [weak self] in
            self?.drainActions(generation: generation)
        }
    }

    private func drainActions(generation: UInt64) {
        let batch = inputState.withLock { () -> [WindowSwitcherKeyboardState.PendingAction] in
            guard inputState.generation == generation, inputState.drainGeneration == generation else { return [] }
            let batch = inputState.pendingActions
            inputState.pendingActions = []
            return batch
        }
        for pending in batch {
            guard inputState.withLock({ inputState.generation == generation }) else { return }
            // MainActor serializes stop/presentation changes with delivery;
            // the callback lock is released before calling into the UI/store.
            perform(pending)
        }
        inputState.withLock {
            guard inputState.generation == generation, inputState.drainGeneration == generation else { return }
            if inputState.pendingActions.isEmpty {
                inputState.drainGeneration = nil
            } else {
                // A finite batch lets lifecycle/UI work run even while keys repeat.
                scheduleActionDrain(generation: generation)
            }
        }
    }

    private func perform(_ pending: WindowSwitcherKeyboardState.PendingAction) {
        let previous = deliveringAction
        deliveringAction = pending
        defer { deliveringAction = previous }
        switch pending.action {
        case .begin(let shortcut, let reverse): onBegin(shortcut, reverse)
        case .advance(let reverse): onAdvance(reverse)
        case .commit: onCommit()
        case .cancel: onCancel()
        case .command(let action): onAction(action)
        case .search(let character): onSearchCharacter(character)
        case .deleteSearchCharacter: onDeleteSearchCharacter()
        }
    }
}
