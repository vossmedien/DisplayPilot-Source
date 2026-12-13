import CoreGraphics
import Foundation

extension WindowSwitcherKeyboardService {
    @discardableResult
    func refreshHealth() -> WindowSwitcherKeyboardHealth {
        // Read driver/OS state before locking the callback state.
        let worker = eventTap?.health
        let secureInput = secureInputChecker.isSecureInputEnabled()
        return inputState.withLock {
            inputState.health.eventTapCreated = worker?.eventTapCreated ?? false
            inputState.health.runLoopSourceAttached = worker?.runLoopSourceAttached ?? false
            inputState.health.eventTapEnabled = worker?.eventTapEnabled ?? false
            inputState.health.secureInputEnabled = secureInput
            return inputState.health
        }
    }

    func recordRegistrationError(_ error: Error) {
        let message = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        inputState.withLock { inputState.health.registrationError = message }
        _ = refreshHealth()
    }
}
