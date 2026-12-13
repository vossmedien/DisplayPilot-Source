import Foundation

@MainActor
final class DisplayScalingStore: ObservableObject {
    static let shared = DisplayScalingStore()

    @Published var optionsByDisplayID: [UInt32: [DisplayScaleOption]] = [:]
    @Published var isWorking = false
    @Published var lastError: String?
    @Published var lastMessage: String?

    let service: DisplayScalingControlling
    let featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    let recoveryAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    var cachedDisplaySignature: [String] = []
    var operationGeneration: UInt64 = 0
    var isFeatureRuntimeSuspended = false
    var isSessionSecuritySuspended = false

    init(
        service: DisplayScalingControlling = DisplayScalingService(),
        featureAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true },
        recoveryAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.service = service
        self.featureAccessProvider = featureAccessProvider
        self.recoveryAccessProvider = recoveryAccessProvider
    }

    var hasDisplayControlAccess: Bool {
        guard !isSessionSecuritySuspended else { return false }
        return (!isFeatureRuntimeSuspended && featureAccessProvider(.displayControl))
            || (
                WorkspaceFeatureRecoveryContext.permits(.displayControl)
                    && recoveryAccessProvider(.displayControl)
            )
    }

    func suspendForFeatureAccess() {
        isFeatureRuntimeSuspended = true
        operationGeneration &+= 1
        isWorking = false
        invalidateCache()
    }

    func resumeAfterFeatureAccess() {
        isFeatureRuntimeSuspended = false
        invalidateCache()
    }

    func beginSessionSecuritySuspension() {
        isSessionSecuritySuspended = true
        suspendForFeatureAccess()
    }

    func resumeAfterSessionSecurity() {
        isSessionSecuritySuspended = false
        resumeAfterFeatureAccess()
    }

    func invalidateCache() {
        cachedDisplaySignature = []
    }

    static func profileKey(for display: DimmableDisplay) -> String {
        display.persistentID ?? "display-\(display.id)"
    }
}
