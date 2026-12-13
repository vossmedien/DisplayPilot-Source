import Combine
import Foundation

@MainActor
final class WindowRecoveryStore: ObservableObject {
    @Published private(set) var isWorking = false
    @Published private(set) var lastMessage: String?
    @Published private(set) var lastError: String?
    @Published private(set) var restorableWindowCount = 0
    @Published private(set) var hasAccessibilityPermission: Bool

    private let service: WindowManaging

    init(service: WindowManaging = WindowRecoveryService.shared) {
        self.service = service
        self.hasAccessibilityPermission = service.hasAccessibilityPermission(prompt: false)
    }

    @discardableResult
    func refreshAccessibilityPermission(prompt: Bool = false) -> Bool {
        let isTrusted = service.hasAccessibilityPermission(prompt: prompt)
        hasAccessibilityPermission = isTrusted
        return isTrusted
    }

    func requestAccessibilityPermission() {
        clearStatus()

        if refreshAccessibilityPermission(prompt: true) {
            lastMessage = L10n.string(
                "windows.permission.ready",
                "Bedienungshilfen-Zugriff ist aktiv."
            )
            DiagnosticsEventStore.shared.recordInfo(source: "WindowRecovery", message: lastMessage)
        } else {
            lastError = WindowRecoveryError.accessibilityPermissionRequired.localizedDescription
            DiagnosticsEventStore.shared.recordError(source: "WindowRecovery", message: lastError)
        }
    }

    func recoverWindows(targetDisplayID: UInt32? = nil) {
        isWorking = true
        lastMessage = nil
        lastError = nil
        defer {
            restorableWindowCount = service.restorableWindowCount
            refreshAccessibilityPermission()
            isWorking = false
        }

        do {
            let result = try service.recoverWindows(targetDisplayID: targetDisplayID)
            lastMessage = result.message
            DiagnosticsEventStore.shared.recordInfo(source: "WindowRecovery", message: lastMessage)
        } catch {
            lastError = error.localizedDescription
            DiagnosticsEventStore.shared.recordError(source: "WindowRecovery", message: lastError)
        }
    }

    func restoreWindows() {
        isWorking = true
        lastMessage = nil
        lastError = nil
        defer {
            restorableWindowCount = service.restorableWindowCount
            refreshAccessibilityPermission()
            isWorking = false
        }

        do {
            let result = try service.restoreWindows()
            lastMessage = result.message
            DiagnosticsEventStore.shared.recordInfo(source: "WindowRecovery", message: lastMessage)
        } catch {
            lastError = error.localizedDescription
            DiagnosticsEventStore.shared.recordError(source: "WindowRecovery", message: lastError)
        }
    }

    func clearStatus() {
        lastMessage = nil
        lastError = nil
    }
}
