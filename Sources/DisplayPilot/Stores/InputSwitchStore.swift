import Combine
import CoreGraphics
import Foundation

@MainActor
final class InputSwitchStore: ObservableObject {
    static let shared = InputSwitchStore()

    @Published var lgHost: String {
        didSet {
            settingsStore.updateInputSettings { $0.lgHost = lgHost }
            resetLGVolumeReadCache()
            refreshLGTrustState()
        }
    }

    @Published var lgClientKey: String {
        didSet { settingsStore.updateInputSettings { $0.lgClientKey = lgClientKey } }
    }

    @Published var lgMACAddress: String {
        didSet { settingsStore.updateInputSettings { $0.lgMACAddress = lgMACAddress } }
    }

    @Published var lgUsesSecureWebSocket: Bool {
        didSet {
            settingsStore.updateInputSettings { $0.lgUsesSecureWebSocket = lgUsesSecureWebSocket }
            resetLGVolumeReadCache()
        }
    }

    @Published var ultrawideUsesPhysicalPower: Bool {
        didSet { settingsStore.updatePowerSettings { $0.ultrawideUsesPhysicalPower = ultrawideUsesPhysicalPower } }
    }

    @Published var ultrawidePhysicalPowerStrategy: DDCPhysicalPowerStrategy {
        didSet { settingsStore.updatePowerSettings { $0.ultrawidePhysicalPowerStrategy = ultrawidePhysicalPowerStrategy } }
    }

    @Published var physicalPowerByDisplayID: [String: DisplayPhysicalPowerSettings] = [:]
    @Published var isWorking = false
    @Published var workingSourceID: String?
    @Published var isDiscoveringLG = false
    @Published var isReadingInputs = false
    @Published var isReadingLGVolume = false
    @Published var isProbingDDC = false
    @Published var ddcDiagnostics: [DDCBridgeDiagnostic] = []
    @Published var ddcLastMessage: String?
    @Published var ddcLastError: String?
    @Published var lastMessage: String?
    @Published var lastError: String?
    @Published var needsLGPairingRepair = false
    @Published var needsLGTrustRepair = false
    @Published var lgTrustState: WebOSTrustBindingState = .unconfigured
    @Published var powerStateByTargetID: [String: DisplayPowerCommandState] = [:]
    @Published var currentSourceIDByDeviceID: [String: String] = [:]
    @Published var lgVolume: Double?
    @Published var lgMuted: Bool?
    @Published var followsFocusedDisplayForVolumeKeys: Bool {
        didSet {
            guard oldValue != followsFocusedDisplayForVolumeKeys else {
                return
            }

            settingsStore.setFollowsFocusedDisplayForVolumeKeys(followsFocusedDisplayForVolumeKeys)
            if !followsFocusedDisplayForVolumeKeys {
                setFocusedVolumeError(nil)
            }
        }
    }
    @Published var focusedVolumeError: String?
    @Published var routingProfiles: [InputRoutingProfile] = []
    @Published var activeRoutingProfileID: String?

    let devices = DisplayInputDevice.defaults
    let localDeviceName: String

    var primaryRoutingProfile: InputRoutingProfile {
        routingProfiles.first ?? InputRoutingProfile.defaultProfiles(localDeviceName: localDeviceName)[0]
    }

    let settingsStore: DisplayPilotSettingsStore
    let webOSService: WebOSInputSwitching
    let discoveryService: LGDiscovering
    let ddcService: DDCControlling
    let wakeOnLANService: WakeOnLANSending
    let systemVolumeService: SystemVolumeControlling
    let rateLimiter: HardwareCommandRateLimiter
    let fileService: InputRoutingProfileFileService
    let coreFeatureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    let localNetworkControlAccessProvider: @MainActor () -> Bool
    var lgVolumeLastReadAt: Date?
    var lgVolumeWriteTask: Task<Void, Never>?
    var lgVolumeWriteSerial: UInt64 = 0
    var hardwareActionTask: Task<Void, Never>?
    var discoveryTask: Task<Void, Never>?
    var inputReadTask: Task<Void, Never>?
    var ddcProbeTask: Task<Void, Never>?
    var lgVolumeReadTask: Task<Void, Never>?
    var featureRuntimeGeneration: UInt64 = 0
    var isSessionSecuritySuspended = false
    var resumesAfterSessionSecurity = false

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        webOSService: WebOSInputSwitching = WebOSInputSwitchingService(),
        discoveryService: LGDiscovering = LGDiscoveryService(),
        ddcService: DDCControlling = DDCInputSwitchingService(),
        wakeOnLANService: WakeOnLANSending = WakeOnLANService(),
        systemVolumeService: SystemVolumeControlling = SystemVolumeService(),
        rateLimiter: HardwareCommandRateLimiter = .shared,
        fileService: InputRoutingProfileFileService = InputRoutingProfileFileService(),
        coreFeatureAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true },
        localNetworkControlAccessProvider: @escaping @MainActor () -> Bool = { true }
    ) {
        self.settingsStore = settingsStore
        self.webOSService = webOSService
        self.discoveryService = discoveryService
        self.ddcService = ddcService
        self.wakeOnLANService = wakeOnLANService
        self.systemVolumeService = systemVolumeService
        self.rateLimiter = rateLimiter
        self.fileService = fileService
        self.coreFeatureAccessProvider = coreFeatureAccessProvider
        self.localNetworkControlAccessProvider = localNetworkControlAccessProvider
        self.localDeviceName = settingsStore.localDevice.name
        let inputSettings = settingsStore.settings.input
        let powerSettings = settingsStore.settings.power
        self.lgHost = inputSettings.lgHost
        self.lgClientKey = inputSettings.lgClientKey
        self.lgMACAddress = inputSettings.lgMACAddress
        self.lgUsesSecureWebSocket = inputSettings.lgUsesSecureWebSocket
        self.ultrawideUsesPhysicalPower = powerSettings.ultrawideUsesPhysicalPower
        self.ultrawidePhysicalPowerStrategy = powerSettings.ultrawidePhysicalPowerStrategy
        self.physicalPowerByDisplayID = powerSettings.physicalPowerByDisplayID
        self.powerStateByTargetID = powerSettings.stateByTargetID
        self.followsFocusedDisplayForVolumeKeys = settingsStore.settings.followsFocusedDisplayForVolumeKeys
        self.routingProfiles = InputRoutingProfile.normalizedProfiles(
            inputSettings.routingProfiles,
            localDeviceName: localDeviceName
        )
        self.lgTrustState = (webOSService as? any WebOSTrustManaging)?.trustState(for: inputSettings.lgHost)
            ?? .unavailable
    }
}
