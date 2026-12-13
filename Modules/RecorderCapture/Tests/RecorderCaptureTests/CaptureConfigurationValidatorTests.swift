import XCTest
@testable import RecorderCapture

final class CaptureConfigurationValidatorTests: XCTestCase {
    func testSupportedConfigurationMatrix() throws {
        let sources: [CaptureSource] = [
            .display(displayID: 1),
            .window(windowID: 99),
            .region(displayID: 1, rect: try CapturePixelRect(x: 0, y: 0, width: 1_920, height: 1_080))
        ]
        let qualities: [CaptureQuality] = [
            .compact,
            .balanced,
            .high,
            .custom(CaptureCustomQuality(
                videoBitRate: 12_000_000,
                audioBitRate: 192_000,
                keyFrameIntervalSeconds: 3
            ))
        ]
        var validatedCount = 0

        for source in sources {
            for frameRate in CaptureFrameRate.allCases {
                for quality in qualities {
                    for codec in CaptureVideoCodec.allCases {
                        let configuration = CaptureConfiguration(
                            source: source,
                            resolution: .source,
                            frameRate: frameRate,
                            quality: quality,
                            videoCodec: codec,
                            capturesSystemAudio: true,
                            microphone: .device(id: "mic-1"),
                            camera: .device(id: "camera-1"),
                            cursorMode: .editableWithEmbeddedFallback
                        )

                        let result = try CaptureConfigurationValidator.validate(
                            configuration,
                            against: fullCapabilities
                        )

                        XCTAssertEqual(result.configuration, configuration)
                        XCTAssertEqual(result.encoding.frameRate, frameRate)
                        XCTAssertEqual(result.encoding.videoCodec, codec)
                        XCTAssertGreaterThan(result.encoding.videoBitRate, 0)
                        XCTAssertEqual(result.encoding.microphoneDeviceID, "mic-1")
                        XCTAssertEqual(result.encoding.cameraDeviceID, "camera-1")
                        validatedCount += 1
                    }
                }
            }
        }
        XCTAssertEqual(validatedCount, 48)
    }

    func testConfigurationRoundTripsWithStableSchemaAndAssociatedValues() throws {
        let original = CaptureConfiguration(
            source: .region(
                displayID: 1,
                rect: try CapturePixelRect(x: 10, y: 20, width: 1_280, height: 720)
            ),
            resolution: .hd720,
            frameRate: .fps60,
            quality: .custom(CaptureCustomQuality(
                videoBitRate: 8_000_000,
                audioBitRate: 128_000,
                keyFrameIntervalSeconds: 2
            )),
            videoCodec: .hevc,
            capturesSystemAudio: false,
            microphone: .systemDefault,
            camera: nil,
            cursorMode: .embedded
        )

        let decoded = try JSONDecoder().decode(
            CaptureConfiguration.self,
            from: JSONEncoder().encode(original)
        )

        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.schemaVersion, 1)
    }

    func testFutureSchemaIsRejected() {
        let configuration = CaptureConfiguration(
            schemaVersion: 2,
            source: .display(displayID: 1)
        )

        XCTAssertThrowsError(try CaptureConfigurationValidator.validate(
            configuration,
            against: fullCapabilities
        )) { error in
            XCTAssertEqual(error as? CaptureConfigurationError, .unsupportedSchemaVersion(2))
        }
    }

    func testResolutionMustBeSupportedBySelectedSource() {
        let configuration = CaptureConfiguration(
            source: .window(windowID: 99),
            resolution: .ultraHD4K
        )

        XCTAssertThrowsError(try CaptureConfigurationValidator.validate(
            configuration,
            against: fullCapabilities
        )) { error in
            XCTAssertEqual(
                error as? CaptureConfigurationError,
                .unsupportedResolution(.ultraHD4K)
            )
        }
    }

    func testRegionMustRemainInsideDisplay() throws {
        let configuration = CaptureConfiguration(
            source: .region(
                displayID: 1,
                rect: try CapturePixelRect(x: 3_800, y: 2_000, width: 200, height: 200)
            )
        )

        XCTAssertThrowsError(try CaptureConfigurationValidator.validate(
            configuration,
            against: fullCapabilities
        )) { error in
            XCTAssertEqual(error as? CaptureConfigurationError, .regionOutsideDisplay)
        }
    }

    func testUnsupportedFrameRateAndHardwareCodecFailClosed() {
        let limitedSource = CaptureSourceCapability(
            identity: .display(1),
            nativeDimensions: CaptureDimensions(width: 3_840, height: 2_160),
            supportedFrameRates: [.fps30],
            supportedVideoCodecs: [.h264, .hevc],
            supportsSystemAudio: true
        )
        let capabilities = CaptureHardwareCapabilities(
            sources: [limitedSource],
            hardwareAcceleratedVideoCodecs: [.h264]
        )

        XCTAssertThrowsError(try CaptureConfigurationValidator.validate(
            CaptureConfiguration(source: .display(displayID: 1), frameRate: .fps60),
            against: capabilities
        )) { error in
            XCTAssertEqual(error as? CaptureConfigurationError, .unsupportedFrameRate(.fps60))
        }
        XCTAssertThrowsError(try CaptureConfigurationValidator.validate(
            CaptureConfiguration(source: .display(displayID: 1), videoCodec: .hevc),
            against: capabilities
        )) { error in
            XCTAssertEqual(error as? CaptureConfigurationError, .hardwareEncoderUnavailable(.hevc))
        }
    }

    func testOptionalDevicesAreValidatedAndResolved() {
        XCTAssertThrowsError(try CaptureConfigurationValidator.validate(
            CaptureConfiguration(
                source: .display(displayID: 1),
                microphone: .device(id: "missing")
            ),
            against: fullCapabilities
        )) { error in
            XCTAssertEqual(error as? CaptureConfigurationError, .microphoneUnavailable("missing"))
        }

        let result = try? CaptureConfigurationValidator.validate(
            CaptureConfiguration(
                source: .display(displayID: 1),
                microphone: .systemDefault,
                camera: .systemDefault
            ),
            against: fullCapabilities
        )
        XCTAssertEqual(result?.encoding.microphoneDeviceID, "mic-1")
        XCTAssertEqual(result?.encoding.cameraDeviceID, "camera-1")
    }

    func testCursorMetadataFallsBackOnlyWhenRequested() throws {
        let withoutInputMonitoring = CaptureHardwareCapabilities(
            sources: fullCapabilities.sources,
            hardwareAcceleratedVideoCodecs: fullCapabilities.hardwareAcceleratedVideoCodecs,
            supportsCursorMetadata: false
        )

        let fallback = try CaptureConfigurationValidator.validate(
            CaptureConfiguration(
                source: .display(displayID: 1),
                cursorMode: .editableWithEmbeddedFallback
            ),
            against: withoutInputMonitoring
        )
        XCTAssertEqual(fallback.encoding.cursorCapture, .embedded)

        XCTAssertThrowsError(try CaptureConfigurationValidator.validate(
            CaptureConfiguration(
                source: .display(displayID: 1),
                cursorMode: .editableRequired
            ),
            against: withoutInputMonitoring
        )) { error in
            XCTAssertEqual(error as? CaptureConfigurationError, .cursorMetadataUnavailable)
        }
    }

    func testCustomQualityBoundsAreEnforced() {
        let invalid = CaptureConfiguration(
            source: .display(displayID: 1),
            quality: .custom(CaptureCustomQuality(
                videoBitRate: 100,
                audioBitRate: 128_000,
                keyFrameIntervalSeconds: 2
            ))
        )

        XCTAssertThrowsError(try CaptureConfigurationValidator.validate(
            invalid,
            against: fullCapabilities
        )) { error in
            XCTAssertEqual(error as? CaptureConfigurationError, .invalidCustomVideoBitRate(100))
        }
    }

    private var fullCapabilities: CaptureHardwareCapabilities {
        CaptureHardwareCapabilities(
            sources: [
                CaptureSourceCapability(
                    identity: .display(1),
                    nativeDimensions: CaptureDimensions(width: 3_840, height: 2_160),
                    supportedFrameRates: [.fps30, .fps60],
                    supportedVideoCodecs: [.h264, .hevc],
                    supportsSystemAudio: true
                ),
                CaptureSourceCapability(
                    identity: .window(99),
                    nativeDimensions: CaptureDimensions(width: 2_560, height: 1_440),
                    supportedFrameRates: [.fps30, .fps60],
                    supportedVideoCodecs: [.h264, .hevc],
                    supportsSystemAudio: true
                )
            ],
            hardwareAcceleratedVideoCodecs: [.h264, .hevc],
            microphoneDeviceIDs: ["mic-1"],
            defaultMicrophoneDeviceID: "mic-1",
            cameraDeviceIDs: ["camera-1"],
            defaultCameraDeviceID: "camera-1",
            supportsCursorMetadata: true
        )
    }
}
