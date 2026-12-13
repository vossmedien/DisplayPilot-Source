import Foundation
import Testing
@testable import RecorderCore

@Suite("Non-destructive timeline editing")
struct TimelineEditorTests {
    private let checkpoint = Date(timeIntervalSince1970: 1_800_000_100)

    @Test("Split preserves synchronization and creates deterministic linked groups")
    func split() throws {
        var document = try RecorderCoreTestFixtures.document()
        try TimelineEditor.split(document: &document, at: 5_000, checkpointAt: checkpoint)

        let screen = document.manifest.timeline.tracks[0].clips
        let microphone = document.manifest.timeline.tracks[1].clips
        #expect(screen.count == 4)
        #expect(microphone.count == 4)
        #expect(screen[0].projectEndMs == 5_000)
        #expect(screen[1].projectStartMs == 5_000)
        #expect(screen[1].linkedGroupID == microphone[1].linkedGroupID)
        #expect(screen[1].linkedGroupID != RecorderCoreTestFixtures.groupOne)
        #expect(document.recovery.autosaveSequence == 1)
        try RecorderProjectValidator.validate(document)
    }

    @Test("Ripple delete trims media, shifts later content, and removes ghost annotations")
    func rippleDelete() throws {
        var document = try RecorderCoreTestFixtures.document()
        let deletion = try MillisecondRange(startMs: 5_000, endMs: 15_000)
        try TimelineEditor.rippleDelete(document: &document, range: deletion, checkpointAt: checkpoint)

        let clips = document.manifest.timeline.tracks[0].clips
        #expect(clips.map(\.projectStartMs) == [0, 5_000, 10_000])
        #expect(clips.map(\.durationMs) == [5_000, 5_000, 10_000])
        #expect(document.manifest.timeline.durationMs == 20_000)
        #expect(document.transcript.segments.map(\.text) == ["Abschnitt 0", "Abschnitt 2"])
        #expect(document.transcript.segments.map(\.startMs) == [1_000, 11_000])
        #expect(document.chapters.chapters.map(\.title) == ["Kapitel 2"])
        #expect(document.chapters.chapters.first?.startMs == 10_000)
        try RecorderProjectValidator.validate(document)
    }

    @Test("Reorder preserves and remaps transcript, chapters, cursor, and zoom deterministically")
    func reorder() throws {
        var document = try RecorderCoreTestFixtures.document()
        document.transcript.segments[0].sourceReferenceID = "deleted-ai-chunk.caf"
        try TimelineEditor.reorderLinkedGroups(
            document: &document,
            orderedGroupIDs: [
                RecorderCoreTestFixtures.groupThree,
                RecorderCoreTestFixtures.groupOne,
                RecorderCoreTestFixtures.groupTwo
            ],
            checkpointAt: checkpoint
        )

        let clips = document.manifest.timeline.tracks[0].clips
        #expect(clips.map(\.linkedGroupID) == [
            RecorderCoreTestFixtures.groupThree,
            RecorderCoreTestFixtures.groupOne,
            RecorderCoreTestFixtures.groupTwo
        ])
        #expect(document.transcript.segments.map(\.text) == [
            "Abschnitt 2", "Abschnitt 0", "Abschnitt 1"
        ])
        #expect(document.transcript.segments.map(\.startMs) == [1_000, 11_000, 21_000])
        #expect(document.transcript.segments[1].sourceReferenceID == "screen-0")
        #expect(document.cursorEvents.first?.timeMs == 10_500)
        #expect(document.cursorEvents.first?.sourceReferenceID == "screen-0")
        #expect(document.chapters.chapters.map(\.title) == ["Kapitel 2", "Kapitel 0", "Kapitel 1"])
        #expect(document.chapters.chapters.map(\.startMs) == [0, 10_000, 20_000])
        #expect(document.zoomKeyframes.map(\.timeMs) == [10_750])
        try RecorderProjectValidator.validate(document)
    }

    @Test("Reorder rejects a transcript range whose source clips become separated")
    func reorderRejectsSeparatedTranscriptRange() throws {
        var document = try RecorderCoreTestFixtures.document()
        document.transcript.segments.append(TranscriptSegment(
            startMs: 9_000,
            endMs: 11_000,
            text: "Übergreifender Satz"
        ))
        document.transcript.segments.sort { ($0.startMs, $0.id.uuidString) < ($1.startMs, $1.id.uuidString) }
        let original = document

        #expect(throws: RecorderCoreError.invalidEdit(
            "transcript segment crosses separated reordered clips"
        )) {
            try TimelineEditor.reorderLinkedGroups(
                document: &document,
                orderedGroupIDs: [
                    RecorderCoreTestFixtures.groupOne,
                    RecorderCoreTestFixtures.groupThree,
                    RecorderCoreTestFixtures.groupTwo
                ],
                checkpointAt: checkpoint
            )
        }
        #expect(document == original)
    }

    @Test("Undo and redo retain bounded immutable snapshots")
    func undoRedo() throws {
        let original = try RecorderCoreTestFixtures.document()
        var edited = original
        try TimelineEditor.split(document: &edited, at: 5_000, checkpointAt: checkpoint)
        var history = TimelineHistory(capacity: 2)
        history.record(original)

        let undone = history.undo(current: edited)
        #expect(undone == original)
        #expect(history.canRedo)
        #expect(history.redo(current: original) == edited)
    }
}
