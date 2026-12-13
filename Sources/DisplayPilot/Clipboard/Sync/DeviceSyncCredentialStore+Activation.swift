import Foundation

extension DeviceSyncCredentialStore {
    func isActivationConfirmed(
        assumeLegacyActive: Bool,
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {
            try Task.checkCancellation()
        }
    ) async throws -> Bool {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try mutationIsCurrent()
        guard let state = try await localStateAssumingMutationLock() else { return false }
        guard let markerData = try await keyStore.data(for: .deviceSyncActivation),
              let marker = String(data: markerData, encoding: .utf8)
        else {
            // Builds predating the recovery confirmation gate had no marker. Preserve
            // an already active provider during migration instead of disabling sync.
            if assumeLegacyActive {
                try await persistWithRollbackAssumingMutationLock([
                    (.deviceSyncActivation, Data("confirmed:\(state.groupIdentifier)".utf8))
                ], validating: mutationIsCurrent)
                return true
            }
            try await persistWithRollbackAssumingMutationLock([
                (.deviceSyncActivation, Data("pending:\(state.groupIdentifier)".utf8))
            ], validating: mutationIsCurrent)
            return false
        }
        return marker == "confirmed:\(state.groupIdentifier)"
    }

    func confirmActivation(
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {
            try Task.checkCancellation()
        }
    ) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try mutationIsCurrent()
        guard let state = try await localStateAssumingMutationLock() else {
            throw DeviceSyncError.notConfigured
        }
        try await persistWithRollbackAssumingMutationLock([
            (.deviceSyncActivation, Data("confirmed:\(state.groupIdentifier)".utf8))
        ], validating: mutationIsCurrent)
    }

    func markActivationPending(matching groupIdentifier: String) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        guard let state = try await localStateAssumingMutationLock(),
              state.groupIdentifier == groupIdentifier
        else { return }
        try await keyStore.setData(
            Data("pending:\(state.groupIdentifier)".utf8),
            for: .deviceSyncActivation
        )
    }
}
