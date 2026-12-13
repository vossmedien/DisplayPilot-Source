import AVFoundation
import AudioToolbox
import Foundation
import VideoToolbox

public enum AVFoundationExportSettings {
    public static func fileType(for format: ExportFormat) -> AVFileType {
        switch format {
        case .mp4H264AAC: .mp4
        case .movHEVCAAC: .mov
        }
    }

    public static func videoSettings(
        for validated: ValidatedExportProfile
    ) -> [String: Any] {
        let profile = validated.profile
        let codec: AVVideoCodecType = profile.videoCodec == .h264 ? .h264 : .hevc
        return [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: profile.dimensions.width,
            AVVideoHeightKey: profile.dimensions.height,
            AVVideoEncoderSpecificationKey: [
                kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true
            ],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: profile.videoBitRate,
                AVVideoExpectedSourceFrameRateKey: profile.framesPerSecond,
                AVVideoMaxKeyFrameIntervalKey: profile.framesPerSecond * 2,
                AVVideoAllowFrameReorderingKey: false
            ]
        ]
    }

    public static func audioSettings(
        for validated: ValidatedExportProfile
    ) -> [String: Any] {
        let profile = validated.profile
        return [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: profile.audioSampleRate,
            AVNumberOfChannelsKey: profile.audioChannelCount,
            AVEncoderBitRateKey: profile.audioBitRate
        ]
    }

    public static func fastStartOptions(
        outputURL: URL,
        profile: ValidatedExportProfile
    ) throws -> FastStartExportOptions {
        guard outputURL.pathExtension.lowercased() == profile.profile.format.fileExtension else {
            throw AVFoundationExportSettingsError.outputExtensionMismatch(
                expected: profile.profile.format.fileExtension,
                actual: outputURL.pathExtension
            )
        }
        return FastStartExportOptions(
            outputURL: outputURL.standardizedFileURL,
            format: profile.profile.format,
            shouldOptimizeForNetworkUse: profile.optimizeForNetworkUse,
            permitsOverwrite: false
        )
    }
}

public enum AVFoundationExportSettingsError: Error, Equatable, Sendable {
    case outputExtensionMismatch(expected: String, actual: String)
}
