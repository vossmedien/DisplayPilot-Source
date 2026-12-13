@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit
import AppKit
import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore
import VideoToolbox

extension RecorderLiveSession {
    static func currentCapabilities(
        source: RecorderSourceSelectionSummary,
        filter: SCContentFilter
    ) throws -> CaptureHardwareCapabilities {
        let identity: CaptureSourceIdentity
        switch source.mode {
        case .window:
            guard let id = source.windowID else { throw RecorderWorkspaceError.sourceUnavailable }
            identity = .window(id)
        case .display, .region:
            guard let id = source.displayID else { throw RecorderWorkspaceError.sourceUnavailable }
            identity = .display(id)
        }
        let dimensions: CaptureDimensions
        if let display = filter.includedDisplays.first {
            dimensions = CaptureDimensions(width: max(display.width, 2), height: max(display.height, 2))
        } else {
            let scale = CGFloat(max(filter.pointPixelScale, 1))
            dimensions = CaptureDimensions(
                width: max(Int((filter.contentRect.width * scale).rounded()), 2),
                height: max(Int((filter.contentRect.height * scale).rounded()), 2)
            )
        }

        let microphoneDevices = RecorderCaptureDeviceDiscovery.microphones()
        let cameraDevices = RecorderCaptureDeviceDiscovery.cameras()
        var hardwareCodecs = Set<CaptureVideoCodec>()
        if hardwareEncoderAvailable(for: kCMVideoCodecType_H264) { hardwareCodecs.insert(.h264) }
        if hardwareEncoderAvailable(for: kCMVideoCodecType_HEVC) { hardwareCodecs.insert(.hevc) }
        return CaptureHardwareCapabilities(
            sources: [CaptureSourceCapability(
                identity: identity,
                nativeDimensions: dimensions,
                supportedFrameRates: Set(CaptureFrameRate.allCases),
                supportedVideoCodecs: [.h264, .hevc],
                supportsSystemAudio: true
            )],
            hardwareAcceleratedVideoCodecs: hardwareCodecs,
            microphoneDeviceIDs: Set(microphoneDevices.map(\.uniqueID)),
            defaultMicrophoneDeviceID: AVCaptureDevice.default(for: .audio)?.uniqueID,
            cameraDeviceIDs: Set(cameraDevices.map(\.uniqueID)),
            defaultCameraDeviceID: AVCaptureDevice.default(for: .video)?.uniqueID,
            supportsCursorMetadata: CGPreflightListenEventAccess()
        )
    }

    static func hardwareEncoderAvailable(for codec: CMVideoCodecType) -> Bool {
        let specification = [
            kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true
        ] as CFDictionary
        var session: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: 16,
            height: 16,
            codecType: codec,
            encoderSpecification: specification,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: nil,
            refcon: nil,
            compressionSessionOut: &session
        )
        guard status == noErr, let session else { return false }
        VTCompressionSessionInvalidate(session)
        return true
    }

    static func mediaPermissionIsAuthorized(for mediaType: AVMediaType) -> Bool {
        AVCaptureDevice.authorizationStatus(for: mediaType) == .authorized
    }

    static func sourceDescriptor(
        selection: RecorderSourceSelectionSummary,
        dimensions: CaptureDimensions,
        frameRate: Int
    ) -> RecorderSourceDescriptor {
        let kind: CaptureSourceKind
        let identifier: String
        switch selection.mode {
        case .window:
            kind = .window
            identifier = "window:\(selection.windowID ?? 0)"
        case .display:
            kind = .display
            identifier = "display:\(selection.displayID ?? 0)"
        case .region:
            kind = .region
            identifier = "region:\(selection.displayID ?? 0):\(selection.region?.x ?? 0):\(selection.region?.y ?? 0)"
        }
        return RecorderSourceDescriptor(
            kind: kind,
            stableIdentifier: identifier,
            displayIdentifier: selection.displayID.map(String.init),
            sourceWidth: dimensions.width,
            sourceHeight: dimensions.height,
            framesPerSecond: frameRate
        )
    }

    static func mediaType(for role: CaptureArtifactRole) -> String {
        switch role {
        case .screenVideo, .cameraVideo: "video/quicktime"
        case .systemAudio, .microphoneAudio: "audio/mp4"
        case .cursorEvents: "application/x-ndjson"
        }
    }

    static func trackType(for role: CaptureArtifactRole) -> TimelineTrackType {
        switch role {
        case .screenVideo: .screen
        case .systemAudio: .systemAudio
        case .microphoneAudio: .microphone
        case .cameraVideo: .webcam
        case .cursorEvents: .cursorEvents
        }
    }

    static func trackName(for role: CaptureArtifactRole) -> String {
        switch role {
        case .screenVideo: L10n.string("recorder.track.screen", "Bildschirm")
        case .systemAudio: L10n.string("recorder.track.systemAudio", "Systemaudio")
        case .microphoneAudio: L10n.string("recorder.track.microphone", "Mikrofon")
        case .cameraVideo: L10n.string("recorder.track.camera", "Kamera")
        case .cursorEvents: L10n.string("recorder.track.cursor", "Cursor")
        }
    }

}
