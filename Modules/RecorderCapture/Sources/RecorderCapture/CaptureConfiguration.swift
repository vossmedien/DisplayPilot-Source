import Foundation

public struct CapturePixelRect: Codable, Equatable, Hashable, Sendable {
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int

    public init(x: Int, y: Int, width: Int, height: Int) throws {
        guard x >= 0, y >= 0, width > 0, height > 0 else {
            throw CaptureConfigurationError.invalidRegion
        }
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    private enum CodingKeys: String, CodingKey {
        case x, y, width, height
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            x: values.decode(Int.self, forKey: .x),
            y: values.decode(Int.self, forKey: .y),
            width: values.decode(Int.self, forKey: .width),
            height: values.decode(Int.self, forKey: .height)
        )
    }
}

public enum CaptureSource: Codable, Equatable, Hashable, Sendable {
    case window(windowID: UInt32)
    case display(displayID: UInt32)
    case region(displayID: UInt32, rect: CapturePixelRect)

    public var capabilityIdentity: CaptureSourceIdentity {
        switch self {
        case .window(let windowID): .window(windowID)
        case .display(let displayID), .region(let displayID, _): .display(displayID)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type, windowID, displayID, rect
    }

    private enum SourceType: String, Codable {
        case window, display, region
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .window(let windowID):
            try values.encode(SourceType.window, forKey: .type)
            try values.encode(windowID, forKey: .windowID)
        case .display(let displayID):
            try values.encode(SourceType.display, forKey: .type)
            try values.encode(displayID, forKey: .displayID)
        case .region(let displayID, let rect):
            try values.encode(SourceType.region, forKey: .type)
            try values.encode(displayID, forKey: .displayID)
            try values.encode(rect, forKey: .rect)
        }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(SourceType.self, forKey: .type) {
        case .window:
            self = .window(windowID: try values.decode(UInt32.self, forKey: .windowID))
        case .display:
            self = .display(displayID: try values.decode(UInt32.self, forKey: .displayID))
        case .region:
            self = .region(
                displayID: try values.decode(UInt32.self, forKey: .displayID),
                rect: try values.decode(CapturePixelRect.self, forKey: .rect)
            )
        }
    }
}

public enum CaptureOutputResolution: String, CaseIterable, Codable, Sendable {
    case source
    case ultraHD4K = "4k"
    case qhd1440 = "1440p"
    case fullHD1080 = "1080p"
    case hd720 = "720p"

    public var landscapeBounds: CaptureDimensions? {
        switch self {
        case .source: nil
        case .ultraHD4K: CaptureDimensions(width: 3_840, height: 2_160)
        case .qhd1440: CaptureDimensions(width: 2_560, height: 1_440)
        case .fullHD1080: CaptureDimensions(width: 1_920, height: 1_080)
        case .hd720: CaptureDimensions(width: 1_280, height: 720)
        }
    }
}

public enum CaptureFrameRate: Int, CaseIterable, Codable, Sendable {
    case fps30 = 30
    case fps60 = 60
}

public enum CaptureVideoCodec: String, CaseIterable, Codable, Sendable {
    case h264
    case hevc
}

public enum CaptureDynamicRange: String, CaseIterable, Codable, Sendable {
    case sdr
}

public struct CaptureCustomQuality: Codable, Equatable, Sendable {
    public let videoBitRate: Int
    public let audioBitRate: Int
    public let keyFrameIntervalSeconds: Int

    public init(videoBitRate: Int, audioBitRate: Int, keyFrameIntervalSeconds: Int) {
        self.videoBitRate = videoBitRate
        self.audioBitRate = audioBitRate
        self.keyFrameIntervalSeconds = keyFrameIntervalSeconds
    }
}

public enum CaptureQuality: Codable, Equatable, Sendable {
    case compact
    case balanced
    case high
    case custom(CaptureCustomQuality)

    private enum CodingKeys: String, CodingKey {
        case preset, custom
    }

    private enum Preset: String, Codable {
        case compact, balanced, high, custom
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .compact: try values.encode(Preset.compact, forKey: .preset)
        case .balanced: try values.encode(Preset.balanced, forKey: .preset)
        case .high: try values.encode(Preset.high, forKey: .preset)
        case .custom(let custom):
            try values.encode(Preset.custom, forKey: .preset)
            try values.encode(custom, forKey: .custom)
        }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(Preset.self, forKey: .preset) {
        case .compact: self = .compact
        case .balanced: self = .balanced
        case .high: self = .high
        case .custom: self = .custom(try values.decode(CaptureCustomQuality.self, forKey: .custom))
        }
    }
}

public enum CaptureDeviceSelection: Codable, Equatable, Hashable, Sendable {
    case systemDefault
    case device(id: String)

    private enum CodingKeys: String, CodingKey {
        case type, id
    }

    private enum SelectionType: String, Codable {
        case systemDefault, device
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .systemDefault:
            try values.encode(SelectionType.systemDefault, forKey: .type)
        case .device(let id):
            try values.encode(SelectionType.device, forKey: .type)
            try values.encode(id, forKey: .id)
        }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(SelectionType.self, forKey: .type) {
        case .systemDefault: self = .systemDefault
        case .device: self = .device(id: try values.decode(String.self, forKey: .id))
        }
    }
}

public enum CursorCaptureMode: String, CaseIterable, Codable, Sendable {
    case editableWithEmbeddedFallback
    case editableRequired
    case embedded
    case hidden
}

public struct CaptureConfiguration: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let source: CaptureSource
    public let resolution: CaptureOutputResolution
    public let frameRate: CaptureFrameRate
    public let quality: CaptureQuality
    public let videoCodec: CaptureVideoCodec
    public let dynamicRange: CaptureDynamicRange
    public let capturesSystemAudio: Bool
    public let microphone: CaptureDeviceSelection?
    public let camera: CaptureDeviceSelection?
    public let cursorMode: CursorCaptureMode

    public init(
        schemaVersion: Int = CaptureConfiguration.currentSchemaVersion,
        source: CaptureSource,
        resolution: CaptureOutputResolution = .source,
        frameRate: CaptureFrameRate = .fps30,
        quality: CaptureQuality = .balanced,
        videoCodec: CaptureVideoCodec = .h264,
        dynamicRange: CaptureDynamicRange = .sdr,
        capturesSystemAudio: Bool = true,
        microphone: CaptureDeviceSelection? = nil,
        camera: CaptureDeviceSelection? = nil,
        cursorMode: CursorCaptureMode = .editableWithEmbeddedFallback
    ) {
        self.schemaVersion = schemaVersion
        self.source = source
        self.resolution = resolution
        self.frameRate = frameRate
        self.quality = quality
        self.videoCodec = videoCodec
        self.dynamicRange = dynamicRange
        self.capturesSystemAudio = capturesSystemAudio
        self.microphone = microphone
        self.camera = camera
        self.cursorMode = cursorMode
    }
}

public enum CaptureConfigurationError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case invalidRegion
    case sourceUnavailable(CaptureSourceIdentity)
    case regionOutsideDisplay
    case unsupportedResolution(CaptureOutputResolution)
    case unsupportedFrameRate(CaptureFrameRate)
    case unsupportedCodec(CaptureVideoCodec)
    case hardwareEncoderUnavailable(CaptureVideoCodec)
    case systemAudioUnavailable
    case microphoneUnavailable(String?)
    case cameraUnavailable(String?)
    case cursorMetadataUnavailable
    case invalidCustomVideoBitRate(Int)
    case invalidCustomAudioBitRate(Int)
    case invalidKeyFrameInterval(Int)
}
