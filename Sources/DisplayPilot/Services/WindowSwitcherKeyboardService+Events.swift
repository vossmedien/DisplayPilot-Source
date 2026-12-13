import Carbon.HIToolbox
import CoreGraphics
import Dispatch

extension WindowSwitcherKeyboardService {
    nonisolated func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        let result: Unmanaged<CGEvent>? = inputState.withLock {
            guard inputState.acceptsEvents else { return Unmanaged.passUnretained(event) }
            inputState.health.lastEventReceivedAt = now()
            return routeEventLocked(type: type, event: event)
        }
        inputDiagnostics.recordCallback(
            .windowSwitcher, type: type, startedAt: startedAt,
            keyboard: InputKeyEventObservation.read(type: type, event: event, forwarded: result != nil)
        )
        return result
    }

    private nonisolated func routeEventLocked(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Recovery and OS health belong to this worker's tap instance.
            // While the tap was disabled, the modifier release that closes the
            // overlay may have been lost; an overlay left "open" would swallow
            // every later shortcut (e.g. ⌘Space). Reconcile with the keyboard.
            if inputState.isOverlayActive,
               !WindowSwitcherShortcutMatcher.containsRequiredModifiers(
                   CGEventSource.flagsState(.combinedSessionState), carbonModifiers: requiredModifiersLocked
               ) {
                finishOverlayLocked(consumingPendingShortcutKeyUps: true, action: .cancel)
            }
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .keyDown:
            return handleKeyDownLocked(event)
        case .keyUp:
            return handleKeyUpLocked(event)
        case .flagsChanged:
            return handleFlagsChangedLocked(event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    nonisolated func handleKeyDown(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        inputState.withLock {
            guard inputState.acceptsEvents else { return Unmanaged.passUnretained(event) }
            return handleKeyDownLocked(event)
        }
    }

    private nonisolated func handleKeyDownLocked(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags

        if inputState.preparedShortcuts.contains(where: { $0.shortcut.keyCode == keyCode }) {
            if let match = WindowSwitcherShortcutMatcher.match(
                keyCode: keyCode, flags: flags, enabledShortcuts: inputState.preparedShortcuts
            ) {
                inputState.health.lastShortcutMatchAt = now()
                inputState.pendingShortcutKeyUps.insert(keyCode)
                if inputState.isOverlayActive {
                    enqueueActionLocked(.advance(reverse: match.isReverse))
                } else {
                    inputState.isOverlayActive = true
                    inputState.activeShortcut = match.shortcut
                    inputState.overlayID &+= 1
                    enqueueActionLocked(.begin(match.shortcut, reverse: match.isReverse))
                }
                return nil
            }
            inputState.health.lastRejectedKeyCode = keyCode
            inputState.health.lastRejectedModifierFlags = flags.rawValue
        }

        guard inputState.isOverlayActive else {
            return Unmanaged.passUnretained(event)
        }

        if let action = WindowSwitcherAction.commandAction(matchingKeyCode: keyCode, flags: flags) {
            if inputState.settings.isActionEnabled(action) {
                enqueueActionLocked(.command(action))
            }
            return nil
        }

        if flags.contains(.maskCommand) {
            return nil
        }

        switch keyCode {
        case 36, 76:
            finishOverlayLocked(consumingKeyUp: keyCode, action: .commit)
            return nil
        case 51:
            enqueueActionLocked(.deleteSearchCharacter)
            return nil
        case 53:
            finishOverlayLocked(consumingKeyUp: keyCode, action: .cancel)
            return nil
        case 123, 126:
            enqueueActionLocked(.advance(reverse: true))
            return nil
        case 124, 125:
            enqueueActionLocked(.advance(reverse: false))
            return nil
        default:
            if let character = searchableCharacterLocked(from: event) {
                enqueueActionLocked(.search(character))
                return nil
            }
            return Unmanaged.passUnretained(event)
        }
    }

    nonisolated func handleKeyUp(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        inputState.withLock {
            guard inputState.acceptsEvents else { return Unmanaged.passUnretained(event) }
            return handleKeyUpLocked(event)
        }
    }

    private nonisolated func handleKeyUpLocked(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
        if inputState.suppressedKeyUps.remove(keyCode) != nil {
            return nil
        }

        guard inputState.isOverlayActive else {
            return Unmanaged.passUnretained(event)
        }

        if inputState.pendingShortcutKeyUps.remove(keyCode) != nil {
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    nonisolated func handleFlagsChanged(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        inputState.withLock {
            guard inputState.acceptsEvents else { return Unmanaged.passUnretained(event) }
            return handleFlagsChangedLocked(event)
        }
    }

    private nonisolated func handleFlagsChangedLocked(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        guard inputState.isOverlayActive else {
            return Unmanaged.passUnretained(event)
        }

        let requiredModifiers = requiredModifiersLocked
        if !WindowSwitcherShortcutMatcher.containsRequiredModifiers(event.flags, carbonModifiers: requiredModifiers) {
            finishOverlayLocked(consumingPendingShortcutKeyUps: true, action: .commit)
            return nil
        }

        // A required modifier is held for the whole cycle, so a fresh press of
        // one means its release was never delivered: the overlay is stale.
        // Close it and let the key through instead of swallowing shortcuts.
        let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
        if let pressed = Self.carbonModifier(forModifierKeyCode: keyCode),
           requiredModifiers & pressed != 0 {
            finishOverlayLocked(consumingPendingShortcutKeyUps: false, action: .cancel)
            return Unmanaged.passUnretained(event)
        }

        return nil
    }

    private nonisolated var requiredModifiersLocked: UInt32 {
        inputState.activeShortcut?.shortcut.modifiers ?? inputState.settings.primaryShortcut.modifiers
    }

    nonisolated static func carbonModifier(forModifierKeyCode keyCode: UInt32) -> UInt32? {
        switch keyCode {
        case 54, 55: UInt32(cmdKey)
        case 56, 60: UInt32(shiftKey)
        case 58, 61: UInt32(optionKey)
        case 59, 62: UInt32(controlKey)
        default: nil
        }
    }

    private enum FinishAction: Sendable {
        case commit
        case cancel
    }

    private nonisolated func finishOverlayLocked(consumingKeyUp keyCode: UInt32?, action: FinishAction) {
        if let keyCode {
            inputState.suppressedKeyUps.insert(keyCode)
        }

        finishOverlayLocked(consumingPendingShortcutKeyUps: true, action: action)
    }

    private nonisolated func finishOverlayLocked(consumingPendingShortcutKeyUps: Bool, action: FinishAction) {
        if consumingPendingShortcutKeyUps {
            inputState.suppressedKeyUps.formUnion(inputState.pendingShortcutKeyUps)
        }

        inputState.isOverlayActive = false
        inputState.activeShortcut = nil
        inputState.pendingShortcutKeyUps.removeAll()

        switch action {
        case .commit:
            enqueueActionLocked(.commit)
        case .cancel:
            enqueueActionLocked(.cancel)
        }
    }
}
