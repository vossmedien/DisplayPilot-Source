import CryptoKit
import Foundation
import LicenseCore
import RecorderAI
import RecorderCore
@preconcurrency import Speech

extension RecorderAIStore {
    func performChapterAnalysis(
        document: RecorderProjectDocument,
        projectURL: URL,
        editor: RecorderProjectEditorStore,
        requestedRange: MillisecondRange?
    ) async throws {
        let duration = document.manifest.timeline.durationMs
        let fullRange = try MillisecondRange(startMs: 0, endMs: duration)
        let target = requestedRange ?? fullRange
        guard target.endMs <= duration else {
            throw RecorderAIError.invalidConfiguration("Der Kapitelbereich liegt außerhalb des Projekts.")
        }
        let allSections = try HierarchicalAnalysisPlanner.sections(
            transcript: document.transcript.segments,
            projectDurationMs: duration
        )
        let sections = allSections.filter {
            $0.range.endMs > target.startMs && $0.range.startMs < target.endMs
        }.map { section in
            ContentAnalysisSection(
                range: (try? MillisecondRange(
                    startMs: max(section.range.startMs, target.startMs),
                    endMs: min(section.range.endMs, target.endMs)
                )) ?? section.range,
                transcript: section.transcript
            )
        }
        let configuration = try contentConfiguration()
        let languageCode = settings.languageCode
        let configFingerprint = try Self.chapterJobFingerprint(
            document: document,
            providerConfigurationFingerprint: configuration.configurationFingerprint,
            languageCode: languageCode,
            range: target,
            promptSchemaVersion: Self.chapterPromptSchemaVersion
        )
        let checkpointURL = checkpointURL(path: Self.chapterCheckpointPath, projectURL: projectURL)
        var checkpoint: RecorderChapterJobCheckpoint
        if FileManager.default.fileExists(atPath: checkpointURL.path) {
            let loaded = try Self.loadChapterCheckpoint(from: checkpointURL)
            guard loaded.schemaVersion == 2,
                  loaded.projectID == document.manifest.projectID,
                  Self.isSHA256(loaded.configurationFingerprint),
                  loaded.configurationFingerprint == configFingerprint,
                  loaded.languageCode == languageCode,
                  loaded.requestedRange == target,
                  loaded.completedSectionCount == loaded.batches.count,
                  loaded.completedSectionCount <= sections.count
            else { throw RecorderAIError.checkpointConfigurationMismatch }
            for (index, batch) in loaded.batches.enumerated() {
                try AnalysisResultValidator.validateChapters(batch, within: duration)
                let sectionRange = sections[index].range
                guard batch.allSatisfy({
                    $0.startMs >= sectionRange.startMs && $0.endMs <= sectionRange.endMs
                }) else {
                    throw RecorderAIError.invalidCheckpoint("Chapter checkpoint contains results outside its section")
                }
            }
            checkpoint = loaded
        } else {
            checkpoint = RecorderChapterJobCheckpoint(
                jobID: UUID(),
                projectID: document.manifest.projectID,
                configurationFingerprint: configFingerprint,
                languageCode: languageCode,
                requestedRange: target,
                completedSectionCount: 0,
                batches: [],
                updatedAt: Date()
            )
        }

        for index in checkpoint.completedSectionCount..<sections.count {
            try Task.checkCancellation()
            jobState = .analyzing(completed: index, total: sections.count)
            let section = sections[index]
            let result = try await configuration.provider.analyze(ContentAnalysisRequest(
                transcript: document.transcript.segments,
                projectDurationMs: duration,
                languageCode: languageCode,
                requestedRange: section.range,
                promptSchemaVersion: Self.chapterPromptSchemaVersion
            ))
            checkpoint.batches.append(result.chapters)
            checkpoint.completedSectionCount = index + 1
            checkpoint.updatedAt = Date()
            try Self.saveChapterCheckpoint(checkpoint, to: checkpointURL)
        }
        try Task.checkCancellation()
        guard let currentDocument = editor.document,
              currentDocument.manifest.projectID == document.manifest.projectID,
              try Self.chapterJobFingerprint(
                  document: currentDocument,
                  providerConfigurationFingerprint: configuration.configurationFingerprint,
                  languageCode: languageCode,
                  range: target,
                  promptSchemaVersion: Self.chapterPromptSchemaVersion
              ) == configFingerprint
        else { throw RecorderAIError.checkpointConfigurationMismatch }
        let generated = try HierarchicalAnalysisPlanner.mergeCandidates(
            checkpoint.batches,
            within: duration
        )
        let retained = document.chapters.chapters.filter {
            $0.endMs <= target.startMs || $0.startMs >= target.endMs
        }
        let merged = (retained + generated).sorted {
            ($0.startMs, $0.endMs, $0.id.uuidString) < ($1.startMs, $1.endMs, $1.id.uuidString)
        }
        try AnalysisResultValidator.validateChapters(merged, within: duration)
        let provenance = AnalysisProvenance(
            provider: configuration.kind.rawValue,
            model: configuration.model,
            promptVersion: Self.chapterPromptSchemaVersion,
            schemaVersion: 1,
            language: languageCode,
            processedRange: target
        )
        try editor.replaceChapters(ChapterDocument(provenance: provenance, chapters: merged))
        try await editor.saveNow()
        try Self.removeChapterCheckpoint(from: checkpointURL)
        jobState = .completed("\(generated.count) Kapitelvorschläge wurden gespeichert und bleiben editierbar.")
    }

}
