import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

public enum ScreenCaptureKitConfigurationFactory {
    public static let maximumQueueDepth = 8

    public static func make(
        for validated: ValidatedCaptureConfiguration,
        queueDepth: Int = 6
    ) throws -> SCStreamConfiguration {
        guard (1...maximumQueueDepth).contains(queueDepth) else {
            throw ScreenCaptureKitConfigurationError.invalidQueueDepth(queueDepth)
        }
        let configuration = SCStreamConfiguration()
        configuration.width = validated.encoding.dimensions.width
        configuration.height = validated.encoding.dimensions.height
        configuration.minimumFrameInterval = CMTime(
            value: 1,
            timescale: CMTimeScale(validated.encoding.frameRate.rawValue)
        )
        configuration.queueDepth = queueDepth
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.captureDynamicRange = .SDR
        configuration.showsCursor = validated.encoding.cursorCapture == .embedded
        configuration.showMouseClicks = validated.encoding.cursorCapture == .embedded
        configuration.capturesAudio = validated.configuration.capturesSystemAudio
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 2
        configuration.captureMicrophone = validated.encoding.microphoneDeviceID != nil
        configuration.microphoneCaptureDeviceID = validated.encoding.microphoneDeviceID
        configuration.ignoreShadowsSingleWindow = true
        return configuration
    }
}

public enum ScreenCaptureKitConfigurationError: Error, Equatable, Sendable {
    case invalidQueueDepth(Int)
}
