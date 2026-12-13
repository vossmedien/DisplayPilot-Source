import Foundation

extension ExtensionLifecycleManager {
    /// Each transition owns its startup and cleanup until completion. New
    /// intent may invalidate old work immediately, but waits for its cleanup
    /// before acquiring resources. Identical concurrent requests share work.
    func enqueueTransition(_ request: TransitionRequest) async {
        if let transition, transition.request == request, !transition.task.isCancelled {
            await transition.task.value
            return
        }
        let previous = transition?.task
        transitionGeneration &+= 1
        let generation = transitionGeneration
        let mandatoryStops: Set<DisplayPilotExtensionID>
        switch request {
        case .reconcile(let settings):
            let nextEnabledIDs = Set(settings.statesByExtensionID.compactMap { id, state in
                state.isEnabled ? DisplayPilotExtensionID(rawValue: id) : nil
            })
            mandatoryStops = desiredEnabledIDs.subtracting(nextEnabledIDs)
            desiredEnabledIDs = nextEnabledIDs
        case .stop(let extensionIDs):
            mandatoryStops = extensionIDs
            desiredEnabledIDs.subtract(extensionIDs)
        case .stopAll:
            mandatoryStops = []
            desiredEnabledIDs.removeAll()
        }
        previous?.cancel()

        let task = Task {
            await previous?.value
            // An intervening Off remains terminal even if a newer On arrives
            // before this task runs. Only optional startup may be superseded.
            for extensionID in mandatoryStops { await self.stopActiveExtension(extensionID) }
            switch request {
            case .reconcile(let settings):
                guard self.transitionIsCurrent(generation) else { return }
                await self.performReconcile(settings: settings, generation: generation)
            case .stop:
                break
            case .stopAll:
                // Cleanup remains mandatory if a newer request cancels this
                // task. Internal helpers never enqueue or await a successor.
                await self.stopAllActiveExtensions()
            }
        }
        transition = Transition(request: request, generation: generation, task: task)
        if case .reconcile = request {
            await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
        } else {
            await task.value
        }
        if transition?.generation == generation { transition = nil }
    }

    func transitionIsCurrent(_ generation: UInt64) -> Bool {
        !Task.isCancelled && generation == transitionGeneration && !isSessionSecuritySuspended
    }

    func requireCurrentStart(_ extensionID: DisplayPilotExtensionID, generation: UInt64) throws {
        guard transitionIsCurrent(generation), desiredEnabledIDs.contains(extensionID) else {
            throw CancellationError()
        }
    }

    private func performReconcile(settings: ExtensionPlatformSettings, generation: UInt64) async {
        let descriptors = await registry.descriptors()
        guard transitionIsCurrent(generation) else { return }
        let knownIDs = Set(descriptors.map(\.id))
        let enabledIDs = Set(descriptors.compactMap { descriptor in
            settings.state(for: descriptor.id).isEnabled ? descriptor.id : nil
        })
        for extensionID in Array(activeExtensions.keys) where !enabledIDs.contains(extensionID) {
            await stopActiveExtension(extensionID)
            guard transitionIsCurrent(generation) else { return }
        }

        var permissionBlocked: Set<DisplayPilotExtensionID> = []
        for extensionID in Array(activeExtensions.keys) where enabledIDs.contains(extensionID) {
            guard let active = activeExtensions[extensionID] else { continue }
            let required = active.instance.descriptor.requiredPermissions
            let missing = await active.context.permissionResolver.missingPermissions(required)
            guard transitionIsCurrent(generation) else { return }
            guard !missing.isEmpty else { continue }
            await stopActiveExtension(extensionID)
            guard transitionIsCurrent(generation) else { return }
            states[extensionID] = .permissionMissing(missing)
            permissionBlocked.insert(extensionID)
        }

        for extensionID in enabledIDs.sorted(by: { $0.rawValue < $1.rawValue })
        where activeExtensions[extensionID] == nil && !permissionBlocked.contains(extensionID) {
            await startExtension(extensionID, generation: generation)
            guard transitionIsCurrent(generation) else { return }
        }
        states = states.filter { knownIDs.contains($0.key) }
        for extensionID in knownIDs where states[extensionID] == nil {
            states[extensionID] = .inactive
        }
    }

    private func stopAllActiveExtensions() async {
        for extensionID in Array(activeExtensions.keys) {
            await stopActiveExtension(extensionID)
        }
    }

    private func stopActiveExtension(_ extensionID: DisplayPilotExtensionID) async {
        let interval = DisplayPilotPerformanceTracer.begin("Extension-Stop", budgetMilliseconds: 100)
        defer { DisplayPilotPerformanceTracer.end(interval) }
        guard let active = activeExtensions.removeValue(forKey: extensionID) else {
            states[extensionID] = .inactive
            return
        }
        await cleanUpExtension(instance: active.instance, context: active.context)
        states[extensionID] = .inactive
    }

    func cleanUpExtension(
        instance: (any DisplayPilotExtension)?,
        context: DisplayPilotExtensionContext?
    ) async {
        // A fresh task does not inherit cancellation. All callers await it;
        // no subsequent transition can start or close shared storage early.
        let cleanup = Task {
            if let instance { await instance.stop() }
            if self.activeExtensions.isEmpty, let context { await context.dataStore.close() }
        }
        await cleanup.value
    }
}
