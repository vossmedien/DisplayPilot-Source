@preconcurrency import ScreenCaptureKit
import AppKit
import AVFoundation
import Foundation
import RecorderAI
import RecorderCapture
import RecorderCore


@MainActor
extension RecorderWorkspaceStore {
    func captureConfiguration(source: RecorderSourceSelectionSummary) throws -> CaptureConfiguration {
        let captureSource: CaptureSource
        switch source.mode {
        case .window:
            guard let windowID = source.windowID, windowID > 0 else {
                throw RecorderWorkspaceError.sourceUnavailable
            }
            captureSource = .window(windowID: windowID)
        case .display:
            guard let displayID = source.displayID, displayID > 0 else {
                throw RecorderWorkspaceError.sourceUnavailable
            }
            captureSource = .display(displayID: displayID)
        case .region:
            guard let displayID = source.displayID,
                  displayID > 0,
                  let region = source.region
            else { throw RecorderWorkspaceError.sourceUnavailable }
            captureSource = .region(displayID: displayID, rect: region)
        }
        return CaptureConfiguration(
            source: captureSource,
            resolution: outputResolution,
            frameRate: frameRate,
            quality: qualityChoice.resolved(using: customQuality),
            videoCodec: codec,
            dynamicRange: .sdr,
            capturesSystemAudio: capturesSystemAudio,
            microphone: capturesMicrophone
                ? microphoneDeviceID.map { .device(id: $0) } ?? .systemDefault
                : nil,
            camera: capturesCamera
                ? cameraDeviceID.map { .device(id: $0) } ?? .systemDefault
                : nil,
            cursorMode: recordsCursorEvents ? .editableWithEmbeddedFallback : .embedded
        )
    }

    func startMetricsPolling() {
        metricsTask?.cancel()
        metricsTask = Task { @MainActor [weak self] in
            while !Task.isCancelled, let self, let session = self.activeSession {
                let snapshot = await session.metrics()
                if snapshot.microphoneDisconnected, !self.metrics.microphoneDisconnected {
                    self.reportMicrophoneDisconnected()
                }
                self.metrics = snapshot
                if let interruptionCode = snapshot.interruptionCode {
                    await self.handleSessionInterruption(code: interruptionCode)
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func reportMicrophoneDisconnected() {
        let title = L10n.string("recorder.microphone.disconnected.title", "Mikrofon getrennt")
        let message = L10n.string(
            "recorder.microphone.disconnected.detail",
            "Die Aufnahme läuft weiter, ab jetzt ohne Mikrofonton."
        )
        errorMessage = message
        noticePresenter(title, message)
    }

    func handleSessionInterruption(code: String) async {
        guard activeSession != nil else { return }
        activeSession = nil
        metricsTask = nil
        let message: String
        if code == "recovery-persist-failure" {
            message = L10n.string(
                "recorder.error.recoveryPersistence",
                "Die Aufnahme wurde unterbrochen. Der Wiederherstellungsstand konnte nicht vollständig bestätigt werden; vorhandene Segmente werden beim nächsten Öffnen erneut geprüft."
            )
        } else if code == "low-disk-space" {
            message = L10n.string(
                "recorder.error.lowDiskSpace",
                "Der freie Speicher reicht für eine sichere Aufnahme nicht mehr aus. Das bisherige Projekt wurde zur Wiederherstellung gesichert."
            )
        } else {
            message = L10n.string(
                "recorder.error.captureInterrupted",
                "Die Aufnahme wurde unterbrochen. Das bisherige Projekt wurde zur Wiederherstellung gesichert."
            )
        }
        errorMessage = message
        if code == "recovery-persist-failure" {
            statusMessage = nil
            sessionState = .failed(message: message)
        } else {
            statusMessage = message
            sessionState = .recoverable(reason: message)
        }
        await loadProjectsAndRecovery()
    }

    func handleCaptureFailure(
        _ error: Error,
        session failingSession: RecorderLiveSession? = nil
    ) async {
        metricsTask?.cancel()
        metricsTask = nil
        let session = failingSession ?? activeSession
        let interruptionCode = await session?.interrupt(reason: error.localizedDescription)
        activeSession = nil
        if interruptionCode == "recovery-persist-failure" {
            let message = L10n.string(
                "recorder.error.recoveryPersistence",
                "Die Aufnahme wurde unterbrochen. Der Wiederherstellungsstand konnte nicht vollständig bestätigt werden; vorhandene Segmente werden beim nächsten Öffnen erneut geprüft."
            )
            statusMessage = nil
            errorMessage = message
            sessionState = .failed(message: message)
            await loadProjectsAndRecovery()
            return
        }
        let message = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        errorMessage = message
        if session == nil {
            statusMessage = nil
            sessionState = .failed(message: message)
        } else {
            sessionState = .recoverable(reason: message)
        }
        await loadProjectsAndRecovery()
    }
}

struct RecorderDeviceChoice: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
}

enum RecorderWorkspaceError: LocalizedError {
    case sourceUnavailable
    case projectLocationUnavailable
    case lifecycleOperationInProgress

    var errorDescription: String? {
        switch self {
        case .sourceUnavailable:
            L10n.string("recorder.error.sourceUnavailable", "Die gewählte Aufnahmequelle ist nicht mehr verfügbar.")
        case .projectLocationUnavailable:
            L10n.string("recorder.error.projectLocation", "Der Projektordner konnte nicht vorbereitet werden.")
        case .lifecycleOperationInProgress:
            L10n.string(
                "recorder.error.lifecycleBusy",
                "Eine andere Aufnahmesteuerung wird gerade abgeschlossen. Bitte versuche es gleich erneut."
            )
        }
    }
}
