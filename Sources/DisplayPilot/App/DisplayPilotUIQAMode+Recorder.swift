import Foundation
import RecorderCore

extension DisplayPilotUIQAMode {
    func seedRecorderProjectIfNeeded(
        sourceURL: URL = URL(
            fileURLWithPath: "/System/Library/CoreServices/ControlCenter.app/Contents/Resources/BentoGalleryIntroduction.mov"
        ),
        durationMs: Int64 = 16_013,
        sourceWidth: Int = 400,
        sourceHeight: Int = 258,
        framesPerSecond: Int = 60
    ) async throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: sourceURL.path),
              durationMs >= 3_000,
              sourceWidth > 0,
              sourceHeight > 0,
              framesPerSecond > 0,
              let projectID = UUID(uuidString: "8b038eee-0ef4-48ca-b722-876dbd73a55b")
        else { throw DisplayPilotUIQARecorderFixtureError.invalidSource }

        let library = makeRecorderProjectLibrary()
        let root = try library.rootDirectory()
        let bundleURL = root.appendingPathComponent(
            "DisplayPilot-Recorder-QA.displaypilotproject",
            isDirectory: true
        )
        guard !fileManager.fileExists(atPath: bundleURL.path) else { return }

        let stagedBundleURL = root.appendingPathComponent(
            ".DisplayPilot-Recorder-QA-\(UUID().uuidString).displaypilotproject",
            isDirectory: true
        )
        defer {
            if fileManager.fileExists(atPath: stagedBundleURL.path) {
                try? fileManager.removeItem(at: stagedBundleURL)
            }
        }

        let relativeMediaPath = "media/screen/uiqa-source.mov"
        let byteCount = try sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let sourceReferenceID = "uiqa-screen-source"
        let fullRange = try MillisecondRange(startMs: 0, endMs: durationMs)
        let checkpoint = Date(timeIntervalSince1970: 1_787_500_000)
        let screenTrack = TimelineTrack(
            type: .screen,
            name: "DisplayPilot QA",
            clips: [TimelineClip(
                sourceReferenceID: sourceReferenceID,
                sourceRange: fullRange,
                projectStartMs: 0
            )]
        )
        guard let overlayClip = RecorderOverlayClip(
            kind: .title,
            text: "DisplayPilot Recorder QA",
            startMs: 500,
            durationMs: 2_000
        ).timelineClip else {
            throw DisplayPilotUIQARecorderFixtureError.invalidOverlay
        }
        let overlayTrack = TimelineTrack(
            type: .futureOverlay,
            name: "Hinweise",
            clips: [overlayClip],
            metadata: [TimelineTrackMetadataKey.clipStorage: TimelineClipStorage.inlineMetadata]
        )
        var document = RecorderProjectDocument(
            manifest: RecorderProjectManifest(
                projectID: projectID,
                createdAt: checkpoint,
                modifiedAt: checkpoint,
                appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "UIQA",
                appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "UIQA",
                sourceCommit: Bundle.main.object(forInfoDictionaryKey: "DisplayPilotSourceCommit") as? String ?? "UIQA",
                source: RecorderSourceDescriptor(
                    kind: .window,
                    stableIdentifier: "displaypilot-uiqa-system-video",
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight,
                    framesPerSecond: framesPerSecond
                ),
                media: [RecorderMediaReference(
                    relativePath: relativeMediaPath,
                    mediaType: "video/quicktime",
                    sourceReferenceID: sourceReferenceID,
                    durationMs: durationMs,
                    byteCount: Int64(byteCount)
                )],
                timeline: RecorderTimeline(tracks: [screenTrack, overlayTrack])
            ),
            transcript: TranscriptDocument(segments: [
                TranscriptSegment(
                    id: UUID(uuidString: "b4a4969f-dd38-4daa-af01-345d18e7c111")!,
                    startMs: durationMs * 5 / 100,
                    endMs: durationMs * 28 / 100,
                    text: "DisplayPilot Recorder QA: Aufnahme vorbereiten."
                ),
                TranscriptSegment(
                    id: UUID(uuidString: "b4a4969f-dd38-4daa-af01-345d18e7c112")!,
                    startMs: durationMs * 32 / 100,
                    endMs: durationMs * 62 / 100,
                    text: "Pause, Fortsetzen und Stop verlustsicher prüfen."
                ),
                TranscriptSegment(
                    id: UUID(uuidString: "b4a4969f-dd38-4daa-af01-345d18e7c113")!,
                    startMs: durationMs * 66 / 100,
                    endMs: durationMs * 96 / 100,
                    text: "Untertitel und Kapitel als WebVTT ausgeben."
                )
            ]),
            chapters: ChapterDocument(chapters: [
                ChapterMarker(
                    id: UUID(uuidString: "0317c8e3-577f-4a48-840e-587a22338111")!,
                    startMs: 0,
                    endMs: durationMs / 2,
                    title: "Aufnahme",
                    summary: "Quelle wählen und Aufnahme starten."
                ),
                ChapterMarker(
                    id: UUID(uuidString: "0317c8e3-577f-4a48-840e-587a22338112")!,
                    startMs: durationMs / 2,
                    endMs: durationMs,
                    title: "Bearbeitung und Export",
                    summary: "Transkript, Kapitel und Ausgabe prüfen."
                )
            ]),
            recovery: RecorderRecoveryState(lastCheckpointAt: checkpoint)
        )
        RecorderPresentationService.apply(.training, to: &document)
        try await library.projectStore.save(document, to: stagedBundleURL)

        let stagedMediaURL = stagedBundleURL.appendingPathComponent(relativeMediaPath)
        try fileManager.copyItem(at: sourceURL, to: stagedMediaURL)
        try fileManager.moveItem(at: stagedBundleURL, to: bundleURL)
    }
}

private enum DisplayPilotUIQARecorderFixtureError: Error {
    case invalidSource
    case invalidOverlay
}
