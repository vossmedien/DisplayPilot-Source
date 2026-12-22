import Combine
import Foundation

enum ClipboardSyncRuntimeState: Equatable, Sendable {
    case disabled
    case preparing
    case syncing
    case upToDate
    case failed
}

@MainActor
final class ClipboardSyncStore: ObservableObject {
    typealias ServiceFactory = @MainActor (
        any ClipboardRepositoryAccess,
        any ClipboardSyncCryptographic
    ) async throws -> any ClipboardDeviceSyncing
    typealias CloudEntitlementChecker = @MainActor (String) -> Bool

    @Published var state: ClipboardSyncRuntimeState = .disabled
    @Published var protectedVaultState: ProtectedVaultSyncState = .disabled
    @Published var protectedVaultError: String?
    @Published var lastSyncedAt: Date?
    @Published var errorMessage: String?
    @Published var keyFingerprint: String?
    @Published var devices: [ClipboardSyncDevice] = []
    @Published var deviceMembers: [DeviceSyncVisibleMember] = []
    @Published var isDeviceGroupConfigured = false
    @Published var pairingInvitation: DeviceSyncPairingInvitation?
    @Published var incomingPairing: DeviceSyncIncomingPairing?
    @Published var joinPreview: DeviceSyncJoinPreview?
    @Published var deviceSyncAvailability: DeviceSyncAvailability = .checking
    @Published var deviceSyncRequiresRecoveryConfirmation = false
    @Published var pendingDeviceRecoveryCode: String?
    @Published private(set) var sensitiveUIEpoch = 0

    let settingsStore: DisplayPilotSettingsStore
    let repositoryProvider: ClipboardRepositoryProvider
    let crypto: any ClipboardSyncCryptographic
    let deviceSyncManager: DeviceSyncManager
    let sensitiveVault: SensitiveClipboardVaultService?
    let cloudContainerIdentifier: String
    let cloudEntitlementChecker: CloudEntitlementChecker
    let featureAvailabilityProvider: @MainActor () -> Bool
    var activeCrypto: any ClipboardSyncCryptographic
    let serviceFactory: ServiceFactory
    let usesInjectedServiceFactory: Bool
    var service: (any ClipboardDeviceSyncing)?
    var protectedVaultService: ProtectedVaultSyncService?
    var activeProtectedVaultProvider: ClipboardSyncProvider?
    var activeProvider: ClipboardSyncProvider?
    var settingsCancellable: AnyCancellable?
    var libraryCancellable: AnyCancellable?
    var vaultLockCancellable: AnyCancellable?
    var syncTask: Task<Void, Never>?
    var periodicTask: Task<Void, Never>?
    var deviceConfigurationTask: Task<Void, Never>?
    var sensitiveUIOperationCancellations: [UUID: @Sendable () -> Void] = [:]
    var generation = 0
    var runningSyncGeneration: Int?
    var followUpSyncDelay: Duration?
    var deviceConfigurationRefreshGeneration = 0
    var isPrivacySuspended = false
    var resumesAfterSessionSecurity = false
    var sessionSecurityCleanupStarted = false
    var sessionSecurityPurgeStarted = false
    var sessionSecurityGeneration = 0
    var sessionSecurityCleanupTask: Task<Void, Never>?
    var runtimeCleanupTask: Task<Void, Never>?
    var runtimeCleanupGeneration = 0
    var runtimeOperationTasks: [UUID: Task<Void, Error>] = [:]
    var lastDevicePublicationAt: Date?
    var onRemoteChanges: (() -> Void)?

    func advanceSensitiveUIEpoch() {
        sensitiveUIEpoch &+= 1
    }

    init(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        crypto: any ClipboardSyncCryptographic = ClipboardSyncCryptoService(),
        cloudContainerIdentifier: String = DistributionProfile.current.cloudKitContainerIdentifier,
        cloudEntitlementChecker: @escaping CloudEntitlementChecker = ClipboardCloudEntitlementReader.allowsCloudKit,
        deviceSyncManager: DeviceSyncManager? = nil,
        sensitiveVault: SensitiveClipboardVaultService? = .shared,
        serviceFactory: ServiceFactory? = nil,
        featureAvailabilityProvider: @escaping @MainActor () -> Bool = { true }
    ) {
        self.settingsStore = settingsStore
        self.repositoryProvider = repositoryProvider
        self.sensitiveVault = sensitiveVault
        self.cloudContainerIdentifier = cloudContainerIdentifier
        self.cloudEntitlementChecker = cloudEntitlementChecker
        self.crypto = crypto
        activeCrypto = crypto
        self.deviceSyncManager = deviceSyncManager ?? DeviceSyncManager(
            baseURL: nil,
            allowsLocalHTTP: false,
            keyStore: VolatileClipboardKeyStore()
        )
        self.featureAvailabilityProvider = featureAvailabilityProvider
        usesInjectedServiceFactory = serviceFactory != nil
        let localDeviceIdentifier = settingsStore.localDevice.identifier
        self.serviceFactory = serviceFactory ?? { [weak settingsStore] repository, crypto in
            guard cloudEntitlementChecker(cloudContainerIdentifier) else {
                throw ClipboardCloudSyncError.missingEntitlement
            }
            let cloud = CloudKitClipboardSyncService(
                containerIdentifier: cloudContainerIdentifier,
                stateReader: {
                    try await repository.syncMetadata(scope: .iCloudPrivate, for: "cloudKitSyncEngineState")
                },
                stateWriter: {
                    try await repository.setSyncMetadata($0, scope: .iCloudPrivate, for: "cloudKitSyncEngineState")
                }
            )
            return ClipboardSyncService(
                repository: repository,
                crypto: crypto,
                transport: cloud,
                localDeviceIdentifier: localDeviceIdentifier,
                includesHistory: { @MainActor [weak settingsStore] in
                    settingsStore?.settings.clipboard.syncsHistory ?? false
                }
            )
        }
    }

    func recoveryCode() async throws -> String {
        guard !isPrivacySuspended else { throw ClipboardSyncError.keyUnavailable }
        let usesDeviceSync = settingsStore.settings.clipboard.syncProvider == .displayPilotDevices
            || isDeviceGroupConfigured
        let provider: ClipboardSyncProvider = usesDeviceSync ? .displayPilotDevices : .iCloud
        return try await withTrackedSensitiveUIOperation(
            for: provider,
            supersedesDeviceConfiguration: false
        ) { [weak self] epoch in
            guard let self else { throw CancellationError() }
            let code = if usesDeviceSync {
                try await deviceSyncManager.recoveryCode()
            } else {
                try await crypto.recoveryCode()
            }
            try validateSensitiveUIOperation(epoch, provider: provider)
            return code
        }
    }

    func importRecoveryCode(_ value: String) async throws {
        guard !isPrivacySuspended else { throw ClipboardSyncError.keyUnavailable }
        guard !settingsStore.settings.clipboard.isSyncEnabled else {
            throw ClipboardSyncError.keyUnavailable
        }
        let normalizedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let importsDeviceGroup = normalizedValue.hasPrefix("DPR1.")
        let provider: ClipboardSyncProvider = importsDeviceGroup ? .displayPilotDevices : .iCloud
        try await withTrackedSensitiveUIOperation(for: provider) { [weak self] epoch in
            guard let self else { throw CancellationError() }
            if importsDeviceGroup {
                _ = try await deviceSyncManager.joinWithRecoveryCode(
                    normalizedValue,
                    alias: settingsStore.localDevice.name,
                    appVersion: appVersion
                )
                try validateSensitiveUIOperation(epoch, provider: provider)
                try await deviceSyncManager.confirmActivation()
                try validateSensitiveUIOperation(epoch, provider: provider)
                isDeviceGroupConfigured = true
                deviceSyncRequiresRecoveryConfirmation = false
                settingsStore.updateClipboardSettings { $0.syncProvider = .displayPilotDevices }
                scheduleSync(delay: .zero)
            } else {
                try await crypto.importRecoveryCode(normalizedValue)
                try validateSensitiveUIOperation(epoch, provider: provider)
                let fingerprint = try await crypto.keyFingerprint()
                try validateSensitiveUIOperation(epoch, provider: provider)
                keyFingerprint = fingerprint
            }
        }
    }

    func send(_ item: ClipboardItem, to device: ClipboardSyncDevice) async throws {
        let operationID = UUID()
        let operation = Task { @MainActor [weak self] in
            guard let self else { throw CancellationError() }
            let targetGeneration = generation
            let provider = settingsStore.settings.clipboard.syncProvider
            try validateSyncOperation(generation: targetGeneration, provider: provider)
            guard let service, activeProvider == provider, state == .upToDate else {
                throw ClipboardSyncError.deviceUnavailable
            }
            do {
                try await service.send(item, toDeviceIdentifier: device.id)
            } catch {
                try validateSyncOperation(generation: targetGeneration, provider: provider)
                throw error
            }
            try validateSyncOperation(generation: targetGeneration, provider: provider)
        }
        runtimeOperationTasks[operationID] = operation
        defer { runtimeOperationTasks.removeValue(forKey: operationID) }
        try await withTaskCancellationHandler {
            try await operation.value
        } onCancel: {
            operation.cancel()
        }
    }

}
