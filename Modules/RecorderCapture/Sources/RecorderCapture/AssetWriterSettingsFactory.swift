import AVFoundation
import AudioToolbox
import Foundation
import VideoToolbox

public enum AssetWriterSettingsFactory {
    public static func videoSettings(for plan: CaptureEncodingPlan) -> [String: Any] {
        let codec: AVVideoCodecType = plan.videoCodec == .h264 ? .h264 : .hevc
        return [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: plan.dimensions.width,
            AVVideoHeightKey: plan.dimensions.height,
            AVVideoEncoderSpecificationKey: [
                kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: plan.videoBitRate,
                AVVideoMaxKeyFrameIntervalKey: plan.keyFrameIntervalSeconds * plan.frameRate.rawValue,
                AVVideoAllowFrameReorderingKey: false,
                AVVideoExpectedSourceFrameRateKey: plan.frameRate.rawValue
            ]
        ]
    }

    public static func audioSettings(bitRate: Int, channelCount: Int) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: channelCount,
            AVEncoderBitRateKey: bitRate
        ]
    }
}
