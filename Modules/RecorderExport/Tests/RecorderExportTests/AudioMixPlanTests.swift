import RecorderCore
import XCTest
@testable import RecorderExport

final class AudioMixPlanTests: XCTestCase {
    func testSeparateBusesReceiveIndependentGainAndFadeAutomation() throws {
        let systemID = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        let microphoneID = UUID(uuidString: "10000000-0000-0000-0000-000000000002")!
        let inputs = [
            ExportAudioMixInput(
                id: systemID,
                bus: .systemAudio,
                projectRange: try MillisecondRange(startMs: 0, endMs: 10_000),
                gainDecibels: -6,
                isMuted: false,
                fadeInMs: 1_000,
                fadeOutMs: 2_000
            ),
            ExportAudioMixInput(
                id: microphoneID,
                bus: .microphone,
                projectRange: try MillisecondRange(startMs: 500, endMs: 8_500),
                gainDecibels: 3,
                isMuted: false,
                fadeInMs: 0,
                fadeOutMs: 0
            )
        ]

        let plan = try AudioMixPlanner.makePlan(inputs: inputs)
        let system = try XCTUnwrap(plan.tracks.first { $0.id == systemID })
        let microphone = try XCTUnwrap(plan.tracks.first { $0.id == microphoneID })

        XCTAssertEqual(system.bus, .systemAudio)
        XCTAssertEqual(system.automation.count, 3)
        XCTAssertEqual(system.automation[0].range.startMs, 0)
        XCTAssertEqual(system.automation[0].range.endMs, 1_000)
        XCTAssertEqual(system.automation[0].startLinearGain, 0)
        XCTAssertEqual(system.automation[0].curve, .linear)
        XCTAssertEqual(system.automation[2].range.startMs, 8_000)
        XCTAssertEqual(system.automation[2].endLinearGain, 0)
        XCTAssertEqual(system.baseLinearGain, AudioMixPlanner.linearGain(decibels: -6), accuracy: 0.000_01)

        XCTAssertEqual(microphone.bus, .microphone)
        XCTAssertEqual(microphone.automation.count, 1)
        XCTAssertEqual(microphone.automation[0].curve, .constant)
        XCTAssertEqual(microphone.baseLinearGain, AudioMixPlanner.linearGain(decibels: 3), accuracy: 0.000_01)
    }

    func testMuteOverridesGainAndFadesWithZeroAutomation() throws {
        let input = ExportAudioMixInput(
            id: UUID(),
            bus: .microphone,
            projectRange: try MillisecondRange(startMs: 1_000, endMs: 3_000),
            gainDecibels: 12,
            isMuted: true,
            fadeInMs: 500,
            fadeOutMs: 500
        )

        let track = try XCTUnwrap(AudioMixPlanner.makePlan(inputs: [input]).tracks.first)

        XCTAssertTrue(track.isMuted)
        XCTAssertEqual(track.baseLinearGain, 0)
        XCTAssertEqual(track.automation.count, 1)
        XCTAssertEqual(track.automation[0].range, input.projectRange)
        XCTAssertEqual(track.automation[0].startLinearGain, 0)
        XCTAssertEqual(track.automation[0].endLinearGain, 0)
    }

    func testTrackMuteIsCombinedWithClipAudioSettings() throws {
        let clip = TimelineClip(
            sourceReferenceID: "mic-1",
            sourceRange: try MillisecondRange(startMs: 0, endMs: 2_000),
            projectStartMs: 4_000,
            audio: TimelineAudioSettings(
                gainDecibels: 4,
                isMuted: false,
                fadeInMs: 200,
                fadeOutMs: 300
            )
        )
        let track = TimelineTrack(type: .microphone, name: "Mic", isMuted: true, clips: [clip])

        let input = try ExportAudioMixInput(track: track, clip: clip, bus: .microphone)

        XCTAssertTrue(input.isMuted)
        XCTAssertEqual(input.projectRange.startMs, 4_000)
        XCTAssertEqual(input.projectRange.endMs, 6_000)
    }

    func testInvalidFadeAndDuplicateInputsAreRejected() throws {
        let id = UUID()
        let input = ExportAudioMixInput(
            id: id,
            bus: .systemAudio,
            projectRange: try MillisecondRange(startMs: 0, endMs: 1_000),
            gainDecibels: 0,
            isMuted: false,
            fadeInMs: 600,
            fadeOutMs: 500
        )

        XCTAssertThrowsError(try AudioMixPlanner.makePlan(inputs: [input])) { error in
            XCTAssertEqual(error as? AudioMixPlanError, .fadesExceedDuration(id))
        }

        let valid = ExportAudioMixInput(
            id: id,
            bus: .systemAudio,
            projectRange: try MillisecondRange(startMs: 0, endMs: 1_000),
            gainDecibels: 0,
            isMuted: false,
            fadeInMs: 0,
            fadeOutMs: 0
        )
        XCTAssertThrowsError(try AudioMixPlanner.makePlan(inputs: [valid, valid])) { error in
            XCTAssertEqual(error as? AudioMixPlanError, .duplicateInput(id))
        }
    }
}
