import Foundation

@MainActor
final class DisplayHardwareStore: ObservableObject {
    static let shared = DisplayHardwareStore()

    @Published var devices: [DisplayHardwareDevice] = []
    @Published var ddcControlStatesByDisplayID: [String: [DDCControlState]] = [:]
    @Published var nativeBrightnessByDisplayID: [String: Double] = [:]
    @Published var controlWriteStatusByID: [String: HardwareControlWriteStatus] = [:]
    @Published var isProbingDDCControls = false
    @Published var workingControlID: String?
    @Published var lastMessage: String?
    @Published var lastError: String?

    let ddcService: DDCControlling
    let nativeBrightnessService: NativeDisplayBrightnessControlling
    let rateLimiter: HardwareCommandRateLimiter
    let featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    let recoveryAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    var cachedDeviceSignature: [String] = []
    var nativeBrightnessWriteTasksByDisplayID: [String: Task<Void, Never>] = [:]
    var nativeBrightnessRequestIDByDisplayID: [String: UInt64] = [:]
    var nativeBrightnessRequestSerial: UInt64 = 0
    var nativeBrightnessRefreshTasksByDisplayID: [String: Task<Void, Never>] = [:]
    var nativeBrightnessRefreshIDByDisplayID: [String: UInt64] = [:]
    var nativeBrightnessRefreshSerial: UInt64 = 0
    var ddcControlWriteTasksByID: [String: Task<Void, Never>] = [:]
    var ddcControlRequestIDByID: [String: UInt64] = [:]
    var ddcControlRequestSerial: UInt64 = 0
    var ddcControlReadbackTasksByID: [String: Task<Void, Never>] = [:]
    var ddcControlReadbackIDByID: [String: UInt64] = [:]
    var ddcControlReadbackSerial: UInt64 = 0
    var ddcRollbackStateByControlID: [String: DisplayHardwareDDCRollbackState] = [:]
    var nativeBrightnessRollbackValueByDisplayID: [String: DisplayHardwareNativeBrightnessRollbackValue] = [:]
    var ddcProbeTask: Task<Void, Never>?
    var sessionSecurityGeneration: UInt64 = 0
    var isSessionSecuritySuspended = false

    init(
        ddcService: DDCControlling = DDCInputSwitchingService(),
        nativeBrightnessService: NativeDisplayBrightnessControlling = NativeDisplayBrightnessService(),
        rateLimiter: HardwareCommandRateLimiter = .shared,
        featureAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true },
        recoveryAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.ddcService = ddcService
        self.nativeBrightnessService = nativeBrightnessService
        self.rateLimiter = rateLimiter
        self.featureAccessProvider = featureAccessProvider
        self.recoveryAccessProvider = recoveryAccessProvider
    }

    var hasDisplayControlAccess: Bool {
        hasDisplayControlAccess(using: WorkspaceFeatureRecoveryContext.permit)
    }

    func hasDisplayControlAccess(
        using recoveryPermit: WorkspaceFeatureRecoveryPermit?
    ) -> Bool {
        guard !isSessionSecuritySuspended else { return false }
        return featureAccessProvider(.displayControl)
            || (
                recoveryPermit?.permits(.displayControl) == true
                    && recoveryPermit.map({ WorkspaceFeatureRecoveryPolicy.isActive($0) }) == true
                    && recoveryAccessProvider(.displayControl)
            )
    }

    func refresh(
        displays: [DimmableDisplay],
        scalingStore: DisplayScalingStore,
        inputSwitchStore: InputSwitchStore,
        force: Bool = false
    ) {
        let signature = Self.cacheSignature(
            displays: displays,
            scalingStore: scalingStore,
            ddcControlStatesByDisplayID: ddcControlStatesByDisplayID
        )
        guard force || signature != cachedDeviceSignature || devices.isEmpty else {
            return
        }

        let startedAt = DisplayPerformanceTimer.now()
        let activeKeys = Set(displays.map(Self.displayKey(for:)))
        refreshNativeBrightness(for: displays)
        cancelDDCControlWritesForMissingDisplays(activeKeys: activeKeys)
        removeWriteStatusesForMissingDisplays(activeKeys: activeKeys)
        devices = displays.map { display in
            makeDevice(
                from: display,
                scalingStore: scalingStore,
                inputSwitchStore: inputSwitchStore
            )
        }
        cachedDeviceSignature = signature

        let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(since: startedAt)
        DisplayPilotLog.performance.info("Display hardware snapshot refreshed for \(displays.count, privacy: .public) displays in \(elapsed, privacy: .public) ms")
    }

    func invalidateCache() {
        cachedDeviceSignature = []
    }

    func ddcControls(for display: DimmableDisplay) -> [DDCControlState] {
        ddcControlStatesByDisplayID[Self.displayKey(for: display)] ?? []
    }

    func controlState(_ feature: DDCVCPFeature, for display: DimmableDisplay) -> DDCControlState? {
        ddcControls(for: display).first { $0.feature == feature }
    }

    func nativeBrightness(for display: DimmableDisplay) -> Double? {
        nativeBrightnessByDisplayID[Self.displayKey(for: display)]
    }
}
