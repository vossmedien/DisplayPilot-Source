@preconcurrency import AVFoundation
import CoreGraphics
import Foundation

enum RecorderMediaPermissionRequestKind: Equatable, Sendable {
    case microphone
    case camera
}

@MainActor
extension RecorderWorkspaceStore {
    var optionalMediaPermissionsReady: Bool {
        microphoneCaptureReady && cameraCaptureReady
    }

    var microphoneCaptureReady: Bool {
        !capturesMicrophone
            || (microphonePermissionState == .granted
                && selectedDeviceIsAvailable(microphoneDeviceID, in: microphoneDevices))
    }

    var cameraCaptureReady: Bool {
        !capturesCamera
            || (cameraPermissionState == .granted
                && selectedDeviceIsAvailable(cameraDeviceID, in: cameraDevices))
    }

    func setMicrophoneCaptureEnabled(_ enabled: Bool) {
        guard !enabled || requireRecordingProductAccess() else { return }
        capturesMicrophone = enabled
        if !enabled {
            pendingMediaPermissionRequests.removeAll { $0 == .microphone }
        }
        refreshOptionalMediaPermissions()
        guard enabled else { return }
        Task { @MainActor [weak self] in
            await self?.requestMicrophonePermission()
        }
    }

    func setCameraCaptureEnabled(_ enabled: Bool) {
        guard !enabled || requireRecordingProductAccess() else { return }
        capturesCamera = enabled
        if !enabled {
            pendingMediaPermissionRequests.removeAll { $0 == .camera }
        }
        refreshOptionalMediaPermissions()
        guard enabled else { return }
        Task { @MainActor [weak self] in
            await self?.requestCameraPermission()
        }
    }

    func setCursorEventCaptureEnabled(_ enabled: Bool) {
        guard !enabled || requireRecordingProductAccess() else { return }
        recordsCursorEvents = enabled
        guard enabled else {
            refreshInputMonitoringPermission()
            return
        }
        requestRecorderInputMonitoringPermission()
    }

    func requestRecorderInputMonitoringPermission() {
        guard requireRecordingProductAccess() else { return }
        guard recordsCursorEvents else { return }
        hasRequestedRecorderInputMonitoring = true
        if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        refreshInputMonitoringPermission()
    }

    func requestMicrophonePermission() async {
        guard requireRecordingProductAccess() else { return }
        guard capturesMicrophone else { return }
        let task = enqueueMediaPermissionRequest(.microphone)
        await task.value
    }

    func requestCameraPermission() async {
        guard requireRecordingProductAccess() else { return }
        guard capturesCamera else { return }
        let task = enqueueMediaPermissionRequest(.camera)
        await task.value
    }

    func refreshOptionalMediaPermissions() {
        microphonePermissionState = Self.permissionState(for: .audio)
        cameraPermissionState = Self.permissionState(for: .video)
        refreshInputMonitoringPermission()
        refreshDevices()
    }

    private func refreshInputMonitoringPermission() {
        if CGPreflightListenEventAccess() {
            inputMonitoringPermissionState = .granted
        } else {
            inputMonitoringPermissionState = hasRequestedRecorderInputMonitoring
                ? .missing
                : .needsApproval
        }
    }

    private func enqueueMediaPermissionRequest(
        _ kind: RecorderMediaPermissionRequestKind
    ) -> Task<Void, Never> {
        if !pendingMediaPermissionRequests.contains(kind) {
            pendingMediaPermissionRequests.append(kind)
        }
        if let mediaPermissionRequestTask { return mediaPermissionRequestTask }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await drainMediaPermissionRequests()
            mediaPermissionRequestTask = nil
        }
        mediaPermissionRequestTask = task
        return task
    }

    private func drainMediaPermissionRequests() async {
        while !pendingMediaPermissionRequests.isEmpty {
            let kind = pendingMediaPermissionRequests.removeFirst()
            switch kind {
            case .microphone:
                guard capturesMicrophone else { continue }
                await performMediaPermissionRequest(for: .audio, kind: kind)
            case .camera:
                guard capturesCamera else { continue }
                await performMediaPermissionRequest(for: .video, kind: kind)
            }
            refreshOptionalMediaPermissions()
        }
    }

    private func performMediaPermissionRequest(
        for mediaType: AVMediaType,
        kind: RecorderMediaPermissionRequestKind
    ) async {
        guard requireRecordingProductAccess() else {
            pendingMediaPermissionRequests.removeAll()
            return
        }
        guard AVCaptureDevice.authorizationStatus(for: mediaType) == .notDetermined else { return }
        switch kind {
        case .microphone: isRequestingMicrophonePermission = true
        case .camera: isRequestingCameraPermission = true
        }
        defer {
            switch kind {
            case .microphone: isRequestingMicrophonePermission = false
            case .camera: isRequestingCameraPermission = false
            }
        }
        _ = await AVCaptureDevice.requestAccess(for: mediaType)
    }

    private static func permissionState(for mediaType: AVMediaType) -> PermissionGrantState {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized:
            .granted
        case .notDetermined:
            .needsApproval
        case .denied:
            .missing
        case .restricted:
            .systemManaged
        @unknown default:
            .unknown
        }
    }

    private func selectedDeviceIsAvailable(
        _ selectedDeviceID: String?,
        in devices: [RecorderDeviceChoice]
    ) -> Bool {
        guard let selectedDeviceID else { return false }
        return devices.contains { $0.id == selectedDeviceID }
    }
}
