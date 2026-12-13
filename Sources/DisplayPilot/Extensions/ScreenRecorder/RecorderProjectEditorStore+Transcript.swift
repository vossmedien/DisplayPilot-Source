import Combine
import Foundation
import RecorderCore

extension RecorderProjectEditorStore {
    func addTranscriptSegment(_ segment: TranscriptSegment) throws {
        try mutate { candidate in
            candidate.transcript.segments.append(segment)
            TimelineEditor.anchorTranscriptToScreenSources(document: &candidate)
            Self.sortTranscript(&candidate)
        }
    }

    func updateTranscriptSegment(_ segment: TranscriptSegment) throws {
        try mutate { candidate in
            guard let index = candidate.transcript.segments.firstIndex(where: { $0.id == segment.id }) else {
                throw RecorderProjectEditorStoreError.transcriptSegmentMissing(segment.id)
            }
            candidate.transcript.segments[index] = segment
            TimelineEditor.anchorTranscriptToScreenSources(document: &candidate)
            Self.sortTranscript(&candidate)
        }
    }

    func removeTranscriptSegment(id: UUID) throws {
        try mutate { candidate in
            guard let index = candidate.transcript.segments.firstIndex(where: { $0.id == id }) else {
                throw RecorderProjectEditorStoreError.transcriptSegmentMissing(id)
            }
            candidate.transcript.segments.remove(at: index)
        }
    }

    /// Replaces segments and AI provenance as one validated history entry so a
    /// partial provider result can never become observable or autosaved.
    func replaceTranscript(_ transcript: TranscriptDocument) throws {
        try mutate { candidate in
            candidate.transcript = transcript
            TimelineEditor.anchorTranscriptToScreenSources(document: &candidate)
            Self.sortTranscript(&candidate)
        }
    }

    func addChapter(_ chapter: ChapterMarker) throws {
        try mutate { candidate in
            candidate.chapters.chapters.append(chapter)
            Self.sortChapters(&candidate)
        }
    }

    func updateChapter(_ chapter: ChapterMarker) throws {
        try mutate { candidate in
            guard let index = candidate.chapters.chapters.firstIndex(where: { $0.id == chapter.id }) else {
                throw RecorderProjectEditorStoreError.chapterMissing(chapter.id)
            }
            candidate.chapters.chapters[index] = chapter
            Self.sortChapters(&candidate)
        }
    }

    func removeChapter(id: UUID) throws {
        try mutate { candidate in
            guard let index = candidate.chapters.chapters.firstIndex(where: { $0.id == id }) else {
                throw RecorderProjectEditorStoreError.chapterMissing(id)
            }
            candidate.chapters.chapters.remove(at: index)
        }
    }

    /// Replaces chapters and AI provenance atomically and rolls back the whole
    /// document if any chapter violates RecorderCore's timeline contract.
    func replaceChapters(_ chapters: ChapterDocument) throws {
        try mutate { candidate in
            candidate.chapters = chapters
        }
    }

    func markRecoveryRestored() throws {
        try mutate { candidate in
            guard candidate.recovery.isIncompleteCapture else {
                throw RecorderProjectEditorStoreError.recoveryNotRequired
            }
            candidate.recovery.isIncompleteCapture = false
            candidate.recovery.failureCode = nil
        }
    }

}
