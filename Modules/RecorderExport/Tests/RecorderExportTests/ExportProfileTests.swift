import XCTest
@testable import RecorderExport

final class ExportProfileTests: XCTestCase {
    func testMP4H264AACProfileValidatesWithRequiredFastStart() throws {
        let profile = ExportProfile.mp4H264AAC(
            width: 1_920,
            height: 1_080,
            framesPerSecond: 60,
            videoBitRate: 16_000_000
        )

        let validated = try ExportProfileValidator.validate(profile, against: fullCapabilities)

        XCTAssertEqual(validated.profile.format, .mp4H264AAC)
        XCTAssertEqual(validated.profile.videoCodec, .h264)
        XCTAssertEqual(validated.profile.audioCodec, .aac)
        XCTAssertTrue(validated.optimizeForNetworkUse)
    }

    func testOptionalMOVHEVCProfileRequiresFormatAndHardwareSupport() throws {
        let profile = ExportProfile.movHEVCAAC(width: 3_840, height: 2_160)
        let unsupported = ExportHardwareCapabilities(
            supportedFormats: [.mp4H264AAC],
            hardwareAcceleratedVideoCodecs: [.h264, .hevc]
        )

        XCTAssertThrowsError(try ExportProfileValidator.validate(profile, against: unsupported)) { error in
            XCTAssertEqual(error as? ExportProfileError, .unsupportedFormat(.movHEVCAAC))
        }

        let validated = try ExportProfileValidator.validate(profile, against: fullCapabilities)
        XCTAssertEqual(validated.profile.videoCodec, .hevc)
    }

    func testPreferredFastStartDowngradesButRequiredFailsClosed() throws {
        let capabilities = ExportHardwareCapabilities(
            supportedFormats: [.mp4H264AAC, .movHEVCAAC],
            hardwareAcceleratedVideoCodecs: [.h264, .hevc],
            supportsNetworkOptimization: false
        )
        let preferred = ExportProfile.movHEVCAAC(
            width: 1_920,
            height: 1_080,
            fastStartPolicy: .preferred
        )
        let required = ExportProfile.mp4H264AAC(width: 1_920, height: 1_080)

        let validated = try ExportProfileValidator.validate(preferred, against: capabilities)
        XCTAssertFalse(validated.optimizeForNetworkUse)
        XCTAssertThrowsError(try ExportProfileValidator.validate(required, against: capabilities)) { error in
            XCTAssertEqual(error as? ExportProfileError, .fastStartUnavailable)
        }
    }

    func testInvalidDimensionsBitratesAndHardwareEncoderFailClosed() {
        let odd = ExportProfile.mp4H264AAC(width: 1_919, height: 1_080)
        XCTAssertThrowsError(try ExportProfileValidator.validate(odd, against: fullCapabilities)) { error in
            XCTAssertEqual(
                error as? ExportProfileError,
                .invalidDimensions(ExportDimensions(width: 1_919, height: 1_080))
            )
        }

        let lowBitRate = ExportProfile.mp4H264AAC(
            width: 1_920,
            height: 1_080,
            videoBitRate: 100
        )
        XCTAssertThrowsError(try ExportProfileValidator.validate(lowBitRate, against: fullCapabilities)) { error in
            XCTAssertEqual(error as? ExportProfileError, .invalidVideoBitRate(100))
        }

        let noEncoder = ExportHardwareCapabilities(
            supportedFormats: [.mp4H264AAC],
            hardwareAcceleratedVideoCodecs: []
        )
        XCTAssertThrowsError(try ExportProfileValidator.validate(
            ExportProfile.mp4H264AAC(width: 1_920, height: 1_080),
            against: noEncoder
        )) { error in
            XCTAssertEqual(error as? ExportProfileError, .hardwareEncoderUnavailable(.h264))
        }
    }

    func testPortraitDimensionsUseRotatedHardwareBounds() throws {
        let portrait = ExportProfile.mp4H264AAC(width: 1_080, height: 1_920)
        let capabilities = ExportHardwareCapabilities(
            supportedFormats: [.mp4H264AAC],
            hardwareAcceleratedVideoCodecs: [.h264],
            maximumDimensions: ExportDimensions(width: 1_920, height: 1_080)
        )

        let validated = try ExportProfileValidator.validate(portrait, against: capabilities)

        XCTAssertEqual(validated.profile.dimensions, ExportDimensions(width: 1_080, height: 1_920))
    }

    private var fullCapabilities: ExportHardwareCapabilities {
        ExportHardwareCapabilities(
            supportedFormats: [.mp4H264AAC, .movHEVCAAC],
            hardwareAcceleratedVideoCodecs: [.h264, .hevc],
            supportsNetworkOptimization: true
        )
    }
}
