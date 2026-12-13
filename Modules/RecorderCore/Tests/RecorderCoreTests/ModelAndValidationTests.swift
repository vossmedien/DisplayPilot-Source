import Foundation
import Testing
@testable import RecorderCore

@Suite("Recorder core models")
struct ModelAndValidationTests {
    @Test("Unknown string track types remain forward compatible")
    func unknownTrackTypeRoundTrips() throws {
        let type = TimelineTrackType(rawValue: "future-b-roll")
        let data = try JSONEncoder().encode(type)
        #expect(String(decoding: data, as: UTF8.self) == "\"future-b-roll\"")
        #expect(try JSONDecoder().decode(TimelineTrackType.self, from: data) == type)
    }

    @Test("Invalid millisecond ranges fail during decoding")
    func invalidRangeFailsDecode() {
        let data = Data(#"{"startMs":100,"endMs":100}"#.utf8)
        #expect(throws: RecorderCoreError.self) {
            try JSONDecoder().decode(MillisecondRange.self, from: data)
        }
    }

    @Test("A complete project validates")
    func projectValidates() throws {
        try RecorderProjectValidator.validate(RecorderCoreTestFixtures.document())
    }

    @Test("Capture performance is backward compatible, auditable, and validated")
    func capturePerformanceRoundTripsAndValidates() throws {
        var document = try RecorderCoreTestFixtures.document()
        let legacyData = try JSONEncoder().encode(document.manifest)
        let legacy = try JSONDecoder().decode(RecorderProjectManifest.self, from: legacyData)
        #expect(legacy.capturePerformance == nil)

        document.manifest.capturePerformance = RecorderCapturePerformance(
            observedScreenFrames: 120_000,
            droppedScreenFrames: 12,
            droppedNonScreenSamples: 3
        )
        let data = try JSONEncoder().encode(document.manifest)
        let decoded = try JSONDecoder().decode(RecorderProjectManifest.self, from: data)
        #expect(decoded.capturePerformance == document.manifest.capturePerformance)
        #expect(abs((decoded.capturePerformance?.droppedScreenFramePercent ?? -1) - 0.01) < 0.000_001)
        try RecorderProjectValidator.validate(document)

        document.manifest.capturePerformance?.droppedScreenFrames = 120_001
        #expect(throws: RecorderCoreError.self) {
            try RecorderProjectValidator.validate(document)
        }
    }

    @Test("Overlapping clips are rejected")
    func overlapRejected() throws {
        var document = try RecorderCoreTestFixtures.document()
        document.manifest.timeline.tracks[0].clips[1].projectStartMs = 5_000
        #expect(throws: RecorderCoreError.overlappingClips(trackID: document.manifest.timeline.tracks[0].id)) {
            try RecorderProjectValidator.validate(document)
        }
    }

    @Test("Linked tracks must share an exact project range")
    func linkedRangeMismatchRejected() throws {
        var document = try RecorderCoreTestFixtures.document()
        document.manifest.timeline.tracks[1].clips[0].sourceRange = try MillisecondRange(
            startMs: 0,
            endMs: 9_999
        )
        #expect(throws: RecorderCoreError.invalidLinkedGroup(RecorderCoreTestFixtures.groupOne)) {
            try RecorderProjectValidator.validate(document)
        }
    }

    @Test("Invalid transforms, gain and empty crop apertures fail closed")
    func invalidRendererValuesRejected() throws {
        var document = try RecorderCoreTestFixtures.document()
        document.manifest.timeline.tracks[0].clips[0].audio.gainDecibels = .nan
        #expect(throws: RecorderCoreError.self) {
            try RecorderProjectValidator.validate(document)
        }

        document = try RecorderCoreTestFixtures.document()
        document.manifest.timeline.tracks[0].clips[0].transform.cropLeading = 0.6
        document.manifest.timeline.tracks[0].clips[0].transform.cropTrailing = 0.4
        #expect(throws: RecorderCoreError.self) {
            try RecorderProjectValidator.validate(document)
        }

        document = try RecorderCoreTestFixtures.document()
        document.manifest.timeline.tracks[0].clips[0].transform.positionX = .infinity
        #expect(throws: RecorderCoreError.self) {
            try RecorderProjectValidator.validate(document)
        }
    }

    @Test("Inline overlay clips validate without pretending to be media files")
    func inlineOverlayClipsValidate() throws {
        var document = try RecorderCoreTestFixtures.document()
        document.manifest.timeline.tracks.append(TimelineTrack(
            type: .futureOverlay,
            name: "Overlay",
            clips: [TimelineClip(
                sourceReferenceID: "inline-overlay:test",
                sourceRange: try MillisecondRange(startMs: 0, endMs: 1_000),
                projectStartMs: 1_000
            )],
            metadata: [TimelineTrackMetadataKey.clipStorage: TimelineClipStorage.inlineMetadata]
        ))

        try RecorderProjectValidator.validate(document)
    }

    @Test("Media tracks cannot bypass reference validation with inline storage metadata")
    func inlineStorageCannotBypassMediaValidation() throws {
        var document = try RecorderCoreTestFixtures.document()
        document.manifest.timeline.tracks[0].metadata[TimelineTrackMetadataKey.clipStorage] =
            TimelineClipStorage.inlineMetadata

        #expect(throws: RecorderCoreError.self) {
            try RecorderProjectValidator.validate(document)
        }
    }

    @Test("Unsafe relative paths never escape packages")
    func unsafePathsRejected() throws {
        for path in ["../video.mp4", "/video.mp4", "thumbnails//one.jpg", "a\\b"] {
            #expect(throws: RecorderCoreError.self) {
                try PackagePathPolicy.validate(path)
            }
        }
        try PackagePathPolicy.validate("thumbnails/one.jpg")
    }
}
