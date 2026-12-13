import ApplicationServices
import Foundation

struct AXEnhancedUIRestoreToken {
    let application: AXUIElement
}

enum AXEnhancedUITransactionSupport {
    private static var enhancedUserInterfaceAttribute: CFString {
        "AXEnhancedUserInterface" as CFString
    }

    /// Some applications enable an alternate Accessibility interaction mode
    /// that defers or ignores geometry writes. Disable it only for the bounded
    /// frame transaction and restore the application's prior state afterward.
    static func suspendIfNeeded(
        for window: AXUIElement
    ) -> AXEnhancedUIRestoreToken? {
        var processIdentifier: pid_t = 0
        guard AXUIElementGetPid(window, &processIdentifier) == .success,
              processIdentifier > 0
        else { return nil }

        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.35)
        var rawValue: CFTypeRef?
        let readResult = AXUIElementCopyAttributeValue(
            application,
            Self.enhancedUserInterfaceAttribute,
            &rawValue
        )
        guard readResult == .success,
              rawValue as? Bool == true
        else { return nil }

        let writeResult = AXUIElementSetAttributeValue(
            application,
            Self.enhancedUserInterfaceAttribute,
            false as CFTypeRef
        )
        guard writeResult == .success else {
            DisplayPilotLog.windows.debug(
                "Enhanced Accessibility mode could not be suspended error=\(writeResult.rawValue, privacy: .public)"
            )
            return nil
        }

        return AXEnhancedUIRestoreToken(application: application)
    }

    static func restore(_ token: AXEnhancedUIRestoreToken?) {
        guard let token else { return }
        let result = AXUIElementSetAttributeValue(
            token.application,
            Self.enhancedUserInterfaceAttribute,
            true as CFTypeRef
        )
        if result != .success {
            DisplayPilotLog.windows.error(
                "Enhanced Accessibility mode could not be restored error=\(result.rawValue, privacy: .public)"
            )
        }
    }
}

extension WindowRecoveryService {
    func suspendEnhancedUserInterfaceIfNeeded(
        for window: AXUIElement
    ) -> AXEnhancedUIRestoreToken? {
        AXEnhancedUITransactionSupport.suspendIfNeeded(for: window)
    }

    func restoreEnhancedUserInterface(_ token: AXEnhancedUIRestoreToken?) {
        AXEnhancedUITransactionSupport.restore(token)
    }
}
