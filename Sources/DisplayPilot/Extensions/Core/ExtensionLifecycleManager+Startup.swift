import Foundation

extension ExtensionLifecycleManager {
    func startExtension(_ extensionID: DisplayPilotExtensionID, generation: UInt64) async {
        let interval = DisplayPilotPerformanceTracer.begin("Extension-Start", budgetMilliseconds: 250)
        defer { DisplayPilotPerformanceTracer.end(interval) }
        guard transitionIsCurrent(generation), desiredEnabledIDs.contains(extensionID),
              activeExtensions[extensionID] == nil else { return }
        states[extensionID] = .starting
        var acquiredContext: DisplayPilotExtensionContext?
        var acquiredInstance: (any DisplayPilotExtension)?
        let failureState: DisplayPilotExtensionRuntimeState

        do {
            let descriptor = await registry.descriptor(id: extensionID)
            try requireCurrentStart(extensionID, generation: generation)
            guard let descriptor else { throw DisplayPilotExtensionError.unavailable(extensionID) }
            let context = try await contextProvider(descriptor)
            acquiredContext = context
            try requireCurrentStart(extensionID, generation: generation)
            let missing = await context.permissionResolver.missingPermissions(descriptor.requiredPermissions)
            try requireCurrentStart(extensionID, generation: generation)
            guard missing.isEmpty else { throw DisplayPilotExtensionError.permissionMissing(missing) }
            try await context.dataStore.prepare()
            try requireCurrentStart(extensionID, generation: generation)
            let instance = try await registry.makeExtension(id: extensionID)
            acquiredInstance = instance
            try requireCurrentStart(extensionID, generation: generation)
            try await instance.start(context: context)
            try requireCurrentStart(extensionID, generation: generation)
            let missingAfterStart = await context.permissionResolver.missingPermissions(descriptor.requiredPermissions)
            try requireCurrentStart(extensionID, generation: generation)
            guard missingAfterStart.isEmpty else {
                throw DisplayPilotExtensionError.permissionMissing(missingAfterStart)
            }
            activeExtensions[extensionID] = ActiveExtension(instance: instance, context: context)
            states[extensionID] = .active
            return
        } catch is CancellationError {
            failureState = .inactive
        } catch let error as DisplayPilotExtensionError {
            if case .permissionMissing(let missing) = error {
                failureState = .permissionMissing(missing)
            } else {
                failureState = .failed(code: Self.errorCode(error))
            }
        } catch {
            failureState = .failed(code: "start-failed")
        }

        await cleanUpExtension(instance: acquiredInstance, context: acquiredContext)
        states[extensionID] = transitionIsCurrent(generation) ? failureState : .inactive
    }
}
