import Foundation

actor ExtensionLifecycleManager {
    typealias ContextProvider = @Sendable (DisplayPilotExtensionDescriptor) async throws -> DisplayPilotExtensionContext

    struct ActiveExtension {
        let instance: any DisplayPilotExtension
        let context: DisplayPilotExtensionContext
    }

    enum TransitionRequest: Equatable, Sendable {
        case reconcile(ExtensionPlatformSettings)
        case stop(Set<DisplayPilotExtensionID>)
        case stopAll
    }

    struct Transition {
        let request: TransitionRequest
        let generation: UInt64
        let task: Task<Void, Never>
    }

    let registry: DisplayPilotExtensionRegistry
    let contextProvider: ContextProvider
    var activeExtensions: [DisplayPilotExtensionID: ActiveExtension] = [:]
    var states: [DisplayPilotExtensionID: DisplayPilotExtensionRuntimeState] = [:]
    var desiredEnabledIDs: Set<DisplayPilotExtensionID> = []
    var isSessionSecuritySuspended = false
    var transitionGeneration: UInt64 = 0
    var transition: Transition?

    init(
        registry: DisplayPilotExtensionRegistry,
        contextProvider: @escaping ContextProvider
    ) {
        self.registry = registry
        self.contextProvider = contextProvider
    }

    func reconcile(settings: ExtensionPlatformSettings) async {
        guard !isSessionSecuritySuspended, !Task.isCancelled else { return }
        await enqueueTransition(.reconcile(settings))
    }

    func stopAll() async {
        await enqueueTransition(.stopAll)
    }

    func stop(extensionIDs: Set<DisplayPilotExtensionID>) async {
        guard !extensionIDs.isEmpty else { return }
        await enqueueTransition(.stop(extensionIDs))
    }

    func execute(_ command: DisplayPilotExtensionCommand) async throws -> DisplayPilotExtensionCommandResult {
        guard !isSessionSecuritySuspended, desiredEnabledIDs.contains(command.extensionID) else {
            throw DisplayPilotExtensionError.inactive(command.extensionID)
        }
        guard let active = activeExtensions[command.extensionID] else {
            throw DisplayPilotExtensionError.inactive(command.extensionID)
        }
        guard active.instance.descriptor.commands.contains(where: { $0.id == command.commandID }) else {
            throw DisplayPilotExtensionError.unsupportedCommand(command.commandID)
        }
        guard let data = try? JSONEncoder().encode(command),
              data.count <= ExtensionPlatformLimits.maximumCommandPayloadBytes
        else {
            throw DisplayPilotExtensionError.invalidPayload
        }
        do {
            return try await active.instance.execute(command, context: active.context)
        } catch is CancellationError {
            throw DisplayPilotExtensionError.cancelled
        }
    }

    func resetData(extensionID: DisplayPilotExtensionID) async throws {
        guard !isSessionSecuritySuspended else {
            throw DisplayPilotExtensionError.inactive(extensionID)
        }
        if let active = activeExtensions[extensionID] {
            try await active.instance.resetData(context: active.context)
            return
        }
        guard let descriptor = await registry.descriptor(id: extensionID) else {
            throw DisplayPilotExtensionError.unavailable(extensionID)
        }
        let context = try await contextProvider(descriptor)
        try await context.dataStore.prepare()
        try await context.dataStore.reset(extensionID: extensionID)
        await context.dataStore.close()
    }

    func runtimeStates() -> [DisplayPilotExtensionID: DisplayPilotExtensionRuntimeState] {
        states
    }

    func activeExtensionIDs() -> Set<DisplayPilotExtensionID> {
        Set(activeExtensions.keys)
    }

    func finderCutPasteIsArmed() async -> Bool {
        guard !isSessionSecuritySuspended else { return false }
        let generation = transitionGeneration
        guard let active = activeExtensions[.finderCutPaste],
              let statusProvider = active.instance as? any FinderCutPasteStatusProviding
        else { return false }
        let isArmed = await statusProvider.isCutArmed()
        return generation == transitionGeneration && !isSessionSecuritySuspended
            && desiredEnabledIDs.contains(.finderCutPaste) && isArmed
    }

    func suspendForSessionSecurity() async {
        guard !isSessionSecuritySuspended else {
            await stopAll()
            return
        }
        isSessionSecuritySuspended = true
        desiredEnabledIDs.removeAll()
        await stopAll()
    }

    func purgeForSessionSecurity() async {
        await suspendForSessionSecurity()
        await stopAll()
    }

    func resumeAfterSessionSecurity(settings: ExtensionPlatformSettings) async {
        guard isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = false
        await reconcile(settings: settings)
    }

    static func errorCode(_ error: DisplayPilotExtensionError) -> String {
        switch error {
        case .invalidDescriptor: "invalid-descriptor"
        case .duplicateRegistration: "duplicate-registration"
        case .unavailable: "unavailable"
        case .inactive: "inactive"
        case .unsupportedCommand: "unsupported-command"
        case .invalidPayload: "invalid-payload"
        case .capabilityDenied: "capability-denied"
        case .productAccessRequired: "product-access-required"
        case .permissionMissing: "permission-missing"
        case .storageLimitExceeded: "storage-limit"
        case .invalidStorageKey: "invalid-storage-key"
        case .conflictingApplication(let bundleIdentifier):
            bundleIdentifier == FinderCutPasteConflictPolicy.commandXBundleIdentifier
                ? "command-x-running"
                : "application-conflict"
        case .cancelled: "cancelled"
        }
    }
}
