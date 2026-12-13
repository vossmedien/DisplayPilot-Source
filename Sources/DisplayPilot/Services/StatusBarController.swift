import AppKit
import Combine
import SwiftUI
@MainActor
final class StatusBarController: NSObject {
    var isPresentationReady: Bool { statusItem.button?.window != nil }
    var isPopoverShown: Bool { popover.isShown }
    var onManagedSectionToggleRequested: (() -> Void)?
    private let store: DisplayStore
    private let dimmingStore: DimmingStore
    private let scalingStore: DisplayScalingStore
    private let hardwareStore: DisplayHardwareStore
    private let hotKeyStore: HotKeyStore
    private let displayNameStore: DisplayNameStore
    private let inputSwitchStore: InputSwitchStore
    private let alwaysAwakeStore: AlwaysAwakeStore
    private let workspaceProfileStore: WorkspaceProfileStore
    private let windowRecoveryStore: WindowRecoveryStore
    private let windowLayoutStore: WindowLayoutStore
    private let windowSwitcherStore: WindowSwitcherStore
    private let automationStore: AutomationStore
    private let settingsStore: DisplayPilotSettingsStore
    let privacyGuardStore: PrivacyGuardStore
    private let extensionPlatformStore: ExtensionPlatformStore
    let commercialStateStore: CommercialStateStore
    let statusItem: NSStatusItem
    private let popover: NSPopover
    let settingsWindowController: SettingsWindowController
    private var popoverRefreshTask: Task<Void, Never>?
    var privacyCancellable: AnyCancellable?
    private var popoverTargetDisplayID: UInt32?
    var isManagedSectionAvailable = false
    private var isPopoverConfigured = false
    private var preservesFocusedWindowTargetOnNextClose = false
    var lastPopoverCloseUptime: TimeInterval = 0
    private let outsideClickMonitor = PopoverOutsideClickMonitor()
    init(
        store: DisplayStore,
        dimmingStore: DimmingStore,
        scalingStore: DisplayScalingStore,
        hardwareStore: DisplayHardwareStore,
        hotKeyStore: HotKeyStore,
        displayNameStore: DisplayNameStore,
        inputSwitchStore: InputSwitchStore,
        alwaysAwakeStore: AlwaysAwakeStore,
        workspaceProfileStore: WorkspaceProfileStore,
        windowRecoveryStore: WindowRecoveryStore,
        windowLayoutStore: WindowLayoutStore,
        windowSwitcherStore: WindowSwitcherStore,
        automationStore: AutomationStore,
        settingsStore: DisplayPilotSettingsStore,
        privacyGuardStore: PrivacyGuardStore,
        extensionPlatformStore: ExtensionPlatformStore,
        commercialStateStore: CommercialStateStore,
        settingsWindowController: SettingsWindowController
    ) {
        self.store = store
        self.dimmingStore = dimmingStore
        self.scalingStore = scalingStore
        self.hardwareStore = hardwareStore
        self.hotKeyStore = hotKeyStore
        self.displayNameStore = displayNameStore
        self.inputSwitchStore = inputSwitchStore
        self.alwaysAwakeStore = alwaysAwakeStore
        self.workspaceProfileStore = workspaceProfileStore
        self.windowRecoveryStore = windowRecoveryStore
        self.windowLayoutStore = windowLayoutStore
        self.windowSwitcherStore = windowSwitcherStore
        self.automationStore = automationStore
        self.settingsStore = settingsStore
        self.privacyGuardStore = privacyGuardStore
        self.extensionPlatformStore = extensionPlatformStore
        self.commercialStateStore = commercialStateStore
        self.settingsWindowController = settingsWindowController
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()
        popover.delegate = self
        configureStatusItem()
        observePrivacyStatus()
    }
    func closePopover(preservingFocusedWindowTarget: Bool = false) {
        let wasShown = popover.isShown
        preservesFocusedWindowTargetOnNextClose = preservingFocusedWindowTarget && wasShown
        popoverRefreshTask?.cancel()
        popover.close()
        outsideClickMonitor.stop()
        if !wasShown {
            preservesFocusedWindowTargetOnNextClose = false
            if !preservingFocusedWindowTarget {
                windowLayoutStore.clearFocusedApplication()
            }
        }
    }
    func handlePopoverDidClose() {
        let preservesFocusedWindowTarget = preservesFocusedWindowTargetOnNextClose
        preservesFocusedWindowTargetOnNextClose = false
        lastPopoverCloseUptime = TimeInterval(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000  // monotonic seconds since boot
        popoverRefreshTask?.cancel()
        outsideClickMonitor.stop()
        if !preservesFocusedWindowTarget {
            windowLayoutStore.clearFocusedApplication()
        }
    }
    private func configureStatusItem() {
        guard let button = statusItem.button else {
            return
        }
        button.image = NSImage(systemSymbolName: "display.2", accessibilityDescription: "DisplayPilot")
        button.image?.isTemplate = true
        button.setAccessibilityTitle("DisplayPilot")
        button.setAccessibilityLabel("DisplayPilot")
        button.setAccessibilityIdentifier("display-pilot-status-item")
        button.toolTip = "DisplayPilot"
        button.action = #selector(togglePopover(_:))
        button.target = self
    }

    private func configurePopover() {
        guard !isPopoverConfigured else {
            return
        }
        isPopoverConfigured = true
        popover.behavior = .transient
        popover.animates = false
        popover.contentSize = NSSize(
            width: DisplayPopoverMetrics.width,
            height: DisplayPopoverMetrics.preferredHeight
        )
        popover.contentViewController = NSHostingController(
            rootView: DisplayPopoverView(
                store: store,
                dimmingStore: dimmingStore,
                scalingStore: scalingStore,
                hardwareStore: hardwareStore,
                hotKeyStore: hotKeyStore,
                displayNameStore: displayNameStore,
                inputSwitchStore: inputSwitchStore,
                alwaysAwakeStore: alwaysAwakeStore,
                workspaceProfileStore: workspaceProfileStore,
                windowRecoveryStore: windowRecoveryStore,
                windowLayoutStore: windowLayoutStore,
                windowSwitcherStore: windowSwitcherStore,
                automationStore: automationStore,
                settingsStore: settingsStore,
                privacyGuardStore: privacyGuardStore,
                extensionPlatformStore: extensionPlatformStore,
                commercialStateStore: commercialStateStore,
                targetDisplayID: { [weak self] in
                    self?.popoverTargetDisplayID
                },
                onOpenDisplayArrangement: {
                    SystemSettingsService.openDisplaySettings()
                },
                onOpenSettings: { [weak self] in
                    self?.closePopover(preservingFocusedWindowTarget: true)
                    self?.settingsWindowController.show()
                },
                onOpenWindowSettings: { [weak self] in
                    self?.closePopover(preservingFocusedWindowTarget: true)
                    self?.settingsWindowController.show(section: .windows)
                },
                onOpenExtensionSettings: { [weak self] in
                    self?.closePopover(preservingFocusedWindowTarget: true)
                    self?.settingsWindowController.show(section: .extensions)
                },
                onOpenLicenseSettings: { [weak self] in
                    self?.closePopover(preservingFocusedWindowTarget: true)
                    self?.settingsWindowController.show(section: .license)
                },
                onDismiss: { [weak self] in self?.closePopover() },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard statusItem.button != nil else {
            return
        }
        guard productActionsAreAvailableOrLicenseIsPresented() else { return }
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true, isManagedSectionAvailable {
            onManagedSectionToggleRequested?()
            return
        }

        configurePopover()

        if popover.isShown {
            closePopover()
        } else if !popoverClosedByThisClick() {
            showPopover()
        }
    }

    func showPopover() {
        guard productActionsAreAvailableOrLicenseIsPresented() else { return }
        guard let button = statusItem.button, !popover.isShown else { return }
        let popoverInterval = DisplayPilotPerformanceTracer.begin("Popover-Open", budgetMilliseconds: 100)
        defer { DisplayPilotPerformanceTracer.end(popoverInterval) }
        let startedAt = DisplayPerformanceTimer.now()
        DisplayPilotLog.performance.info("Popover-Open start")
        configurePopover()
        inputSwitchStore.clearStatus()
        popoverTargetDisplayID = targetDisplayID(for: button)
        extensionPlatformStore.screenshotSessionController
            .prepareTargetApplication(NSWorkspace.shared.frontmostApplication)
        windowLayoutStore.prepareFocusedApplication(NSWorkspace.shared.frontmostApplication)
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        outsideClickMonitor.start(
            popoverWindow: { [weak self] in
                self?.popover.contentViewController?.view.window
            },
            statusItemWindow: { [weak self] in
                self?.statusItem.button?.window
            },
            onOutsideClick: { [weak self] in
                self?.closePopover()
            }
        )
        if let popoverDisplayID = displayID(for: popover.contentViewController?.view.window?.screen) {
            popoverTargetDisplayID = popoverDisplayID
        }
        popover.contentViewController?.view.window?.setAccessibilityTitle("DisplayPilot")
        popover.contentViewController?.view.window?.setAccessibilityIdentifier("display-pilot-popover")
        let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(since: startedAt)
        DisplayPilotLog.performance.info("Popover-Open presented in \(elapsed, privacy: .public) ms")
        scheduleDeferredPopoverRefresh()
    }
    private func scheduleDeferredPopoverRefresh() {
        popoverRefreshTask?.cancel()
        popoverRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.deferredPopoverRefreshDelayNanoseconds)
            guard let self, !Task.isCancelled, self.popover.isShown else {
                return
            }
            let startedAt = DisplayPerformanceTimer.now()
            self.store.refresh()
            self.dimmingStore.refreshDisplays()
            self.scalingStore.refresh(displays: self.dimmingStore.displays)
            self.hardwareStore.refresh(
                displays: self.dimmingStore.displays,
                scalingStore: self.scalingStore,
                inputSwitchStore: self.inputSwitchStore
            )
            let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(since: startedAt)
            DisplayPilotLog.performance.info("Popover deferred refresh completed in \(elapsed, privacy: .public) ms")
        }
    }

    private static let deferredPopoverRefreshDelayNanoseconds: UInt64 = 80_000_000
}
