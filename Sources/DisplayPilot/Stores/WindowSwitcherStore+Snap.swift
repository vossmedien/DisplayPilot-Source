import ApplicationServices
import Foundation

extension WindowSwitcherStore {
    func snapSelectedItem(
        _ item: WindowSwitcherItem,
        action: WindowSwitcherAction,
        snap: WindowSnapAction,
        recovery: WindowRecoveryService
    ) {
        Task { @MainActor [self] in
            guard allowsPresentedRuntimeAction, isActionAvailable(action) else { return }
            let moved = await windowLayoutStore.performFocusedAction { [self] in
                guard allowsPresentedRuntimeAction, isActionAvailable(action) else { return false }
                do {
                    try focuser.focus(item)
                    guard let resolved = WindowSwitcherAXFocusResolver.resolvedWindow(for: item),
                          let window = recovery.focusedWindow(), CFEqual(resolved.window, window)
                    else { throw WindowRecoveryError.targetIdentityChanged }
                    let result = try await recovery.snapFocusedWindowAwaitingCompletion(snap)
                    guard !Task.isCancelled else { return false }
                    guard result.didMove else { throw WindowRecoveryError.geometryNotApplied }
                    return true
                } catch {
                    if !Task.isCancelled { handle(error) }
                    return false
                }
            }
            guard moved, allowsPresentedRuntimeAction else { return }
            lastMessage = actionMessage(action: action, item: item)
            DiagnosticsEventStore.shared.recordInfo(source: "WindowSwitcher", message: diagnosticActionMessage(action))
            loadItems()
        }
    }
}
