@preconcurrency import ScreenCaptureKit
import AppKit
import AVFoundation
import Foundation
import LicenseCore
import RecorderAI
import RecorderCapture
import RecorderCore


@MainActor
extension RecorderWorkspaceStore {
    func startRecording() async {
        guard requireRecordingProductAccess() else { return }
        guard canStart,
              let selectedSource,
              selectedSource.mode == sourceMode,
              let selectedContentFilter
        else { return }
        errorMessage = nil
        preservesCaptureOnTaskCancellation = false
        countdownTask?.cancel()
        countdownTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for value in stride(from: 3, through: 1, by: -1) {
                guard !Task.isCancelled else { return }
                sessionState = .countingDown(value)
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled else { return }
            guard requireRecordingProductAccess() else {
                sessionState = self.selectedSource == nil ? .idle : .ready
                return
            }
            do {
                let session = try await RecorderLiveSession.make(
                    source: selectedSource,
                    contentFilter: selectedContentFilter,
                    configuration: try captureConfiguration(source: selectedSource),
                    presentationPreset: settingsStore.settings.recorder.selectedPreset,
                    projectLibrary: projectLibrary
                )
                guard !Task.isCancelled else {
                    await finishCancelledStartup(session)
                    return
                }
                activeSession = session
                try await session.start()
                if Task.isCancelled, sessionState == .finalizing {
                    // A global/HUD stop that arrived during source startup owns
                    // the session now and will save it through the normal stop
                    // path. Do not turn that request into destructive cancel.
                    return
                }
                guard !Task.isCancelled else {
                    await finishCancelledStartup(session)
                    return
                }
                sessionState = .recording
                statusMessage = L10n.string("recorder.status.recording", "Aufnahme läuft")
                startMetricsPolling()
            } catch {
                self.activeSession = nil
                if Task.isCancelled {
                    sessionState = .ready
                    await loadProjectsAndRecovery()
                    return
                }
                let message = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                errorMessage = message
                sessionState = .failed(message: message)
                await loadProjectsAndRecovery()
            }
        }
    }

    func requireRecordingProductAccess() -> Bool {
        guard allows(.createRecording) else {
            errorMessage = L10n.string(
                "recorder.license.recordingBlocked",
                "Nach Trial-Ablauf bleiben Projekte les- und exportierbar; eine neue Aufnahme benötigt eine aktive Lizenz."
            )
            return false
        }
        return true
    }

    @discardableResult
    func prepareForExtensionStop() async -> Bool {
        preservesCaptureOnTaskCancellation = true
        let pendingCountdown = countdownTask
        pendingCountdown?.cancel()
        await pendingCountdown?.value
        countdownTask = nil
        if let activeSession {
            if sessionState == .finalizing {
                await finishFinalizingSessionOrPreserve(activeSession)
            } else {
                await preserveForRecovery(activeSession)
            }
        } else if sessionState.isCapturing {
            sessionState = selectedSource == nil ? .idle : .ready
        }
        preservesCaptureOnTaskCancellation = false
        aiStore.cancel()
        exportStore.cancel()
        await hubStore.cancelLocallyAndKeepCheckpoint()
        contentPicker.cancel()
        selectionCoordinator.cancel()
        do {
            if editorStore.isDirty { try await editorStore.saveNow() }
            return true
        } catch {
            selectedSection = .editor
            errorMessage = L10n.string(
                "recorder.error.shutdownSaveFailed",
                "DisplayPilot bleibt geöffnet, weil ungesicherte Projektänderungen nicht gespeichert werden konnten. Prüfe den Projektordner und sichere erneut."
            )
            return false
        }
    }

    private func finishCancelledStartup(_ session: RecorderLiveSession) async {
        if preservesCaptureOnTaskCancellation {
            await preserveForRecovery(session)
            return
        }
        await session.cancel()
        activeSession = nil
        sessionState = selectedSource == nil ? .idle : .ready
        await loadProjectsAndRecovery()
    }

    private func preserveForRecovery(_ session: RecorderLiveSession) async {
        let code = await session.interrupt(failureCode: "extension-stopped")
        guard await session.hasRecoverableScreenMedia() else {
            await session.cancel()
            activeSession = nil
            sessionState = selectedSource == nil ? .idle : .ready
            await loadProjectsAndRecovery()
            return
        }
        activeSession = session
        await handleSessionInterruption(code: code)
    }

    private func finishFinalizingSessionOrPreserve(_ session: RecorderLiveSession) async {
        do {
            let result = try await session.stop()
            activeSession = nil
            selectedProjectID = result.projectID
            selectedSection = .editor
            sessionState = .ready
            await loadProjectsAndRecovery()
        } catch {
            await preserveForRecovery(session)
        }
    }

}
