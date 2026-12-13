import CoreMedia
import XCTest
@testable import RecorderCapture

final class CaptureClockNormalizerTests: XCTestCase {
    func testRetimesEveryTimestampAndPreservesDuration() throws {
        let duration = CMTime(value: 1, timescale: 30)
        let presentation = CMTime(value: 150, timescale: 30)
        let decode = CMTime(value: 149, timescale: 30)
        let sample = try CMSampleBuffer(
            dataBuffer: nil,
            formatDescription: nil,
            numSamples: 1,
            sampleTimings: [CMSampleTimingInfo(
                duration: duration,
                presentationTimeStamp: presentation,
                decodeTimeStamp: decode
            )],
            sampleSizes: [0]
        )
        let offset = CMTime(value: 60, timescale: 30)

        let retimed = try CaptureClockNormalizer.retime(sample) {
            CMTimeAdd($0, offset)
        }
        let timing = try XCTUnwrap(retimed.sampleTimingInfos().first)

        XCTAssertEqual(timing.duration, duration)
        XCTAssertEqual(timing.presentationTimeStamp, CMTimeAdd(presentation, offset))
        XCTAssertEqual(timing.decodeTimeStamp, CMTimeAdd(decode, offset))
        XCTAssertEqual(CMSampleBufferGetPresentationTimeStamp(sample), presentation)
    }

    func testAlignsPresentationTimeAndKeepsRelativeDecodeTiming() throws {
        let duration = CMTime(value: 1, timescale: 60)
        let presentation = CMTime(value: 600, timescale: 60)
        let decode = CMTime(value: 599, timescale: 60)
        let sample = try CMSampleBuffer(
            dataBuffer: nil,
            formatDescription: nil,
            numSamples: 1,
            sampleTimings: [CMSampleTimingInfo(
                duration: duration,
                presentationTimeStamp: presentation,
                decodeTimeStamp: decode
            )],
            sampleSizes: [0]
        )
        let authoritativePresentation = CMTime(value: 1_800, timescale: 60)

        let retimed = try CaptureClockNormalizer.alignPresentationTime(
            sample,
            to: authoritativePresentation
        )
        let timing = try XCTUnwrap(retimed.sampleTimingInfos().first)

        XCTAssertEqual(timing.duration, duration)
        XCTAssertEqual(timing.presentationTimeStamp, authoritativePresentation)
        XCTAssertEqual(
            CMTimeSubtract(timing.presentationTimeStamp, timing.decodeTimeStamp),
            CMTimeSubtract(presentation, decode)
        )
        XCTAssertEqual(sample.presentationTimeStamp, presentation)
    }
}
