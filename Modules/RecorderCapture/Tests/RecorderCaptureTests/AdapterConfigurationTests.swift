import AVFoundation
import ScreenCaptureKit
import VideoToolbox
import XCTest
@testable import RecorderCapture

final class AdapterConfigurationTests: XCTestCase {
    func testScreenCaptureConfigurationIsBoundedSDRAndSeparatesAudioInputs() throws {
        let validated = try validatedConfiguration()
        let configuration = try ScreenCaptureKitConfigurationFactory.make(
            for: validated,
            queueDepth: 6
        )

        XCTAssertEqual(configuration.width, 1_920)
        XCTAssertEqual(configuration.height, 1_080)
        XCTAssertEqual(configuration.minimumFrameInterval.value, 1)
        XCTAssertEqual(configuration.minimumFrameInterval.timescale, 60)
        XCTAssertEqual(configuration.queueDepth, 6)
        XCTAssertEqual(configuration.captureDynamicRange, .SDR)
        XCTAssertFalse(configuration.showsCursor)
        XCTAssertFalse(configuration.showMouseClicks)
        XCTAssertTrue(configuration.capturesAudio)
        XCTAssertTrue(configuration.excludesCurrentProcessAudio)
        XCTAssertTrue(configuration.captureMicrophone)
        XCTAssertEqual(configuration.microphoneCaptureDeviceID, "mic-1")
    }

    func testScreenCaptureQueueDepthCannotGrowWithoutBound() throws {
        let validated = try validatedConfiguration()
        XCTAssertThrowsError(try ScreenCaptureKitConfigurationFactory.make(
            for: validated,
            queueDepth: 9
        )) { error in
            XCTAssertEqual(
                error as? ScreenCaptureKitConfigurationError,
                .invalidQueueDepth(9)
            )
        }
    }

    func testAssetWriterSettingsRequireHardwareEncodingAndAAC() throws {
        let plan = try validatedConfiguration().encoding
        let video = AssetWriterSettingsFactory.videoSettings(for: plan)
        let compression = try XCTUnwrap(video[AVVideoCompressionPropertiesKey] as? [String: Any])
        let encoder = try XCTUnwrap(video[AVVideoEncoderSpecificationKey] as? [String: Any])
        let audio = AssetWriterSettingsFactory.audioSettings(bitRate: plan.audioBitRate, channelCount: 2)

        XCTAssertEqual(video[AVVideoCodecKey] as? AVVideoCodecType, .h264)
        XCTAssertEqual(compression[AVVideoAverageBitRateKey] as? Int, plan.videoBitRate)
        XCTAssertEqual(
            encoder[kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String] as? Bool,
            true
        )
        XCTAssertNil(compression[AVVideoEncoderSpecificationKey])
        XCTAssertEqual(audio[AVFormatIDKey] as? AudioFormatID, kAudioFormatMPEG4AAC)
        XCTAssertEqual(audio[AVSampleRateKey] as? Int, 48_000)
        XCTAssertEqual(audio[AVEncoderBitRateKey] as? Int, plan.audioBitRate)
    }

    private func validatedConfiguration() throws -> ValidatedCaptureConfiguration {
        let capabilities = CaptureHardwareCapabilities(
            sources: [CaptureSourceCapability(
                identity: .display(1),
                nativeDimensions: CaptureDimensions(width: 3_840, height: 2_160),
                supportedFrameRates: [.fps30, .fps60],
                supportedVideoCodecs: [.h264, .hevc],
                supportsSystemAudio: true
            )],
            hardwareAcceleratedVideoCodecs: [.h264, .hevc],
            microphoneDeviceIDs: ["mic-1"],
            defaultMicrophoneDeviceID: "mic-1",
            supportsCursorMetadata: true
        )
        return try CaptureConfigurationValidator.validate(
            CaptureConfiguration(
                source: .display(displayID: 1),
                resolution: .fullHD1080,
                frameRate: .fps60,
                videoCodec: .h264,
                capturesSystemAudio: true,
                microphone: .device(id: "mic-1"),
                cursorMode: .editableWithEmbeddedFallback
            ),
            against: capabilities
        )
    }
}
