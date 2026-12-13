import Combine
import Foundation

struct DimmingVisualBrightnessRollback {
    let displayID: UInt32
    let value: Double
    let requestID: UUID
    let awaitsCompletion: Bool
}

@MainActor
final class DimmingStore: ObservableObject {
    static let shared = DimmingStore()

    @Published var displays: [DimmableDisplay] = []
    @Published var brightnessUpdateSerial = 0
    @Published var followsFocusedDisplayForBrightnessKeys: Bool {
        didSet {
            guard oldValue != followsFocusedDisplayForBrightnessKeys else {
                return
            }

            settingsStore.setFollowsFocusedDisplayForBrightnessKeys(followsFocusedDisplayForBrightnessKeys)
            if followsFocusedDisplayForBrightnessKeys {
                refreshFocusedDisplay()
            } else {
                setFocusedBrightnessError(nil)
            }
        }
    }
    @Published var focusedDisplayID: UInt32?
    @Published var focusedBrightnessError: String?

    let service: ScreenDimmingControlling
    let displayNameStore: DisplayNameStore
    let cursorDisplayResolver: CursorDisplayResolving
    let settingsStore: DisplayPilotSettingsStore
    let hardwareStore: DisplayHardwareStore
    let featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    let recoveryAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    var visualBrightnessByDisplayID: [UInt32: Double] = [:]
    var suppressesVisualOverlaysForUIQA = false
    var brightnessRequestIDByDisplayID: [UInt32: UUID] = [:]
    var brightnessKeyTargetByDisplayID: [UInt32: Double] = [:]
    var pendingVisualBrightnessRollbackByControlID: [String: DimmingVisualBrightnessRollback] = [:]
    var isFeatureRuntimeSuspended = false
    var isSessionSecuritySuspended = false
    let brightnessKeyStep = 1.0 / 16.0
    var onSystemBrightnessChanged: (() -> Void)?
    var onManualBrightnessChanged: ((Double, DimmableDisplay) -> Void)?
    var cancellables = Set<AnyCancellable>()

    init(
        service: ScreenDimmingControlling = ScreenDimmingService(),
        displayNameStore: DisplayNameStore = .shared,
        cursorDisplayResolver: CursorDisplayResolving = CursorDisplayResolver(),
        settingsStore: DisplayPilotSettingsStore = .shared,
        hardwareStore: DisplayHardwareStore = .shared,
        featureAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true },
        recoveryAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.service = service
        self.displayNameStore = displayNameStore
        self.cursorDisplayResolver = cursorDisplayResolver
        self.settingsStore = settingsStore
        self.hardwareStore = hardwareStore
        self.featureAccessProvider = featureAccessProvider
        self.recoveryAccessProvider = recoveryAccessProvider
        self.followsFocusedDisplayForBrightnessKeys = settingsStore.settings.followsFocusedDisplayForBrightnessKeys
        observeNativeBrightnessChanges()
        observeNativeBrightnessWriteStatuses()
    }

    var hasDisplayControlAccess: Bool {
        guard !isSessionSecuritySuspended else { return false }
        return hasStandardDisplayControlAccess
            || (
                WorkspaceFeatureRecoveryContext.permits(.displayControl)
                    && recoveryAccessProvider(.displayControl)
            )
    }

    var hasStandardDisplayControlAccess: Bool {
        !isFeatureRuntimeSuspended && featureAccessProvider(.displayControl)
    }

    func refreshDisplays() {
        displays = service.currentDisplays().map { display in
            display.renamed(to: displayNameStore.displayName(for: display))
        }
        let activeIDs = Set(displays.map(\.id))
        service.removeMissingDisplayOverlays(activeDisplayIDs: activeIDs)
        guard hasDisplayControlAccess else {
            brightnessRequestIDByDisplayID.removeAll()
            brightnessKeyTargetByDisplayID.removeAll()
            focusedDisplayID = nil
            setFocusedBrightnessError(nil)
            for display in displays {
                service.applyVisualBrightness(1.0, to: display.id)
            }
            return
        }
        hardwareStore.refreshNativeBrightness(for: displays)

        for display in displays {
            service.applyVisualBrightness(visualBrightnessForOverlay(display), to: display.id)
        }

        refreshFocusedDisplay()
    }

    /// UI QA drives foreign windows through the compositor. A transparent or
    /// cursor-shield dimming panel still wins WindowServer hit testing even
    /// though it ignores real mouse events, so keep visual overlays out of the
    /// isolated QA session without touching persisted brightness or hardware.
    func suppressVisualOverlaysForUIQA() {
        guard InternalRuntimeAccessPolicy.allows() else { return }
        suppressesVisualOverlaysForUIQA = true
        for display in displays {
            service.applyVisualBrightness(1.0, to: display.id)
        }
    }

    func brightness(for displayID: UInt32) -> Double {
        if let display = displays.first(where: { $0.id == displayID }),
           DisplayHardwareStore.supportsNativeBrightness(for: display),
           hardwareStore.nativeBrightness(for: display) == nil {
            return 1.0
        }

        if let control = brightnessControl(for: displayID) {
            return control.value
        }

        return visualBrightness(for: displayID)
    }

    func visualBrightness(for displayID: UInt32) -> Double {
        if let cached = visualBrightnessByDisplayID[displayID] {
            return cached
        }

        let stored = settingsStore.settings.visualBrightnessByDisplayID[String(displayID)]
        let value = stored.map { min(max($0, 0.0), 1.0) } ?? 1.0
        visualBrightnessByDisplayID[displayID] = value
        return value
    }

}
