import Combine
import Foundation
import RecorderCore

extension RecorderProjectEditorStore {
    func saveNow() async throws {
        autosaveTask?.cancel()
        autosaveTask = nil
        while isSaving {
            await withCheckedContinuation { continuation in
                saveWaiters.append(continuation)
            }
        }
        guard let snapshot = document, let projectURL = selectedProjectURL else {
            throw RecorderProjectEditorStoreError.projectNotLoaded
        }
        guard isDirty else { return }
        let savingGeneration = mutationGeneration
        isSaving = true
        status = .saving
        lastErrorMessage = nil
        defer {
            isSaving = false
            let waiting = saveWaiters
            saveWaiters.removeAll()
            waiting.forEach { $0.resume() }
        }
        do {
            try await persistence.save(snapshot, to: projectURL)
            guard selectedProjectURL == projectURL else { return }
            if mutationGeneration == savingGeneration {
                isDirty = false
                refreshRecoveryPresentation(for: document)
            } else {
                isDirty = true
                scheduleAutosave()
            }
        } catch {
            isDirty = true
            setFailure("Das Projekt konnte nicht gespeichert werden.")
            throw error
        }
    }

    func setAudio(
        trackType: TimelineTrackType,
        gainDecibels: Double,
        isMuted: Bool,
        fadeInMs: Int64,
        fadeOutMs: Int64,
        clipID: UUID?
    ) throws {
        try mutate { candidate in
            guard gainDecibels.isFinite,
                  (-96 ... 24).contains(gainDecibels),
                  fadeInMs >= 0,
                  fadeOutMs >= 0
            else { throw RecorderProjectEditorStoreError.invalidEditorValue }
            try Self.updateClips(in: &candidate, trackType: trackType, clipID: clipID) { clip in
                clip.audio = TimelineAudioSettings(
                    gainDecibels: gainDecibels,
                    isMuted: isMuted,
                    fadeInMs: fadeInMs,
                    fadeOutMs: fadeOutMs
                )
            }
            if clipID == nil {
                for index in candidate.manifest.timeline.tracks.indices
                where candidate.manifest.timeline.tracks[index].type == trackType {
                    candidate.manifest.timeline.tracks[index].isMuted = isMuted
                }
            }
        }
    }

    @discardableResult
    func mutate<Result>(
        touchDocument: Bool = true,
        _ operation: (inout RecorderProjectDocument) throws -> Result
    ) throws -> Result {
        try requireEditingAccess()
        guard let current = document else { throw RecorderProjectEditorStoreError.projectNotLoaded }
        var candidate = current
        do {
            let result = try operation(&candidate)
            if touchDocument { touch(&candidate, newerThan: current) }
            try RecorderProjectValidator.validate(candidate)
            history.record(current)
            commitEditedDocument(candidate)
            return result
        } catch {
            setFailure("Die Änderung konnte nicht übernommen werden.")
            throw error
        }
    }

    func touch(_ candidate: inout RecorderProjectDocument, newerThan current: RecorderProjectDocument) {
        let checkpoint = now()
        candidate.manifest.modifiedAt = checkpoint
        candidate.recovery.autosaveSequence = max(
            candidate.recovery.autosaveSequence,
            current.recovery.autosaveSequence
        ) + 1
        candidate.recovery.lastCheckpointAt = checkpoint
    }

    func commitEditedDocument(_ candidate: RecorderProjectDocument) {
        document = candidate
        mutationGeneration &+= 1
        isDirty = true
        lastErrorMessage = nil
        normalizeTransientState(for: candidate)
        refreshRecoveryPresentation(for: candidate)
        scheduleAutosave()
    }

    func commitRestoredDocument(_ candidate: RecorderProjectDocument) {
        document = candidate
        mutationGeneration &+= 1
        isDirty = true
        lastErrorMessage = nil
        normalizeTransientState(for: candidate)
        refreshRecoveryPresentation(for: candidate)
        scheduleAutosave()
    }

    func normalizeTransientState(for candidate: RecorderProjectDocument) {
        playheadMs = min(playheadMs, candidate.manifest.timeline.durationMs)
        let clipIDs = Set(candidate.manifest.timeline.tracks.flatMap(\.clips).map(\.id))
        selection.clipIDs.formIntersection(clipIDs)
        if let range = selection.timeRange, range.endMs > candidate.manifest.timeline.durationMs {
            selection.timeRange = nil
        }
    }

    func refreshRecoveryPresentation(for candidate: RecorderProjectDocument?) {
        guard let candidate else {
            recoveryNotice = nil
            status = .closed
            return
        }
        if candidate.recovery.isIncompleteCapture {
            let notice = RecorderProjectRecoveryNotice(state: candidate.recovery)
            recoveryNotice = notice
            status = .recoveryRequired(message: notice.message)
        } else {
            recoveryNotice = nil
            status = .ready
        }
    }

    func scheduleAutosave() {
        autosaveTask?.cancel()
        let expectedGeneration = mutationGeneration
        let delay = autosaveDelay
        let sleep = sleep
        autosaveTask = Task { @MainActor [weak self] in
            do { try await sleep(delay) }
            catch { return }
            guard !Task.isCancelled,
                  let self,
                  self.mutationGeneration == expectedGeneration,
                  self.isDirty
            else { return }
            self.autosaveTask = nil
            try? await self.saveNow()
        }
    }

    func setFailure(_ message: String) {
        lastErrorMessage = message
        status = .failed(message: message)
    }

    static func updateClips(
        in candidate: inout RecorderProjectDocument,
        trackType: TimelineTrackType,
        clipID: UUID?,
        operation: (inout TimelineClip) -> Void
    ) throws {
        let trackIndices = candidate.manifest.timeline.tracks.indices.filter {
            candidate.manifest.timeline.tracks[$0].type == trackType
        }
        guard !trackIndices.isEmpty else { throw RecorderProjectEditorStoreError.trackMissing(trackType) }
        var didUpdate = false
        for trackIndex in trackIndices {
            for clipIndex in candidate.manifest.timeline.tracks[trackIndex].clips.indices {
                if let clipID, candidate.manifest.timeline.tracks[trackIndex].clips[clipIndex].id != clipID {
                    continue
                }
                operation(&candidate.manifest.timeline.tracks[trackIndex].clips[clipIndex])
                didUpdate = true
            }
        }
        if let clipID, !didUpdate { throw RecorderProjectEditorStoreError.clipMissing(clipID) }
        guard didUpdate else { throw RecorderProjectEditorStoreError.trackMissing(trackType) }
    }

    static func sortZoomKeyframes(_ candidate: inout RecorderProjectDocument) {
        candidate.zoomKeyframes.sort { ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString) }
    }

    static func sortTranscript(_ candidate: inout RecorderProjectDocument) {
        candidate.transcript.segments.sort { ($0.startMs, $0.id.uuidString) < ($1.startMs, $1.id.uuidString) }
    }

    static func sortChapters(_ candidate: inout RecorderProjectDocument) {
        candidate.chapters.chapters.sort { ($0.startMs, $0.id.uuidString) < ($1.startMs, $1.id.uuidString) }
    }
}
