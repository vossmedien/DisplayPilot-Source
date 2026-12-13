import Foundation

@MainActor
extension ClipboardSyncStore {
    func withTrackedSensitiveUIOperation<Output: Sendable>(
        for provider: ClipboardSyncProvider,
        supersedesDeviceConfiguration: Bool = true,
        _ operation: @escaping @MainActor @Sendable (Int) async throws -> Output
    ) async throws -> Output {
        if supersedesDeviceConfiguration {
            deviceConfigurationRefreshGeneration &+= 1
            deviceConfigurationTask?.cancel()
            deviceConfigurationTask = nil
        }
        let superseded = Array(sensitiveUIOperationCancellations.values)
        sensitiveUIOperationCancellations.removeAll()
        superseded.forEach { $0() }
        let operationID = UUID()
        let epoch = sensitiveUIEpoch
        let task = Task { @MainActor [weak self] in
            guard let self else { throw CancellationError() }
            try validateSensitiveUIOperation(epoch, provider: provider)
            do {
                let output = try await operation(epoch)
                try validateSensitiveUIOperation(epoch, provider: provider)
                return output
            } catch {
                // Normalize any late transport/credential error to cancellation
                // once the owning session, feature, or generation is gone.
                try validateSensitiveUIOperation(epoch, provider: provider)
                throw error
            }
        }
        sensitiveUIOperationCancellations[operationID] = { task.cancel() }
        defer { sensitiveUIOperationCancellations.removeValue(forKey: operationID) }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func performSensitiveDeviceUIOperation(
        supersedesDeviceConfiguration: Bool = true,
        _ operation: @escaping @MainActor @Sendable (Int) async throws -> Void
    ) async {
        errorMessage = nil
        do {
            try await withTrackedSensitiveUIOperation(
                for: .displayPilotDevices,
                supersedesDeviceConfiguration: supersedesDeviceConfiguration,
                operation
            )
        } catch {
            guard !(error is CancellationError),
                  !Task.isCancelled,
                  hasOperationalAccess(for: .displayPilotDevices),
                  !isPrivacySuspended
            else { return }
            errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }

    func validateSensitiveUIOperation(
        _ epoch: Int,
        provider: ClipboardSyncProvider
    ) throws {
        try Task.checkCancellation()
        guard epoch == sensitiveUIEpoch, !isPrivacySuspended else {
            throw CancellationError()
        }
        try requireOperationalAccess(for: provider)
    }

    func cancelSensitiveUIOperations(clearPublishedState: Bool) {
        deviceSyncManager.invalidatePendingSensitiveOperations()
        advanceSensitiveUIEpoch()
        deviceConfigurationRefreshGeneration &+= 1
        deviceConfigurationTask?.cancel()
        deviceConfigurationTask = nil
        let cancellations = Array(sensitiveUIOperationCancellations.values)
        sensitiveUIOperationCancellations.removeAll()
        cancellations.forEach { $0() }
        guard clearPublishedState else { return }
        pairingInvitation = nil
        incomingPairing = nil
        joinPreview = nil
        deviceSyncRequiresRecoveryConfirmation = false
        pendingDeviceRecoveryCode = nil
    }
}
