@preconcurrency import AVFoundation
import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore

enum RecorderCaptureRecoveryServiceError: Error, Equatable {
    case captureIdentityMismatch
    case invalidRecoveryArtifact
    case invalidRecoveryTimeline
}

/// Serializes relaunch recovery so simultaneous library refreshes cannot race
/// two metadata generations into the same project bundle.
actor RecorderCaptureRecoveryService {
    static let shared = RecorderCaptureRecoveryService()

    func loadReconcilingAbandonedCapture(
        at bundleURL: URL,
        projectStore: RecorderProjectStore,
        now: Date = Date()
    ) async throws -> RecorderProjectDocument {
        let standardizedBundleURL = bundleURL.standardizedFileURL
        let original = try await projectStore.load(from: standardizedBundleURL)
        let mediaRoot = standardizedBundleURL.appendingPathComponent("media", isDirectory: true)
        let manifestURL = mediaRoot.appendingPathComponent(
            CaptureRecoveryCoordinator.manifestFileName,
            isDirectory: false
        )
        // A committed project does not have to originate from a live capture.
        // In that normal case there is no recovery manifest to reconcile, and
        // asking URLResourceValues about the missing path would throw and make
        // the library falsely quarantine an otherwise healthy project.
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            return original
        }
        guard try isSafeDirectory(mediaRoot), try isSafeRegularFile(manifestURL) else {
            return original
        }

        let coordinator = CaptureRecoveryCoordinator(rootURL: mediaRoot)
        var capture = try await coordinator.load()
        guard capture.captureID == original.manifest.projectID else {
            throw RecorderCaptureRecoveryServiceError.captureIdentityMismatch
        }
        capture = try await coordinator.reconcilePromotions(now: now)
        if capture.state == .recording || capture.state == .paused {
            try await coordinator.markInterrupted(code: "application-relaunch", now: now)
            capture = try await coordinator.snapshot()
        }
        if let salvaged = try? await salvageCompletedStagingSegment(
            coordinator: coordinator,
            manifest: capture,
            document: original,
            mediaRoot: mediaRoot,
            now: now
        ) {
            capture = salvaged
        }

        let finalizedSegments = try validatedFinalizedPrefix(
            in: capture,
            mediaRoot: mediaRoot,
            alreadyCommittedThrough: original.recovery.lastCommittedSegment
        )
        let segmentsToRecover = finalizedSegments.filter {
            $0.index > original.recovery.lastCommittedSegment
        }
        let ranges: [UUID: MillisecondRange]
        if segmentsToRecover.isEmpty {
            ranges = [:]
        } else {
            ranges = try await resolvedProjectRanges(
                for: finalizedSegments,
                document: original,
                mediaRoot: mediaRoot
            )
        }
        var candidate = original
        var recoveredMedia = false

        for segment in segmentsToRecover {
            guard let range = ranges[segment.timelineSegmentID] else {
                throw RecorderCaptureRecoveryServiceError.invalidRecoveryTimeline
            }
            for artifact in segment.artifacts {
                let referenceID = Self.referenceID(for: artifact.role, segment: segment)
                let relativePath = "media/\(artifact.relativePath)"
                let expectedReference = RecorderMediaReference(
                    relativePath: relativePath,
                    mediaType: RecorderLiveSession.mediaType(for: artifact.role),
                    sourceReferenceID: referenceID,
                    durationMs: range.durationMs,
                    byteCount: artifact.byteCount
                )
                if let existing = candidate.manifest.media.first(where: {
                    $0.sourceReferenceID == referenceID || $0.relativePath == relativePath
                }) {
                    guard existing == expectedReference else {
                        throw RecorderCaptureRecoveryServiceError.invalidRecoveryArtifact
                    }
                } else {
                    candidate.manifest.media.append(expectedReference)
                    recoveredMedia = true
                }

                let trackType = RecorderLiveSession.trackType(for: artifact.role)
                if let existingTrack = candidate.manifest.timeline.tracks.first(where: {
                    $0.clips.contains { $0.sourceReferenceID == referenceID }
                }) {
                    guard existingTrack.type == trackType else {
                        throw RecorderCaptureRecoveryServiceError.invalidRecoveryTimeline
                    }
                } else {
                    let trackIndex: Int
                    if let existingIndex = candidate.manifest.timeline.tracks.firstIndex(where: {
                        $0.type == trackType
                    }) {
                        trackIndex = existingIndex
                    } else {
                        candidate.manifest.timeline.tracks.append(TimelineTrack(
                            type: trackType,
                            name: RecorderLiveSession.trackName(for: artifact.role)
                        ))
                        trackIndex = candidate.manifest.timeline.tracks.index(
                            before: candidate.manifest.timeline.tracks.endIndex
                        )
                    }
                    candidate.manifest.timeline.tracks[trackIndex].clips.append(TimelineClip(
                        id: StableUUID.derived(
                            from: segment.timelineSegmentID,
                            discriminator: "capture-recovery:\(artifact.role.rawValue)"
                        ),
                        sourceReferenceID: referenceID,
                        sourceRange: try MillisecondRange(startMs: 0, endMs: range.durationMs),
                        projectStartMs: range.startMs,
                        linkedGroupID: segment.timelineSegmentID
                    ))
                    recoveredMedia = true
                }
            }
        }

        for index in candidate.manifest.timeline.tracks.indices {
            candidate.manifest.timeline.tracks[index].clips.sort {
                ($0.projectStartMs, $0.id.uuidString) < ($1.projectStartMs, $1.id.uuidString)
            }
        }
        candidate.manifest.media.sort { $0.relativePath < $1.relativePath }

        let recoveredCursorEvents = try cursorEvents(
            from: segmentsToRecover,
            mediaRoot: mediaRoot
        )
        var knownCursorEventIDs = Set(candidate.cursorEvents.map(\.id))
        for event in recoveredCursorEvents where knownCursorEventIDs.insert(event.id).inserted {
            candidate.cursorEvents.append(event)
            recoveredMedia = true
        }
        candidate.cursorEvents.sort {
            ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString)
        }

        let finalizedCount = capture.segments.filter { $0.state == .finalized }.count
        let hasUnusableFinalizedSegment = finalizedSegments.count != finalizedCount
        let latestCommittedSegment = finalizedSegments.map(\.index).max() ?? -1
        let captureNeedsAcknowledgement = capture.state != .stopped || hasUnusableFinalizedSegment
        let wasAlreadyAcknowledged = !original.recovery.isIncompleteCapture
            && original.recovery.lastCommittedSegment >= latestCommittedSegment
            && !recoveredMedia
        let shouldPresentRecovery = captureNeedsAcknowledgement && !wasAlreadyAcknowledged
        let failureCode: String?
        if shouldPresentRecovery {
            failureCode = hasUnusableFinalizedSegment
                ? "recovery-artifact-invalid"
                : (capture.interruptionCode ?? "capture-interrupted")
        } else {
            failureCode = nil
        }

        let recoveryMetadataChanged = candidate.recovery.lastCommittedSegment != max(
            candidate.recovery.lastCommittedSegment,
            latestCommittedSegment
        ) || candidate.recovery.isIncompleteCapture != shouldPresentRecovery
            || candidate.recovery.failureCode != failureCode
        guard recoveredMedia || recoveryMetadataChanged else { return original }

        candidate.manifest.modifiedAt = now
        candidate.recovery.autosaveSequence = original.recovery.autosaveSequence + 1
        candidate.recovery.lastCommittedSegment = max(
            original.recovery.lastCommittedSegment,
            latestCommittedSegment
        )
        candidate.recovery.isIncompleteCapture = shouldPresentRecovery
        candidate.recovery.lastCheckpointAt = now
        candidate.recovery.failureCode = failureCode
        try RecorderProjectValidator.validate(candidate)
        try await projectStore.save(candidate, to: standardizedBundleURL)
        return candidate
    }

}
