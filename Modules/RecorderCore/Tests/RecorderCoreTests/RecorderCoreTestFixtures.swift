import Foundation
@testable import RecorderCore

enum RecorderCoreTestFixtures {
    static let groupOne = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
    static let groupTwo = UUID(uuidString: "10000000-0000-0000-0000-000000000002")!
    static let groupThree = UUID(uuidString: "10000000-0000-0000-0000-000000000003")!

    static func document() throws -> RecorderProjectDocument {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let groups = [groupOne, groupTwo, groupThree]
        let screen = TimelineTrack(
            type: .screen,
            name: "Screen",
            clips: try groups.enumerated().map { index, group in
                TimelineClip(
                    sourceReferenceID: "screen-\(index)",
                    sourceRange: try MillisecondRange(startMs: 0, endMs: 10_000),
                    projectStartMs: Int64(index * 10_000),
                    linkedGroupID: group
                )
            }
        )
        let microphone = TimelineTrack(
            type: .microphone,
            name: "Microphone",
            clips: try groups.enumerated().map { index, group in
                TimelineClip(
                    sourceReferenceID: "mic-\(index)",
                    sourceRange: try MillisecondRange(startMs: 0, endMs: 10_000),
                    projectStartMs: Int64(index * 10_000),
                    linkedGroupID: group
                )
            }
        )
        let transcript = try groups.indices.map { index in
            TranscriptSegment(
                startMs: Int64(index * 10_000 + 1_000),
                endMs: Int64(index * 10_000 + 2_000),
                text: "Abschnitt \(index)",
                sourceReferenceID: "screen-\(index)",
                sourceRange: try MillisecondRange(startMs: 1_000, endMs: 2_000)
            )
        }
        let chapters = groups.indices.map { index in
            ChapterMarker(
                startMs: Int64(index * 10_000),
                endMs: Int64((index + 1) * 10_000),
                title: "Kapitel \(index)",
                summary: "Zusammenfassung"
            )
        }
        let source = RecorderSourceDescriptor(
            kind: .window,
            stableIdentifier: "fixture-window",
            sourceWidth: 1_920,
            sourceHeight: 1_080,
            framesPerSecond: 30
        )
        let media = groups.indices.flatMap { index in
            [
                RecorderMediaReference(
                    relativePath: "media/screen-\(index).mov",
                    mediaType: "video/quicktime",
                    sourceReferenceID: "screen-\(index)",
                    durationMs: 10_000,
                    byteCount: 1_024
                ),
                RecorderMediaReference(
                    relativePath: "media/mic-\(index).m4a",
                    mediaType: "audio/mp4",
                    sourceReferenceID: "mic-\(index)",
                    durationMs: 10_000,
                    byteCount: 512
                )
            ]
        }
        let manifest = RecorderProjectManifest(
            createdAt: now,
            modifiedAt: now,
            appVersion: "1.0.0",
            appBuild: "500",
            sourceCommit: String(repeating: "a", count: 40),
            source: source,
            media: media,
            timeline: RecorderTimeline(tracks: [screen, microphone])
        )
        return RecorderProjectDocument(
            manifest: manifest,
            transcript: TranscriptDocument(segments: transcript),
            chapters: ChapterDocument(chapters: chapters),
            cursorEvents: [
                CursorEvent(
                    timeMs: 500,
                    type: .move,
                    normalizedX: 0.5,
                    normalizedY: 0.5,
                    sourceReferenceID: "screen-0",
                    sourceTimeMs: 500
                )
            ],
            zoomKeyframes: [
                ZoomKeyframe(
                    timeMs: 750,
                    scale: 1.5,
                    focusX: 0.5,
                    focusY: 0.5,
                    isSuggested: true,
                    isAccepted: true
                )
            ],
            recovery: RecorderRecoveryState(lastCheckpointAt: now)
        )
    }
}
