import Foundation

public enum ExportFormat: String, CaseIterable, Codable, Hashable, Sendable {
    case mp4H264AAC
    case movHEVCAAC

    public var fileExtension: String {
        switch self {
        case .mp4H264AAC: "mp4"
        case .movHEVCAAC: "mov"
        }
    }
}

public enum ExportVideoCodec: String, CaseIterable, Codable, Hashable, Sendable {
    case h264
    case hevc
}

public enum ExportAudioCodec: String, CaseIterable, Codable, Hashable, Sendable {
    case aac
}

public enum ExportFastStartPolicy: String, CaseIterable, Codable, Equatable, Sendable {
    case required
    case preferred
    case disabled
}

public struct ExportDimensions: Codable, Equatable, Hashable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public struct ExportProfile: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let format: ExportFormat
    public let dimensions: ExportDimensions
    public let framesPerSecond: Int
    public let videoBitRate: Int
    public let audioBitRate: Int
    public let audioSampleRate: Int
    public let audioChannelCount: Int
    public let fastStartPolicy: ExportFastStartPolicy

    public init(
        schemaVersion: Int = ExportProfile.currentSchemaVersion,
        format: ExportFormat,
        dimensions: ExportDimensions,
        framesPerSecond: Int,
        videoBitRate: Int,
        audioBitRate: Int = 192_000,
        audioSampleRate: Int = 48_000,
        audioChannelCount: Int = 2,
        fastStartPolicy: ExportFastStartPolicy = .required
    ) {
        self.schemaVersion = schemaVersion
        self.format = format
        self.dimensions = dimensions
        self.framesPerSecond = framesPerSecond
        self.videoBitRate = videoBitRate
        self.audioBitRate = audioBitRate
        self.audioSampleRate = audioSampleRate
        self.audioChannelCount = audioChannelCount
        self.fastStartPolicy = fastStartPolicy
    }

    public static func mp4H264AAC(
        width: Int,
        height: Int,
        framesPerSecond: Int = 30,
        videoBitRate: Int = 12_000_000,
        audioBitRate: Int = 192_000,
        fastStartPolicy: ExportFastStartPolicy = .required
    ) -> ExportProfile {
        ExportProfile(
            format: .mp4H264AAC,
            dimensions: ExportDimensions(width: width, height: height),
            framesPerSecond: framesPerSecond,
            videoBitRate: videoBitRate,
            audioBitRate: audioBitRate,
            fastStartPolicy: fastStartPolicy
        )
    }

    public static func movHEVCAAC(
        width: Int,
        height: Int,
        framesPerSecond: Int = 30,
        videoBitRate: Int = 10_000_000,
        audioBitRate: Int = 192_000,
        fastStartPolicy: ExportFastStartPolicy = .preferred
    ) -> ExportProfile {
        ExportProfile(
            format: .movHEVCAAC,
            dimensions: ExportDimensions(width: width, height: height),
            framesPerSecond: framesPerSecond,
            videoBitRate: videoBitRate,
            audioBitRate: audioBitRate,
            fastStartPolicy: fastStartPolicy
        )
    }

    public var videoCodec: ExportVideoCodec {
        switch format {
        case .mp4H264AAC: .h264
        case .movHEVCAAC: .hevc
        }
    }

    public var audioCodec: ExportAudioCodec { .aac }
}

public struct ExportHardwareCapabilities: Equatable, Sendable {
    public let supportedFormats: Set<ExportFormat>
    public let hardwareAcceleratedVideoCodecs: Set<ExportVideoCodec>
    public let supportedFrameRates: Set<Int>
    public let maximumDimensions: ExportDimensions
    public let supportedAudioSampleRates: Set<Int>
    public let supportedAudioChannelCounts: Set<Int>
    public let supportsNetworkOptimization: Bool

    public init(
        supportedFormats: Set<ExportFormat>,
        hardwareAcceleratedVideoCodecs: Set<ExportVideoCodec>,
        supportedFrameRates: Set<Int> = [30, 60],
        maximumDimensions: ExportDimensions = ExportDimensions(width: 7_680, height: 4_320),
        supportedAudioSampleRates: Set<Int> = [48_000],
        supportedAudioChannelCounts: Set<Int> = [1, 2],
        supportsNetworkOptimization: Bool = true
    ) {
        self.supportedFormats = supportedFormats
        self.hardwareAcceleratedVideoCodecs = hardwareAcceleratedVideoCodecs
        self.supportedFrameRates = supportedFrameRates
        self.maximumDimensions = maximumDimensions
        self.supportedAudioSampleRates = supportedAudioSampleRates
        self.supportedAudioChannelCounts = supportedAudioChannelCounts
        self.supportsNetworkOptimization = supportsNetworkOptimization
    }
}

public protocol ExportCapabilityProviding: Sendable {
    func currentExportCapabilities() async throws -> ExportHardwareCapabilities
}

public struct ValidatedExportProfile: Equatable, Sendable {
    public let profile: ExportProfile
    public let optimizeForNetworkUse: Bool

    public init(profile: ExportProfile, optimizeForNetworkUse: Bool) {
        self.profile = profile
        self.optimizeForNetworkUse = optimizeForNetworkUse
    }
}

public enum ExportProfileError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case unsupportedFormat(ExportFormat)
    case invalidDimensions(ExportDimensions)
    case dimensionsExceedHardwareLimit(ExportDimensions)
    case unsupportedFrameRate(Int)
    case invalidVideoBitRate(Int)
    case invalidAudioBitRate(Int)
    case unsupportedAudioSampleRate(Int)
    case unsupportedAudioChannelCount(Int)
    case hardwareEncoderUnavailable(ExportVideoCodec)
    case fastStartUnavailable
}

public enum ExportProfileValidator {
    private static let videoBitRateRange = 250_000...200_000_000
    private static let audioBitRateRange = 32_000...512_000

    public static func validate(
        _ profile: ExportProfile,
        against capabilities: ExportHardwareCapabilities
    ) throws -> ValidatedExportProfile {
        guard profile.schemaVersion == ExportProfile.currentSchemaVersion else {
            throw ExportProfileError.unsupportedSchemaVersion(profile.schemaVersion)
        }
        guard capabilities.supportedFormats.contains(profile.format) else {
            throw ExportProfileError.unsupportedFormat(profile.format)
        }
        guard profile.dimensions.width >= 2,
              profile.dimensions.height >= 2,
              profile.dimensions.width.isMultiple(of: 2),
              profile.dimensions.height.isMultiple(of: 2)
        else {
            throw ExportProfileError.invalidDimensions(profile.dimensions)
        }
        let fitsHardwareDimensions = (
            profile.dimensions.width <= capabilities.maximumDimensions.width &&
                profile.dimensions.height <= capabilities.maximumDimensions.height
        ) || (
            profile.dimensions.width <= capabilities.maximumDimensions.height &&
                profile.dimensions.height <= capabilities.maximumDimensions.width
        )
        guard fitsHardwareDimensions else {
            throw ExportProfileError.dimensionsExceedHardwareLimit(profile.dimensions)
        }
        guard capabilities.supportedFrameRates.contains(profile.framesPerSecond) else {
            throw ExportProfileError.unsupportedFrameRate(profile.framesPerSecond)
        }
        guard videoBitRateRange.contains(profile.videoBitRate) else {
            throw ExportProfileError.invalidVideoBitRate(profile.videoBitRate)
        }
        guard audioBitRateRange.contains(profile.audioBitRate) else {
            throw ExportProfileError.invalidAudioBitRate(profile.audioBitRate)
        }
        guard capabilities.supportedAudioSampleRates.contains(profile.audioSampleRate) else {
            throw ExportProfileError.unsupportedAudioSampleRate(profile.audioSampleRate)
        }
        guard capabilities.supportedAudioChannelCounts.contains(profile.audioChannelCount) else {
            throw ExportProfileError.unsupportedAudioChannelCount(profile.audioChannelCount)
        }
        guard capabilities.hardwareAcceleratedVideoCodecs.contains(profile.videoCodec) else {
            throw ExportProfileError.hardwareEncoderUnavailable(profile.videoCodec)
        }

        let optimizeForNetworkUse: Bool
        switch profile.fastStartPolicy {
        case .required:
            guard capabilities.supportsNetworkOptimization else {
                throw ExportProfileError.fastStartUnavailable
            }
            optimizeForNetworkUse = true
        case .preferred:
            optimizeForNetworkUse = capabilities.supportsNetworkOptimization
        case .disabled:
            optimizeForNetworkUse = false
        }
        return ValidatedExportProfile(
            profile: profile,
            optimizeForNetworkUse: optimizeForNetworkUse
        )
    }
}
