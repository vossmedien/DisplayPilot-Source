@preconcurrency import AVFoundation
import AppKit
import SwiftUI

enum RecorderCameraPreviewPolicy {
    static func allowsLivePreview(_ status: AVAuthorizationStatus) -> Bool {
        status == .authorized
    }
}

struct RecorderCameraPreview: View {
    let deviceID: String?
    let permissionState: PermissionGrantState
    let isActive: Bool

    var body: some View {
        Group {
            switch permissionState {
            case .granted:
                if !isActive {
                    unavailable(
                        title: L10n.string("recorder.camera.previewPaused", "Kameravorschau pausiert"),
                        detail: L10n.string(
                            "recorder.camera.previewPaused.detail",
                            "Die Vorschau gibt die Kamera während Countdown und Aufnahme vollständig für die Aufnahmespur frei."
                        )
                    )
                } else if let deviceID, AVCaptureDevice(uniqueID: deviceID) != nil {
                    RecorderCameraPreviewSurface(deviceID: deviceID)
                        .accessibilityLabel(L10n.string("recorder.camera.preview", "Live-Vorschau der gewählten Kamera"))
                } else {
                    unavailable(
                        title: L10n.string("recorder.camera.previewUnavailable", "Kameravorschau nicht verfügbar"),
                        detail: L10n.string("recorder.camera.chooseAvailable", "Wähle eine verfügbare Kamera aus.")
                    )
                }
            case .needsApproval:
                unavailable(
                    title: L10n.string("recorder.camera.previewPending", "Vorschau nach Kamerafreigabe"),
                    detail: L10n.string(
                        "recorder.camera.previewPending.detail",
                        "DisplayPilot fragt den Kamerazugriff jetzt an, weil die Kameraspur bewusst aktiviert wurde."
                    )
                )
            case .missing:
                unavailable(
                    title: L10n.string("recorder.camera.previewDenied", "Kamerazugriff nicht erlaubt"),
                    detail: L10n.string(
                        "recorder.camera.previewDenied.detail",
                        "Erlaube die Kamera in Datenschutz & Sicherheit und kehre anschließend zu DisplayPilot zurück."
                    )
                )
            case .systemManaged, .unknown:
                unavailable(
                    title: L10n.string("recorder.camera.previewUnavailable", "Kameravorschau nicht verfügbar"),
                    detail: L10n.string("recorder.camera.previewUnknown", "Der Kamerastatus konnte nicht bestimmt werden.")
                )
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 180)
        .background(.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func unavailable(title: String, detail: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "video.slash")
                .font(.title2)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 430)
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

private struct RecorderCameraPreviewSurface: NSViewRepresentable {
    let deviceID: String

    func makeNSView(context: Context) -> RecorderCameraPreviewNSView {
        let view = RecorderCameraPreviewNSView()
        view.update(deviceID: deviceID)
        return view
    }

    func updateNSView(_ nsView: RecorderCameraPreviewNSView, context: Context) {
        nsView.update(deviceID: deviceID)
    }

    static func dismantleNSView(_ nsView: RecorderCameraPreviewNSView, coordinator: Void) {
        nsView.stop()
    }
}

@MainActor
private final class RecorderCameraPreviewNSView: NSView {
    private let capture = RecorderCameraPreviewCapture()
    private let previewLayer: AVCaptureVideoPreviewLayer

    override init(frame frameRect: NSRect) {
        previewLayer = AVCaptureVideoPreviewLayer(session: capture.session)
        super.init(frame: frameRect)
        wantsLayer = true
        layer = previewLayer
        previewLayer.videoGravity = .resizeAspectFill
    }

    required init?(coder: NSCoder) {
        previewLayer = AVCaptureVideoPreviewLayer(session: capture.session)
        super.init(coder: coder)
        wantsLayer = true
        layer = previewLayer
        previewLayer.videoGravity = .resizeAspectFill
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
    }

    func update(deviceID: String) {
        capture.update(deviceID: deviceID)
    }

    func stop() {
        capture.stop()
    }
}

private final class RecorderCameraPreviewCapture: @unchecked Sendable {
    let session = AVCaptureSession()

    private let queue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.recorder.camera-preview",
        qos: .userInitiated
    )
    private var configuredDeviceID: String?

    func update(deviceID: String) {
        queue.async { [weak self] in self?.configure(deviceID: deviceID) }
    }

    func stop() {
        // `dismantleNSView` may release the last owner immediately after this
        // call. Serialize teardown and wait for it so a pending preview start
        // cannot retain the camera into the recording countdown.
        queue.sync {
            if session.isRunning { session.stopRunning() }
            session.beginConfiguration()
            for input in session.inputs { session.removeInput(input) }
            session.commitConfiguration()
            configuredDeviceID = nil
        }
    }

    private func configure(deviceID: String) {
        guard RecorderCameraPreviewPolicy.allowsLivePreview(
            AVCaptureDevice.authorizationStatus(for: .video)
        ) else {
            if session.isRunning { session.stopRunning() }
            configuredDeviceID = nil
            return
        }
        if configuredDeviceID == deviceID, session.isRunning { return }
        if session.isRunning { session.stopRunning() }

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        for input in session.inputs { session.removeInput(input) }
        configuredDeviceID = nil

        guard let device = AVCaptureDevice(uniqueID: deviceID),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return }
        session.sessionPreset = .high
        session.addInput(input)
        configuredDeviceID = deviceID

        queue.async { [weak self] in
            guard let self, configuredDeviceID == deviceID, !session.isRunning else { return }
            session.startRunning()
        }
    }
}
