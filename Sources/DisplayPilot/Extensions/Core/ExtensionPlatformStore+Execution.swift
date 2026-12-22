import Foundation

extension ExtensionPlatformStore {
    func execute(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID,
        source: ExtensionCommandSource
    ) {
        execute(
            extensionID: extensionID,
            commandID: commandID,
            source: source,
            payload: [:]
        )
    }

    func execute(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID,
        source: ExtensionCommandSource,
        payload: [String: ExtensionValue]
    ) {
        guard let token = beginExecution(extensionID: extensionID) else {
            if executingExtensionIDs.contains(extensionID) { repeatRequested(extensionID) }
            return
        }
        Task { [weak self] in
            guard let self else { return }
            defer { finishExecution(extensionID: extensionID, token: token) }
            do {
                _ = try await executeCommand(
                    extensionID: extensionID,
                    commandID: commandID,
                    source: source,
                    payload: payload,
                    token: token
                )
            } catch DisplayPilotExtensionError.cancelled {
                return
            } catch ScreenSelectionError.cancelled {
                return
            } catch {
                guard executionIsCurrent(extensionID: extensionID, token: token) else { return }
                present(error: error, operation: commandID.rawValue)
                // The settings page is closed when a shortcut fires.
                if source == .hotKey, let message = lastError?.message { hotKeyFailureReporter(message) }
            }
        }
    }

    func executeAndWait(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID,
        source: ExtensionCommandSource,
        payload: [String: ExtensionValue] = [:]
    ) async throws -> DisplayPilotExtensionCommandResult {
        guard let token = beginExecution(extensionID: extensionID) else {
            throw DisplayPilotExtensionError.unavailable(extensionID)
        }
        defer { finishExecution(extensionID: extensionID, token: token) }
        return try await executeCommand(
            extensionID: extensionID,
            commandID: commandID,
            source: source,
            payload: payload,
            token: token
        )
    }

    /// The shortcut was pressed again while the capture is still open: bring
    /// back a covered editor or offer the list for a missing system picker.
    private func repeatRequested(_ extensionID: DisplayPilotExtensionID) {
        guard extensionID == .screenshotClipper else { return }
        overlayCoordinator.restoreSuspended(.extension(extensionID))
        screenshotSessionController.userRequestedAgain()
    }

    private func beginExecution(extensionID: DisplayPilotExtensionID) -> UUID? {
        let isEnabled = settingsStore.settings.extensions.state(for: extensionID).isEnabled
        guard isEnabled, isStarted, wantsToRun, !isStopping, lifecycle != nil,
              !isSessionSecuritySuspended,
              !executingExtensionIDs.contains(extensionID) else { return nil }
        let token = UUID()
        executionTokens[extensionID] = token
        executingExtensionIDs.insert(extensionID)
        lastError = nil
        return token
    }

    private func finishExecution(extensionID: DisplayPilotExtensionID, token: UUID) {
        guard executionTokens[extensionID] == token else { return }
        executionTokens.removeValue(forKey: extensionID)
        executingExtensionIDs.remove(extensionID)
    }

    func invalidateExecutions(extensionIDs: Set<DisplayPilotExtensionID>? = nil) {
        let invalidatedIDs = extensionIDs ?? Set(executionTokens.keys)
        for extensionID in invalidatedIDs { executionTokens.removeValue(forKey: extensionID) }
        executingExtensionIDs.subtract(invalidatedIDs)
    }

    func executionIsCurrent(extensionID: DisplayPilotExtensionID, token: UUID) -> Bool {
        executionTokens[extensionID] == token && isStarted && wantsToRun && !isStopping
            && !isSessionSecuritySuspended && !Task.isCancelled
            && settingsStore.settings.extensions.state(for: extensionID).isEnabled
    }

    private func executeCommand(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID,
        source: ExtensionCommandSource,
        payload: [String: ExtensionValue],
        token: UUID
    ) async throws -> DisplayPilotExtensionCommandResult {
        guard executionIsCurrent(extensionID: extensionID, token: token), let lifecycle else {
            throw DisplayPilotExtensionError.cancelled
        }
        _ = try descriptor(extensionID)
        let result: DisplayPilotExtensionCommandResult
        do {
            result = try await lifecycle.execute(DisplayPilotExtensionCommand(
                extensionID: extensionID,
                commandID: commandID,
                source: source,
                payload: payload
            ))
        } catch {
            guard executionIsCurrent(extensionID: extensionID, token: token) else {
                throw DisplayPilotExtensionError.cancelled
            }
            throw error
        }
        guard executionIsCurrent(extensionID: extensionID, token: token) else {
            throw DisplayPilotExtensionError.cancelled
        }
        if extensionID == .colorSampler {
            await refreshColorLibrary(executionToken: token)
        }
        if extensionID == .finderCutPaste {
            await refreshFinderCutPasteActivity()
        }
        guard executionIsCurrent(extensionID: extensionID, token: token) else {
            throw DisplayPilotExtensionError.cancelled
        }
        return result
    }

}
