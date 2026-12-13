import AppKit
import Combine
import Foundation

@MainActor
final class AutomationEventRouter {
    typealias EventHandler = (AutomationEvent) -> Void
    typealias RulesProvider = () -> [AutomationRule]
    typealias CursorDisplayProvider = () -> UInt32?
    typealias CursorDisplayRefresh = () -> Void
    typealias FocusedWindowProvider = () -> FocusedWindowAutomationSnapshot?
    typealias NetworkSSIDProvider = () -> String?
    typealias PowerSourceProvider = () -> AutomationPowerSource?
    typealias DateProvider = () -> Date

    private let workspaceNotificationCenter: NotificationCenter
    let rulesProvider: RulesProvider
    let cursorDisplayProvider: CursorDisplayProvider
    let cursorDisplayRefresh: CursorDisplayRefresh
    let focusedWindowProvider: FocusedWindowProvider
    let networkSSIDProvider: NetworkSSIDProvider
    let powerSourceProvider: PowerSourceProvider
    let dateProvider: DateProvider
    let systemHealthStore: SystemHealthStore?
    private let eventHandler: EventHandler

    var cancellables: Set<AnyCancellable> = []
    var polledAutomationTask: Task<Void, Never>?
    var systemAutomationTask: Task<Void, Never>?
    var lastCursorDisplayID: UInt32?
    var lastFocusedWindowKey: String?
    private var lastDisplaySetSignature: DisplaySetSignature?
    var lastNetworkSSID: String?
    var lastPowerSource: AutomationPowerSource?
    var lastScheduleMinuteKey: Int?
    var lastSystemHealthSnapshot: SystemHealthSnapshot?
    var isSessionSecuritySuspended = false
    var isStarted = false
    var resumesAfterSessionSecurity = false
    var activatesAfterSessionSecurity = false

    init(
        automationStore: AutomationStore,
        dimmingStore: DimmingStore,
        systemHealthStore: SystemHealthStore? = nil,
        workspaceNotificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        eventHandler: @escaping EventHandler
    ) {
        self.workspaceNotificationCenter = workspaceNotificationCenter
        self.rulesProvider = { automationStore.rules }
        self.cursorDisplayProvider = { dimmingStore.focusedDisplayID }
        self.cursorDisplayRefresh = {
            if dimmingStore.displays.isEmpty {
                dimmingStore.refreshDisplays()
            } else {
                dimmingStore.refreshFocusedDisplay()
            }
        }
        let focusedWindowProvider = FocusedWindowAutomationProvider()
        self.focusedWindowProvider = { focusedWindowProvider.focusedWindowSnapshot() }
        self.networkSSIDProvider = AutomationSystemStateProvider.currentSSID
        self.powerSourceProvider = AutomationSystemStateProvider.currentPowerSource
        self.dateProvider = Date.init
        self.systemHealthStore = systemHealthStore
        self.eventHandler = eventHandler
    }

    init(
        workspaceNotificationCenter: NotificationCenter = NotificationCenter(),
        rulesProvider: @escaping RulesProvider,
        cursorDisplayProvider: @escaping CursorDisplayProvider = { nil },
        cursorDisplayRefresh: @escaping CursorDisplayRefresh = {},
        focusedWindowProvider: @escaping FocusedWindowProvider = { nil },
        networkSSIDProvider: @escaping NetworkSSIDProvider = { nil },
        powerSourceProvider: @escaping PowerSourceProvider = { nil },
        dateProvider: @escaping DateProvider = Date.init,
        systemHealthStore: SystemHealthStore? = nil,
        eventHandler: @escaping EventHandler
    ) {
        self.workspaceNotificationCenter = workspaceNotificationCenter
        self.rulesProvider = rulesProvider
        self.cursorDisplayProvider = cursorDisplayProvider
        self.cursorDisplayRefresh = cursorDisplayRefresh
        self.focusedWindowProvider = focusedWindowProvider
        self.networkSSIDProvider = networkSSIDProvider
        self.powerSourceProvider = powerSourceProvider
        self.dateProvider = dateProvider
        self.systemHealthStore = systemHealthStore
        self.eventHandler = eventHandler
    }

    func start() {
        guard !isSessionSecuritySuspended else { return }
        deactivateObservers()
        isStarted = true
        observeFocusedApplicationChanges()
        observePolledAutomationChanges()
        primeSystemAutomationState()
        observeSystemAutomationChanges()
        observeSystemHealthChanges()
    }

    func stop() {
        isStarted = false
        resumesAfterSessionSecurity = false
        activatesAfterSessionSecurity = false
        deactivateObservers()
        systemHealthStore?.setAutomationDemand([])
        lastSystemHealthSnapshot = nil
    }

    func deactivateObservers() {
        cancellables.removeAll()
        polledAutomationTask?.cancel()
        polledAutomationTask = nil
        systemAutomationTask?.cancel()
        systemAutomationTask = nil
    }

    func handle(_ event: AutomationEvent) {
        guard !isSessionSecuritySuspended else { return }
        eventHandler(event)
    }

    func handleFocusedApplication(bundleIdentifier: String) {
        guard !isSessionSecuritySuspended else { return }
        let observedBundleIdentifiers = Self.focusedApplicationBundleIdentifiersToObserve(rules: rulesProvider())
        guard observedBundleIdentifiers.contains(bundleIdentifier.normalizedAutomationBundleIdentifier) else {
            return
        }

        handle(.appFocused(bundleIdentifier: bundleIdentifier))
    }

    func handleDisplaySetIfChanged(_ state: DisplayLayoutState) {
        guard !isSessionSecuritySuspended else { return }
        handleDisplaySetIfChanged(DisplaySetSignature(state: state))
    }

    func handleDisplaySetIfChanged(_ snapshot: DisplaySnapshot) {
        guard !isSessionSecuritySuspended else { return }
        handleDisplaySetIfChanged(DisplaySetSignature(snapshot: snapshot))
    }

    private func handleDisplaySetIfChanged(_ signature: DisplaySetSignature) {
        defer {
            lastDisplaySetSignature = signature
        }

        guard let lastDisplaySetSignature,
              lastDisplaySetSignature != signature
        else {
            return
        }

        handle(.displaySetChanged)
        let wasDocked = !lastDisplaySetSignature.onlineExternalDisplayKeys.isEmpty
        let isDocked = !signature.onlineExternalDisplayKeys.isEmpty
        if wasDocked != isDocked { handle(.dockingChanged(isDocked: isDocked)) }
    }

    private func observeFocusedApplicationChanges() {
        workspaceNotificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { @Sendable [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let bundleIdentifier = app.bundleIdentifier
                else {
                    return
                }

                Task { @MainActor [weak self] in
                    self?.handleFocusedApplication(bundleIdentifier: bundleIdentifier)
                }
            }
            .store(in: &cancellables)
    }

}

extension String {
    var normalizedAutomationBundleIdentifier: String {
        trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

private struct DisplaySetSignature: Equatable, Sendable {
    let state: DisplayLayoutState
    let onlineExternalDisplayKeys: Set<String>
    let activeExternalDisplayKeys: Set<String>

    init(state: DisplayLayoutState) {
        self.state = state
        self.onlineExternalDisplayKeys = []
        self.activeExternalDisplayKeys = []
    }

    init(snapshot: DisplaySnapshot) {
        self.state = snapshot.state
        self.onlineExternalDisplayKeys = snapshot.onlineExternalDisplayKeys
        self.activeExternalDisplayKeys = snapshot.activeExternalDisplayKeys
    }
}
