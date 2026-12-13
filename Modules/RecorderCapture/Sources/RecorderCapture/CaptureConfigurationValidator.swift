import Foundation

public enum CaptureConfigurationValidator {
    private static let minimumVideoBitRate = 250_000
    private static let maximumVideoBitRate = 200_000_000
    private static let minimumAudioBitRate = 32_000
    private static let maximumAudioBitRate = 512_000

    public static func validate(
        _ configuration: CaptureConfiguration,
        against capabilities: CaptureHardwareCapabilities
    ) throws -> ValidatedCaptureConfiguration {
        guard configuration.schemaVersion == CaptureConfiguration.currentSchemaVersion else {
            throw CaptureConfigurationError.unsupportedSchemaVersion(configuration.schemaVersion)
        }
        guard let sourceCapability = capabilities.source(configuration.source.capabilityIdentity) else {
            throw CaptureConfigurationError.sourceUnavailable(configuration.source.capabilityIdentity)
        }

        let sourceDimensions = try captureDimensions(
            for: configuration.source,
            sourceCapability: sourceCapability
        )
        let outputDimensions = try outputDimensions(
            sourceDimensions: sourceDimensions,
            resolution: configuration.resolution
        )

        guard sourceCapability.supportedFrameRates.contains(configuration.frameRate) else {
            throw CaptureConfigurationError.unsupportedFrameRate(configuration.frameRate)
        }
        guard sourceCapability.supportedVideoCodecs.contains(configuration.videoCodec) else {
            throw CaptureConfigurationError.unsupportedCodec(configuration.videoCodec)
        }
        guard capabilities.hardwareAcceleratedVideoCodecs.contains(configuration.videoCodec) else {
            throw CaptureConfigurationError.hardwareEncoderUnavailable(configuration.videoCodec)
        }
        if configuration.capturesSystemAudio, !sourceCapability.supportsSystemAudio {
            throw CaptureConfigurationError.systemAudioUnavailable
        }

        let microphoneID = try resolve(
            configuration.microphone,
            availableIDs: capabilities.microphoneDeviceIDs,
            defaultID: capabilities.defaultMicrophoneDeviceID,
            error: CaptureConfigurationError.microphoneUnavailable
        )
        let cameraID = try resolve(
            configuration.camera,
            availableIDs: capabilities.cameraDeviceIDs,
            defaultID: capabilities.defaultCameraDeviceID,
            error: CaptureConfigurationError.cameraUnavailable
        )
        let cursorCapture = try resolveCursor(
            configuration.cursorMode,
            supportsMetadata: capabilities.supportsCursorMetadata
        )
        let quality = try qualityPlan(
            configuration.quality,
            dimensions: outputDimensions,
            frameRate: configuration.frameRate,
            codec: configuration.videoCodec
        )

        return ValidatedCaptureConfiguration(
            configuration: configuration,
            sourceCapability: sourceCapability,
            encoding: CaptureEncodingPlan(
                dimensions: outputDimensions,
                frameRate: configuration.frameRate,
                videoCodec: configuration.videoCodec,
                videoBitRate: quality.videoBitRate,
                audioBitRate: quality.audioBitRate,
                keyFrameIntervalSeconds: quality.keyFrameIntervalSeconds,
                cursorCapture: cursorCapture,
                microphoneDeviceID: microphoneID,
                cameraDeviceID: cameraID
            )
        )
    }

    private static func captureDimensions(
        for source: CaptureSource,
        sourceCapability: CaptureSourceCapability
    ) throws -> CaptureDimensions {
        switch source {
        case .window, .display:
            return sourceCapability.nativeDimensions
        case .region(_, let rect):
            let native = sourceCapability.nativeDimensions
            guard rect.x <= native.width,
                  rect.y <= native.height,
                  rect.width <= native.width - rect.x,
                  rect.height <= native.height - rect.y
            else {
                throw CaptureConfigurationError.regionOutsideDisplay
            }
            return CaptureDimensions(width: rect.width, height: rect.height)
        }
    }

    private static func outputDimensions(
        sourceDimensions: CaptureDimensions,
        resolution: CaptureOutputResolution
    ) throws -> CaptureDimensions {
        guard sourceDimensions.width >= 2, sourceDimensions.height >= 2 else {
            throw CaptureConfigurationError.unsupportedResolution(resolution)
        }
        guard let landscapeBounds = resolution.landscapeBounds else {
            return evenDimensions(sourceDimensions)
        }

        let target = sourceDimensions.height > sourceDimensions.width
            ? CaptureDimensions(width: landscapeBounds.height, height: landscapeBounds.width)
            : landscapeBounds
        guard sourceDimensions.width >= target.width, sourceDimensions.height >= target.height else {
            throw CaptureConfigurationError.unsupportedResolution(resolution)
        }
        let scale = min(
            Double(target.width) / Double(sourceDimensions.width),
            Double(target.height) / Double(sourceDimensions.height)
        )
        return evenDimensions(CaptureDimensions(
            width: max(Int((Double(sourceDimensions.width) * scale).rounded(.down)), 2),
            height: max(Int((Double(sourceDimensions.height) * scale).rounded(.down)), 2)
        ))
    }

    private static func evenDimensions(_ dimensions: CaptureDimensions) -> CaptureDimensions {
        CaptureDimensions(
            width: max(dimensions.width - dimensions.width % 2, 2),
            height: max(dimensions.height - dimensions.height % 2, 2)
        )
    }

    private static func resolve(
        _ selection: CaptureDeviceSelection?,
        availableIDs: Set<String>,
        defaultID: String?,
        error: (String?) -> CaptureConfigurationError
    ) throws -> String? {
        guard let selection else { return nil }
        switch selection {
        case .systemDefault:
            guard let defaultID, availableIDs.contains(defaultID) else { throw error(nil) }
            return defaultID
        case .device(let id):
            guard !id.isEmpty, availableIDs.contains(id) else { throw error(id) }
            return id
        }
    }

    private static func resolveCursor(
        _ mode: CursorCaptureMode,
        supportsMetadata: Bool
    ) throws -> ResolvedCursorCapture {
        switch mode {
        case .editableWithEmbeddedFallback:
            supportsMetadata ? .metadata : .embedded
        case .editableRequired:
            if supportsMetadata { .metadata } else { throw CaptureConfigurationError.cursorMetadataUnavailable }
        case .embedded:
            .embedded
        case .hidden:
            .hidden
        }
    }

    private static func qualityPlan(
        _ quality: CaptureQuality,
        dimensions: CaptureDimensions,
        frameRate: CaptureFrameRate,
        codec: CaptureVideoCodec
    ) throws -> (videoBitRate: Int, audioBitRate: Int, keyFrameIntervalSeconds: Int) {
        if case .custom(let custom) = quality {
            guard (minimumVideoBitRate...maximumVideoBitRate).contains(custom.videoBitRate) else {
                throw CaptureConfigurationError.invalidCustomVideoBitRate(custom.videoBitRate)
            }
            guard (minimumAudioBitRate...maximumAudioBitRate).contains(custom.audioBitRate) else {
                throw CaptureConfigurationError.invalidCustomAudioBitRate(custom.audioBitRate)
            }
            guard (1...10).contains(custom.keyFrameIntervalSeconds) else {
                throw CaptureConfigurationError.invalidKeyFrameInterval(custom.keyFrameIntervalSeconds)
            }
            return (custom.videoBitRate, custom.audioBitRate, custom.keyFrameIntervalSeconds)
        }

        let bitsPerPixelPerFrame: Double
        let audioBitRate: Int
        switch quality {
        case .compact:
            bitsPerPixelPerFrame = 0.050
            audioBitRate = 96_000
        case .balanced:
            bitsPerPixelPerFrame = 0.080
            audioBitRate = 160_000
        case .high:
            bitsPerPixelPerFrame = 0.120
            audioBitRate = 256_000
        case .custom:
            preconditionFailure("Handled above")
        }
        let codecMultiplier = codec == .hevc ? 0.72 : 1.0
        let calculated = Int(
            (Double(dimensions.pixelCount) * Double(frameRate.rawValue) * bitsPerPixelPerFrame * codecMultiplier)
                .rounded(.up)
        )
        return (
            min(max(calculated, 1_000_000), 100_000_000),
            audioBitRate,
            2
        )
    }
}
