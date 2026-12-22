import Foundation

@MainActor
extension RecorderWorkspaceStore {
    func reconcileSelectedSourceWithMode() {
        guard !sessionState.isCapturing,
              selectedSource?.mode != sourceMode
        else { return }
        selectedSource = nil
        selectedContentFilter = nil
        sessionState = .idle
        errorMessage = nil
        statusMessage = nil
    }

    func pauseOrResume() async {
        guard lifecycleOperation == nil, let activeSession else { return }
        let operation: RecorderLifecycleOperation
        switch sessionState {
        case .recording: operation = .pausing
        case .paused: operation = .resuming
        default: return
        }
        lifecycleOperation = operation
        defer {
            if lifecycleOperation == operation { lifecycleOperation = nil }
        }
        do {
            switch operation {
            case .pausing:
                try await activeSession.pause()
                sessionState = .paused
                statusMessage = L10n.string("recorder.status.paused", "Aufnahme pausiert")
            case .resuming:
                try await activeSession.resume()
                sessionState = .recording
                statusMessage = L10n.string("recorder.status.recording", "Aufnahme läuft")
            case .stopping, .cancelling:
                break
            }
        } catch {
            await handleCaptureFailure(error)
        }
    }

    func stopRecording() async throws {
        guard lifecycleOperation == nil else {
            throw RecorderWorkspaceError.lifecycleOperationInProgress
        }
        countdownTask?.cancel()
        countdownTask = nil
        guard let activeSession else {
            if sessionState.isCapturing { sessionState = .idle }
            return
        }
        lifecycleOperation = .stopping
        defer {
            if lifecycleOperation == .stopping { lifecycleOperation = nil }
        }
        sessionState = .finalizing
        statusMessage = L10n.string("recorder.status.finalizing", "Aufnahme wird gesichert …")
        metricsTask?.cancel()
        metricsTask = nil
        do {
            let result = try await activeSession.stop()
            self.activeSession = nil
            statusMessage = L10n.string("recorder.status.saved", "Aufnahme wurde als Projekt gespeichert.")
            sessionState = .ready
            selectedProjectID = result.projectID
            selectedSection = .editor
            await loadProjectsAndRecovery()
        } catch {
            // Keep the local actor reference alive if metrics handling already
            // cleared the published session. Every recoverable writer still
            // has to be finalized before the partial project is reported.
            await handleCaptureFailure(error, session: activeSession)
            throw error
        }
    }

    func cancelRecording() async {
        guard lifecycleOperation == nil else { return }
        lifecycleOperation = .cancelling
        defer {
            if lifecycleOperation == .cancelling { lifecycleOperation = nil }
        }
        preservesCaptureOnTaskCancellation = false
        countdownTask?.cancel()
        countdownTask = nil
        metricsTask?.cancel()
        metricsTask = nil
        if let activeSession {
            let outcome = await activeSession.cancel()
            if case .recoveryPreserved(let code) = outcome {
                if self.activeSession != nil {
                    await handleSessionInterruption(code: code)
                } else {
                    await loadProjectsAndRecovery()
                }
                return
            }
        }
        activeSession = nil
        sessionState = selectedSource == nil ? .idle : .ready
        metrics = RecorderLiveMetrics()
    }
}
