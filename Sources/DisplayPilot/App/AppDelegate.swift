import AppKit
import Combine
import SessionSecurity
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let container: AppContainer
    let logger = DisplayPilotLog.app
    let applicationInstanceLock: ApplicationInstanceLock
    var rejectedDuplicateLaunch = false
    var hotKeyStore: HotKeyStore { container.hotKeyStore }
    var displayNameStore: DisplayNameStore { container.displayNameStore }
    var inputSwitchStore: InputSwitchStore { container.inputSwitchStore }
    var alwaysAwakeStore: AlwaysAwakeStore { container.alwaysAwakeStore }
    var workspaceProfileStore: WorkspaceProfileStore { container.workspaceProfileStore }
    var windowLayoutStore: WindowLayoutStore { container.windowLayoutStore }
    var automationStore: AutomationStore { container.automationStore }
    var hardwareStore: DisplayHardwareStore { container.hardwareStore }
    let displayRefreshCoordinator = DisplayRefreshCoordinator()
    var store: DisplayStore?
    var dimmingStore: DimmingStore?
    var scalingStore: DisplayScalingStore?
    var statusBarController: StatusBarController?
    var displayToggleHotKeyService: HotKeyService?
    var brightnessResetHotKeyService: HotKeyService?
    var displayArrangementHotKeyService: HotKeyService?
    var snapHUDHotKeyService: HotKeyService?
    var presentationModeHotKeyService: HotKeyService?
    var commandPaletteHotKeyService: HotKeyService?
    var quickPanelHotKeyService: HotKeyService?
    var quickActionHotKeyServices: [any HotKeyManaging] = []
    var makeQuickActionHotKey: (HotKeyService.Descriptor, @escaping @Sendable () -> Void) -> any HotKeyManaging = {
        HotKeyService(descriptor: $0, onPressed: $1)
    }
    lazy var quickActions = QuickActions()
    var screenshotShortcutOverrideService: ScreenshotShortcutOverrideService?
    var automationHotKeyServices: [HotKeyService] = []
    var focusedMediaKeyService: FocusedMediaKeyService?
    var windowSwitcherCoordinator: WindowSwitcherCoordinator?
    var menuBarControlCoordinator: MenuBarControlCoordinator?
    var clipboardShelfCoordinator: ClipboardShelfCoordinator?
    var snapHUDPanelController: SnapHUDPanelController?
    var windowLayoutRestoreHUD = WindowLayoutRestoreHUDController()
    var windowTabGroupCoordinator: WindowTabGroupCoordinator?
    var commandPalettePanelController: CommandPalettePanelController?
    var smartPastePanelController: SmartPastePanelController?
    var clipboardURLCleanPanelController: ClipboardURLCleanPanelController?
    var quickPanelController: QuickPanelController?
    var foregroundPause = WindowAppRule(id: "")
    var fullscreenCheck: Task<Void, Never>?
    var blockedParticipantRetry: Task<Void, Never>?
    var windowDragSnapService: WindowDragSnapService?
    var automationEventRouter: AutomationEventRouter?
    var sessionSecurityCoordinator: SessionSecurityCoordinator?
    var shouldApplyFeatureRuntimeAfterSessionResume = false
    var activeFeatureRuntimeIDs: Set<DisplayPilotFeatureID> = []
    var inputSwitchRuntimeAccess: [DisplayPilotFeatureID: Bool]?
    var commandEntityPreparationTask: Task<Void, Never>?
    var cancellables: Set<AnyCancellable> = []
    var screenConfigurationSignature: String?
    var brightnessSourceRefreshTask: Task<Void, Never>?

    override init() {
        LaunchHomeNormalizer.normalizeProcessHome()
        let container = AppContainer()
        self.container = container
        self.applicationInstanceLock = ApplicationInstanceLock(
            isolationDirectory: container.uiQAMode?.rootDirectory
        )
        super.init()
    }

    init(container: AppContainer) {
        self.container = container
        self.applicationInstanceLock = ApplicationInstanceLock(
            isolationDirectory: container.uiQAMode?.rootDirectory
        )
        super.init()
    }
}
