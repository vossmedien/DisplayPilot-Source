import Carbon.HIToolbox
import Foundation

protocol WindowSwitcherSecureInputChecking: Sendable {
    func isSecureInputEnabled() -> Bool
}

struct SystemWindowSwitcherSecureInputChecker: WindowSwitcherSecureInputChecking {
    func isSecureInputEnabled() -> Bool {
        IsSecureEventInputEnabled()
    }
}

/// Used only by the isolated installed-app UI QA runtime. Production always
/// uses the public Carbon-backed system checker above.
struct FixedWindowSwitcherSecureInputChecker: WindowSwitcherSecureInputChecking {
    let isEnabled: Bool

    func isSecureInputEnabled() -> Bool {
        isEnabled
    }
}

enum WindowSwitcherKeyboardHealthStatus: String, Codable, Equatable, Sendable {
    case disabled
    case starting
    case operational
    case blockedBySecureInput = "blocked by Secure Input"
    case registrationFailed
}

struct WindowSwitcherKeyboardHealth: Codable, Equatable, Sendable {
    var isConfiguredEnabled: Bool
    var eventTapCreated: Bool
    var eventTapEnabled: Bool
    var runLoopSourceAttached: Bool
    var secureInputEnabled: Bool
    var lastEventReceivedAt: Date?
    var lastShortcutMatchAt: Date?
    var lastRejectedKeyCode: UInt32?
    var lastRejectedModifierFlags: UInt64?
    var registrationError: String?

    init(
        isConfiguredEnabled: Bool = false,
        eventTapCreated: Bool = false,
        eventTapEnabled: Bool = false,
        runLoopSourceAttached: Bool = false,
        secureInputEnabled: Bool = false,
        lastEventReceivedAt: Date? = nil,
        lastShortcutMatchAt: Date? = nil,
        lastRejectedKeyCode: UInt32? = nil,
        lastRejectedModifierFlags: UInt64? = nil,
        registrationError: String? = nil
    ) {
        self.isConfiguredEnabled = isConfiguredEnabled
        self.eventTapCreated = eventTapCreated
        self.eventTapEnabled = eventTapEnabled
        self.runLoopSourceAttached = runLoopSourceAttached
        self.secureInputEnabled = secureInputEnabled
        self.lastEventReceivedAt = lastEventReceivedAt
        self.lastShortcutMatchAt = lastShortcutMatchAt
        self.lastRejectedKeyCode = lastRejectedKeyCode
        self.lastRejectedModifierFlags = lastRejectedModifierFlags
        self.registrationError = registrationError
    }

    var status: WindowSwitcherKeyboardHealthStatus {
        guard isConfiguredEnabled else {
            return .disabled
        }
        if secureInputEnabled {
            return .blockedBySecureInput
        }
        if registrationError != nil {
            return .registrationFailed
        }
        if eventTapCreated, eventTapEnabled, runLoopSourceAttached {
            return .operational
        }
        return .starting
    }

    var isOperational: Bool {
        status == .operational
    }
}
