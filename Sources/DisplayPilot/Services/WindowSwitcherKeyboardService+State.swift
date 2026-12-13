import Foundation

/// All fields below are accessed only inside withLock; no UI/driver call holds it.
final class WindowSwitcherKeyboardState: @unchecked Sendable {
    enum Action: Sendable {
        case begin(WindowSwitcherShortcut, reverse: Bool)
        case advance(reverse: Bool)
        case commit, cancel, deleteSearchCharacter
        case command(WindowSwitcherAction)
        case search(String)
    }

    struct PendingAction: Sendable {
        let generation: UInt64
        let overlayID: UInt64
        let action: Action
    }

    private let lock = NSLock()
    var settings = WindowSwitcherSettings()
    var preparedShortcuts: [WindowSwitcherShortcut] = [.primary]
    var isOverlayActive = false
    var activeShortcut: WindowSwitcherShortcut?
    var pendingShortcutKeyUps = Set<UInt32>()
    var suppressedKeyUps = Set<UInt32>()
    var health = WindowSwitcherKeyboardHealth()
    var acceptsEvents = true
    var generation: UInt64 = 0
    var overlayID: UInt64 = 0
    var pendingActions: [PendingAction] = []
    var drainGeneration: UInt64?

    func withLock<Result>(_ body: () -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    // Caller holds the lock. A previously scheduled drain cannot claim a newer queue.
    func invalidateActions() {
        generation &+= 1
        pendingActions.removeAll()
        drainGeneration = nil
    }
}

extension WindowSwitcherKeyboardService {
    var settings: WindowSwitcherSettings {
        get { inputState.withLock { inputState.settings } }
        set {
            // Settings normalization is not part of the callback's critical section.
            let prepared = newValue.normalized().enabledShortcuts
            inputState.withLock {
                inputState.settings = newValue
                inputState.preparedShortcuts = prepared
            }
        }
    }

    var preparedShortcuts: [WindowSwitcherShortcut] {
        inputState.withLock { inputState.preparedShortcuts }
    }

    var isOverlayActive: Bool {
        get { inputState.withLock { inputState.isOverlayActive } }
        set { setOverlayPresented(newValue) }
    }

    var activeShortcut: WindowSwitcherShortcut? {
        get { inputState.withLock { inputState.activeShortcut } }
        set { inputState.withLock { inputState.activeShortcut = newValue } }
    }

    var pendingShortcutKeyUps: Set<UInt32> {
        get { inputState.withLock { inputState.pendingShortcutKeyUps } }
        set { inputState.withLock { inputState.pendingShortcutKeyUps = newValue } }
    }

    var suppressedKeyUps: Set<UInt32> {
        get { inputState.withLock { inputState.suppressedKeyUps } }
        set { inputState.withLock { inputState.suppressedKeyUps = newValue } }
    }

    var keyboardHealth: WindowSwitcherKeyboardHealth {
        inputState.withLock { inputState.health }
    }
}
