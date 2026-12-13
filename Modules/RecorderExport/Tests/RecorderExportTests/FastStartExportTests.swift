import AVFoundation
import VideoToolbox
import XCTest
@testable import RecorderExport

final class FastStartExportTests: XCTestCase {
    func testMP4SettingsRequireHardwareEncodingRec709AACAndFastStart() throws {
        let validated = try validatedProfile(
            ExportProfile.mp4H264AAC(width: 1_920, height: 1_080, framesPerSecond: 60)
        )
        let video = AVFoundationExportSettings.videoSettings(for: validated)
        let compression = try XCTUnwrap(video[AVVideoCompressionPropertiesKey] as? [String: Any])
        let encoder = try XCTUnwrap(video[AVVideoEncoderSpecificationKey] as? [String: Any])
        let color = try XCTUnwrap(video[AVVideoColorPropertiesKey] as? [String: Any])
        let audio = AVFoundationExportSettings.audioSettings(for: validated)
        let outputURL = URL(fileURLWithPath: "/tmp/export.mp4")
        let options = try AVFoundationExportSettings.fastStartOptions(
            outputURL: outputURL,
            profile: validated
        )

        XCTAssertEqual(AVFoundationExportSettings.fileType(for: .mp4H264AAC), .mp4)
        XCTAssertEqual(video[AVVideoCodecKey] as? AVVideoCodecType, .h264)
        XCTAssertEqual(compression[AVVideoExpectedSourceFrameRateKey] as? Int, 60)
        XCTAssertNil(compression[AVVideoEncoderSpecificationKey])
        XCTAssertEqual(
            encoder[kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String] as? Bool,
            true
        )
        XCTAssertEqual(color[AVVideoColorPrimariesKey] as? String, AVVideoColorPrimaries_ITU_R_709_2)
        XCTAssertEqual(audio[AVFormatIDKey] as? AudioFormatID, kAudioFormatMPEG4AAC)
        XCTAssertEqual(audio[AVSampleRateKey] as? Int, 48_000)
        XCTAssertTrue(options.shouldOptimizeForNetworkUse)
        XCTAssertFalse(options.permitsOverwrite)
        XCTAssertEqual(options.outputURL, outputURL)
    }

    func testMOVHEVCMapsToQuickTimeAndRespectsDisabledFastStart() throws {
        let profile = ExportProfile.movHEVCAAC(
            width: 3_840,
            height: 2_160,
            fastStartPolicy: .disabled
        )
        let validated = try validatedProfile(profile)
        let video = AVFoundationExportSettings.videoSettings(for: validated)
        let options = try AVFoundationExportSettings.fastStartOptions(
            outputURL: URL(fileURLWithPath: "/tmp/archive.mov"),
            profile: validated
        )

        XCTAssertEqual(AVFoundationExportSettings.fileType(for: .movHEVCAAC), .mov)
        XCTAssertEqual(video[AVVideoCodecKey] as? AVVideoCodecType, .hevc)
        XCTAssertFalse(options.shouldOptimizeForNetworkUse)
    }

    func testFastStartOptionsRejectMismatchedExtension() throws {
        let validated = try validatedProfile(
            ExportProfile.mp4H264AAC(width: 1_280, height: 720)
        )

        XCTAssertThrowsError(try AVFoundationExportSettings.fastStartOptions(
            outputURL: URL(fileURLWithPath: "/tmp/export.mov"),
            profile: validated
        )) { error in
            XCTAssertEqual(
                error as? AVFoundationExportSettingsError,
                .outputExtensionMismatch(expected: "mp4", actual: "mov")
            )
        }
    }

    private func validatedProfile(_ profile: ExportProfile) throws -> ValidatedExportProfile {
        try ExportProfileValidator.validate(
            profile,
            against: ExportHardwareCapabilities(
                supportedFormats: [.mp4H264AAC, .movHEVCAAC],
                hardwareAcceleratedVideoCodecs: [.h264, .hevc]
            )
        )
    }
}
