import AppKit
import Foundation
import LicenseCore

@MainActor
final class CommercialStateStore: ObservableObject {
    @Published var snapshot: CommercialAccessSnapshot
    @Published var devices: [CommercialDevice] = []
    @Published var isWorking = false
    @Published var statusMessage: String?
    @Published var lastError: String?
    @Published var v2AccessState: LicenseAccessState = .noReceipt
    @Published var v2ReceiptSummary: CommercialV2ReceiptSummary?
    @Published var latestReleaseCatalog: CommercialV2ReleaseCatalog?
    @Published var hubTrialActivationCode: CommercialV2HubTrialCode?
    @Published var installedReleaseAccess: InstalledReleaseAccessState
    @Published var isCommercialAccessRevalidationQuarantined = false

    let configuration: CommercialConfiguration
    let installationID: String
    let secureStore: any SecureSettingsStoring
    let definitiveDenyStore: any CommercialDefinitiveDenyStoring
    let accessRevalidationMarkerStore: any CommercialAccessRevalidationMarkerStoring
    let api: any CommercialAPIProviding
    let v2API: any CommercialV2APIProviding
    let usesV2Runtime: Bool
    let verifier: EntitlementTokenVerifier
    let trustedClock: any TrustedClockProviding
    let installedReleaseIdentity: InstalledReleaseIdentity
    let eligibleReleaseDownloader: any CommercialEligibleReleaseDownloading
    let eligibleReleaseSparklePublicKey: String?
    var lastAutomaticRefreshAttempt: Date?
    var v2InMemoryReceiptHighWater: CommercialV2ReceiptHighWater?
    @Published var isSessionNetworkSuspended = false
    var sessionNetworkGeneration: UInt64 = 0
    var hasPendingSessionNetworkRefresh = false
    var hasPendingForcedEntitlementRevalidation = false
    var isForcedEntitlementRevalidationInFlight = false
    var isForcedEntitlementRevalidationScheduled = false
    var sessionNetworkSuspensionHandler: (@MainActor () -> Void)?
    var eligibleReleaseDownloadTask: Task<CommercialEligibleReleaseStagedArtifact, Error>?
    var v2DeadlineTask: Task<Void, Never>?
    var runtimeAuthorizationDidChange: ((Bool) -> Void)?
    lazy var runtimeScheduler = CommercialRuntimeScheduler { [weak self] event in
        self?.handleRuntimeEvent(event)
    }

    init(
        configuration: CommercialConfiguration = .current(),
        secureStore: (any SecureSettingsStoring)? = nil,
        definitiveDenyStore: (any CommercialDefinitiveDenyStoring)? = nil,
        accessRevalidationMarkerStore: (any CommercialAccessRevalidationMarkerStoring)? = nil,
        api: (any CommercialAPIProviding)? = nil,
        v2API: (any CommercialV2APIProviding)? = nil,
        prefersV2Runtime: Bool? = nil,
        verifier: EntitlementTokenVerifier = EntitlementTokenVerifier(),
        trustedClock: (any TrustedClockProviding)? = nil,
        installedReleaseIdentity: InstalledReleaseIdentity? = nil,
        eligibleReleaseDownloader: any CommercialEligibleReleaseDownloading =
            CommercialEligibleReleaseDownloader(),
        eligibleReleaseSparklePublicKey: String? = nil
    ) {
        let resolvedStore = secureStore ?? SecureSettingsStoreFactory.makeDefault(
            profile: configuration.distributionProfile
        )
        self.configuration = configuration
        self.secureStore = resolvedStore
        self.definitiveDenyStore = definitiveDenyStore
            ?? CommercialDefinitiveDenyStoreFactory.makeDefault(profile: configuration.distributionProfile)
        self.accessRevalidationMarkerStore = accessRevalidationMarkerStore
            ?? CommercialAccessRevalidationMarkerStoreFactory.makeDefault(
                profile: configuration.distributionProfile
            )
        self.api = api ?? CommercialAPIClient(baseURL: configuration.apiBaseURL)
        self.v2API = v2API ?? CommercialV2APIClient(baseURL: configuration.apiBaseURL)
        self.usesV2Runtime = prefersV2Runtime ?? (api == nil)
        self.verifier = verifier
        self.trustedClock = trustedClock ?? TrustedClock(secureStore: resolvedStore)
        self.eligibleReleaseDownloader = eligibleReleaseDownloader
        self.eligibleReleaseSparklePublicKey = eligibleReleaseSparklePublicKey
            ?? (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)
        let resolvedReleaseIdentity = installedReleaseIdentity
            ?? InstalledReleaseIdentity.current(configuration: configuration)
        self.installedReleaseIdentity = resolvedReleaseIdentity
        self.installedReleaseAccess = InstalledReleasePolicy.initialAccess(
            identity: resolvedReleaseIdentity,
            secureStore: resolvedStore
        )
        self.installationID = (try? InstallationIdentityStore(secureStore: resolvedStore).loadOrCreate())
            ?? UUID().uuidString.lowercased()
        if !configuration.isOperational, configuration.enforcesCommerce {
            self.snapshot = .configurationInvalid()
        } else if configuration.enforcesCommerce {
            self.snapshot = .notStarted()
        } else {
            self.snapshot = .internalAccess()
        }
        if configuration.enforcesCommerce, configuration.isOperational {
            initializeCommercialAccessRevalidationQuarantine()
        }
        if configuration.enforcesCommerce, configuration.isOperational, usesV2Runtime {
            reEvaluateCachedV2Receipt()
        } else if configuration.enforcesCommerce, configuration.isOperational {
            reEvaluateCachedEntitlement()
        }
    }

    var state: CommercialEntitlementState { snapshot.state }
    var allowsProductActions: Bool { allows(.createRecording) }
    var allowsSessionNetworkRequests: Bool { !isSessionNetworkSuspended }
    var featureAccessTier: DisplayPilotProductTier {
        guard configuration.enforcesCommerce else { return .managedFull }
        if isManagedFullAccessActive { return .managedFull }
        return allowsProductActions ? .pro : .free
    }
    var enforcesFeatureTierGates: Bool { ProductPolicy.current.featureTierGatesEnabled }

    func featureAccessState(
        for descriptor: DisplayPilotFeatureDescriptor
    ) -> DisplayPilotFeatureAccessState {
        DisplayPilotFeatureAccessPolicy.state(
            for: descriptor,
            currentTier: featureAccessTier,
            enforcesTierGates: enforcesFeatureTierGates
        )
    }
    var allowsApplicationRuntime: Bool {
        guard configuration.isOperational else { return false }
        return !configuration.enforcesCommerce || installedReleaseAccess.permitsRuntime
    }
    var isCommerceVisible: Bool { configuration.flavor != .appStore }
    var currentReleaseRequiresNewLicense: Bool {
        guard installedReleaseAccess.requiresNewLicense else { return false }
        if case .perpetualActive = v2AccessState { return true }
        return false
    }
    var allowsUpdateChecks: Bool {
        guard configuration.enforcesCommerce else { return true }
        guard !isCommercialAccessRevalidationQuarantined else { return false }
        if usesV2Runtime {
            if case .perpetualActive = v2AccessState { return true }
            return false
        }
        return state == .licensed
    }

    func allows(_ capability: ProductCapability) -> Bool {
        guard configuration.enforcesCommerce else { return true }
        guard configuration.isOperational, installedReleaseAccess.permitsRuntime else { return false }
        if isCommercialAccessRevalidationQuarantined {
            return capability == .readExistingData || capability == .exportExistingData
        }
        if usesV2Runtime {
            return ProductAccessEvaluator.allows(capability, state: v2AccessState)
        }
        if capability == .readExistingData || capability == .exportExistingData { return true }
        return snapshot.allowsProductActions
    }

    func clearLocalCommercialState() {
        var removalError: (any Error)?
        for key in [
            SecureSettingKey.commercialEntitlementToken,
            .commercialProductReceiptV2,
            .commercialLicenseKey
        ] {
            do {
                try secureStore.removeValue(for: key)
            } catch {
                removalError = removalError ?? error
            }
        }
        if removalError == nil {
            do {
                try accessRevalidationMarkerStore.clearRequired()
            } catch {
                removalError = error
            }
        }
        devices = []
        v2DeadlineTask?.cancel()
        v2DeadlineTask = nil
        if let removalError {
            // A Keychain delete can fail after another item was already
            // removed. Re-evaluate the remaining persisted authority instead
            // of either keeping stale access in memory or claiming success.
            if usesV2Runtime {
                reEvaluateCachedV2Receipt()
            } else {
                reEvaluateCachedEntitlement()
            }
            statusMessage = nil
            lastError = L10n.format(
                "commercial.error.localStateClearFailed",
                "Der lokale Lizenzstatus konnte nicht vollständig aus der Keychain entfernt werden: %@",
                PrivacyRedactor.redactSensitiveText(removalError.localizedDescription)
            )
            return
        }
        v2AccessState = .noReceipt
        v2ReceiptSummary = nil
        latestReleaseCatalog = nil
        hubTrialActivationCode = nil
        isCommercialAccessRevalidationQuarantined = false
        if !configuration.isOperational, configuration.enforcesCommerce {
            snapshot = .configurationInvalid()
        } else {
            snapshot = configuration.enforcesCommerce ? .notStarted() : .internalAccess()
        }
        scheduleCurrentDeadline()
        statusMessage = L10n.string(
            "commercial.message.localStateCleared",
            "Der lokale Lizenzstatus wurde entfernt."
        )
        lastError = nil
    }

    func stopRuntimeMonitoring() {
        runtimeScheduler.stop()
        v2DeadlineTask?.cancel()
        v2DeadlineTask = nil
    }

    func handleWake() {
        handleRuntimeEvent(.wake)
    }

    func handleSystemClockChange() {
        handleRuntimeEvent(.systemClockChanged)
    }

}
