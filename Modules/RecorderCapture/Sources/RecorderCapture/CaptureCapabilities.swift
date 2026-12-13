import Foundation

public enum CaptureSourceIdentity: Equatable, Hashable, Sendable {
    case window(UInt32)
    case display(UInt32)
}

public struct CaptureDimensions: Codable, Equatable, Hashable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public var pixelCount: Int64 {
        Int64(width) * Int64(height)
    }
}

public struct CaptureSourceCapability: Equatable, Sendable {
    public let identity: CaptureSourceIdentity
    public let nativeDimensions: CaptureDimensions
    public let supportedFrameRates: Set<CaptureFrameRate>
    public let supportedVideoCodecs: Set<CaptureVideoCodec>
    public let supportsSystemAudio: Bool

    public init(
        identity: CaptureSourceIdentity,
        nativeDimensions: CaptureDimensions,
        supportedFrameRates: Set<CaptureFrameRate>,
        supportedVideoCodecs: Set<CaptureVideoCodec>,
        supportsSystemAudio: Bool
    ) {
        self.identity = identity
        self.nativeDimensions = nativeDimensions
        self.supportedFrameRates = supportedFrameRates
        self.supportedVideoCodecs = supportedVideoCodecs
        self.supportsSystemAudio = supportsSystemAudio
    }
}

public struct CaptureHardwareCapabilities: Equatable, Sendable {
    public let sources: [CaptureSourceCapability]
    public let hardwareAcceleratedVideoCodecs: Set<CaptureVideoCodec>
    public let microphoneDeviceIDs: Set<String>
    public let defaultMicrophoneDeviceID: String?
    public let cameraDeviceIDs: Set<String>
    public let defaultCameraDeviceID: String?
    public let supportsCursorMetadata: Bool

    public init(
        sources: [CaptureSourceCapability],
        hardwareAcceleratedVideoCodecs: Set<CaptureVideoCodec>,
        microphoneDeviceIDs: Set<String> = [],
        defaultMicrophoneDeviceID: String? = nil,
        cameraDeviceIDs: Set<String> = [],
        defaultCameraDeviceID: String? = nil,
        supportsCursorMetadata: Bool = false
    ) {
        self.sources = sources
        self.hardwareAcceleratedVideoCodecs = hardwareAcceleratedVideoCodecs
        self.microphoneDeviceIDs = microphoneDeviceIDs
        self.defaultMicrophoneDeviceID = defaultMicrophoneDeviceID
        self.cameraDeviceIDs = cameraDeviceIDs
        self.defaultCameraDeviceID = defaultCameraDeviceID
        self.supportsCursorMetadata = supportsCursorMetadata
    }

    public func source(_ identity: CaptureSourceIdentity) -> CaptureSourceCapability? {
        sources.first { $0.identity == identity }
    }
}

public protocol CaptureCapabilityProviding: Sendable {
    func currentCapabilities() async throws -> CaptureHardwareCapabilities
}

public enum ResolvedCursorCapture: String, Codable, Sendable {
    case metadata
    case embedded
    case hidden
}

public struct CaptureEncodingPlan: Equatable, Sendable {
    public let dimensions: CaptureDimensions
    public let frameRate: CaptureFrameRate
    public let videoCodec: CaptureVideoCodec
    public let videoBitRate: Int
    public let audioBitRate: Int
    public let keyFrameIntervalSeconds: Int
    public let cursorCapture: ResolvedCursorCapture
    public let microphoneDeviceID: String?
    public let cameraDeviceID: String?

    public init(
        dimensions: CaptureDimensions,
        frameRate: CaptureFrameRate,
        videoCodec: CaptureVideoCodec,
        videoBitRate: Int,
        audioBitRate: Int,
        keyFrameIntervalSeconds: Int,
        cursorCapture: ResolvedCursorCapture,
        microphoneDeviceID: String?,
        cameraDeviceID: String?
    ) {
        self.dimensions = dimensions
        self.frameRate = frameRate
        self.videoCodec = videoCodec
        self.videoBitRate = videoBitRate
        self.audioBitRate = audioBitRate
        self.keyFrameIntervalSeconds = keyFrameIntervalSeconds
        self.cursorCapture = cursorCapture
        self.microphoneDeviceID = microphoneDeviceID
        self.cameraDeviceID = cameraDeviceID
    }
}

public struct ValidatedCaptureConfiguration: Equatable, Sendable {
    public let configuration: CaptureConfiguration
    public let sourceCapability: CaptureSourceCapability
    public let encoding: CaptureEncodingPlan

    public init(
        configuration: CaptureConfiguration,
        sourceCapability: CaptureSourceCapability,
        encoding: CaptureEncodingPlan
    ) {
        self.configuration = configuration
        self.sourceCapability = sourceCapability
        self.encoding = encoding
    }
}
