import Foundation

struct WorkspaceFeatureRecoveryPermit: Sendable {
    fileprivate let transactionID: UUID
    private let featureIDs: Set<DisplayPilotFeatureID>

    fileprivate init(
        transactionID: UUID = UUID(),
        featureIDs: Set<DisplayPilotFeatureID>
    ) {
        self.transactionID = transactionID
        self.featureIDs = featureIDs
    }

    func permits(_ id: DisplayPilotFeatureID) -> Bool {
        featureIDs.contains(id)
    }

    func belongs(to other: WorkspaceFeatureRecoveryPermit) -> Bool {
        transactionID == other.transactionID
    }
}

enum WorkspaceFeatureRecoveryContext {
    @TaskLocal static var permit: WorkspaceFeatureRecoveryPermit?

    @MainActor
    static func permits(_ id: DisplayPilotFeatureID) -> Bool {
        guard let permit else { return false }
        return WorkspaceFeatureRecoveryRegistry.isActive(permit) && permit.permits(id)
    }

    @MainActor
    static func withPermit<T>(
        _ permit: WorkspaceFeatureRecoveryPermit,
        operation: nonisolated(nonsending) () async throws -> T
    ) async rethrows -> T {
        try await $permit.withValue(permit, operation: operation)
    }
}

private final class WorkspaceFeatureRecoveryRegistryState: @unchecked Sendable {
    private let lock = NSLock()
    private var activeTransactionIDs = Set<UUID>()

    func activate(_ permit: WorkspaceFeatureRecoveryPermit) {
        lock.lock()
        defer { lock.unlock() }
        activeTransactionIDs.insert(permit.transactionID)
    }

    func revoke(_ permit: WorkspaceFeatureRecoveryPermit) {
        lock.lock()
        defer { lock.unlock() }
        activeTransactionIDs.remove(permit.transactionID)
    }

    func isActive(_ permit: WorkspaceFeatureRecoveryPermit) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeTransactionIDs.contains(permit.transactionID)
    }
}

private enum WorkspaceFeatureRecoveryRegistry {
    private static let state = WorkspaceFeatureRecoveryRegistryState()

    static func activate(_ permit: WorkspaceFeatureRecoveryPermit) {
        state.activate(permit)
    }

    static func revoke(_ permit: WorkspaceFeatureRecoveryPermit) {
        state.revoke(permit)
    }

    static func isActive(_ permit: WorkspaceFeatureRecoveryPermit) -> Bool {
        state.isActive(permit)
    }
}

enum WorkspaceFeatureRecoveryPolicy {
    @MainActor
    static func authorizedPermit(
        for operations: [WorkspaceAutopilotOperation],
        featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider,
        optionalFeatureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider? = nil
    ) -> WorkspaceFeatureRecoveryPermit? {
        let requiredIDs = featureIDsIncludingDependencies(
            operations.reduce(into: Set<DisplayPilotFeatureID>()) {
                $0.formUnion($1.requiredFeatureIDs)
                $0.formUnion($1.requiredMutationFeatureIDs)
            }
        )
        guard requiredIDs.allSatisfy(featureAccessProvider) else { return nil }
        let optionalIDs = operations
            .reduce(into: Set<DisplayPilotFeatureID>()) {
                $0.formUnion(optionalFeatureIDs(for: $1))
            }
            .filter { id in
                optionalFeatureAccessProvider?(id) ?? featureAccessProvider(id)
            }
        let permit = WorkspaceFeatureRecoveryPermit(
            featureIDs: requiredIDs.union(featureIDsIncludingDependencies(optionalIDs))
        )
        WorkspaceFeatureRecoveryRegistry.activate(permit)
        return permit
    }

    @MainActor
    static func authorizes(
        _ permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation,
        featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    ) -> Bool {
        let requiredIDs = operation.requiredFeatureIDs.union(operation.requiredMutationFeatureIDs)
        return WorkspaceFeatureRecoveryRegistry.isActive(permit)
            && featureIDsIncludingDependencies(requiredIDs).allSatisfy {
            permit.permits($0) && featureAccessProvider($0)
        }
    }

    static func revoke(_ permit: WorkspaceFeatureRecoveryPermit?) {
        guard let permit else { return }
        WorkspaceFeatureRecoveryRegistry.revoke(permit)
    }

    static func isActive(_ permit: WorkspaceFeatureRecoveryPermit) -> Bool {
        WorkspaceFeatureRecoveryRegistry.isActive(permit)
    }

    private static func optionalFeatureIDs(
        for operation: WorkspaceAutopilotOperation
    ) -> Set<DisplayPilotFeatureID> {
        switch operation {
        case .inputRoute, .power:
            // webOS recovery needs the network feature, while DDC recovery must
            // remain possible when network control is commercially unavailable.
            [.localNetworkControl]
        case .windowLayout:
            // Window layouts may contain optional tab-stack state. Keep plain
            // window geometry recoverable when the tab feature is unavailable.
            [.windowTabGroups]
        default:
            []
        }
    }

    private static func featureIDsIncludingDependencies(
        _ featureIDs: Set<DisplayPilotFeatureID>
    ) -> Set<DisplayPilotFeatureID> {
        var result = featureIDs
        var pending = Array(featureIDs)
        while let id = pending.popLast() {
            guard let descriptor = DisplayPilotFeatureCatalog.coreDescriptor(id: id) else {
                continue
            }
            for dependencyID in descriptor.dependencies where result.insert(dependencyID).inserted {
                pending.append(dependencyID)
            }
        }
        return result
    }
}
