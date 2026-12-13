@preconcurrency import AVFoundation
import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore

extension RecorderCaptureRecoveryService {
    func validatedFinalizedPrefix(
        in manifest: CaptureRecoveryManifest,
        mediaRoot: URL,
        alreadyCommittedThrough lastCommittedSegment: Int
    ) throws -> [CaptureRecoverySegment] {
        var result: [CaptureRecoverySegment] = []
        for segment in manifest.segments.sorted(by: { $0.index < $1.index }) {
            guard segment.state == .finalized else { break }
            if segment.index <= lastCommittedSegment {
                result.append(segment)
                continue
            }
            guard !segment.artifacts.isEmpty,
                  segment.artifacts.contains(where: { $0.role == .screenVideo })
            else { break }
            var roles = Set<CaptureArtifactRole>()
            var segmentIsValid = true
            for artifact in segment.artifacts {
                guard roles.insert(artifact.role).inserted,
                      artifact.byteCount > 0,
                      let artifactURL = try? artifactURL(artifact, below: mediaRoot),
                      let byteCount = try? regularFileSize(artifactURL, below: mediaRoot),
                      byteCount == artifact.byteCount
                else {
                    segmentIsValid = false
                    break
                }
            }
            guard segmentIsValid else { break }
            result.append(segment)
        }
        return result
    }

    func salvageCompletedStagingSegment(
        coordinator: CaptureRecoveryCoordinator,
        manifest: CaptureRecoveryManifest,
        document: RecorderProjectDocument,
        mediaRoot: URL,
        now: Date
    ) async throws -> CaptureRecoveryManifest? {
        let ordered = manifest.segments.sorted(by: { $0.index < $1.index })
        let finalizedPrefix = Array(ordered.prefix(while: { $0.state == .finalized }))
        guard finalizedPrefix.count < ordered.count else { return nil }
        let interrupted = ordered[finalizedPrefix.count]
        guard interrupted.state == .writing || interrupted.state == .interrupted else {
            return nil
        }
        let recoverable = try await coordinator.recoverableSegments()
        guard let candidate = recoverable.first(where: { $0.segmentID == interrupted.id }),
              candidate.directory.standardizedFileURL == mediaRoot
                  .appendingPathComponent(interrupted.stagingRelativePath, isDirectory: true)
                  .standardizedFileURL,
              candidate.presentRoles.contains(.screenVideo)
        else { return nil }

        var validRoles = Set<CaptureArtifactRole>()
        for role in candidate.presentRoles {
            let url = candidate.directory.appendingPathComponent(role.fileName, isDirectory: false)
            guard (try? regularFileSize(url, below: mediaRoot)) != nil else { continue }
            switch role {
            case .screenVideo:
                guard await mediaContainsTrack(at: url, mediaType: .video) else { return nil }
                validRoles.insert(role)
            case .cameraVideo:
                if await mediaContainsTrack(at: url, mediaType: .video) { validRoles.insert(role) }
            case .systemAudio, .microphoneAudio:
                if await mediaContainsTrack(at: url, mediaType: .audio) { validRoles.insert(role) }
            case .cursorEvents:
                if (try? cursorEvents(at: url)) != nil { validRoles.insert(role) }
            }
        }
        guard validRoles.contains(.screenVideo) else { return nil }

        let priorRanges = try await resolvedProjectRanges(
            for: finalizedPrefix,
            document: document,
            mediaRoot: mediaRoot
        )
        let projectStartMs = finalizedPrefix.last
            .flatMap { priorRanges[$0.timelineSegmentID]?.endMs } ?? 0
        let durationMs = try await mediaDurationMs(
            at: candidate.directory.appendingPathComponent(
                CaptureArtifactRole.screenVideo.fileName,
                isDirectory: false
            )
        )
        try await coordinator.finalizeSegment(
            id: interrupted.id,
            roles: validRoles,
            projectStartMs: projectStartMs,
            durationMs: durationMs,
            now: now
        )
        return try await coordinator.snapshot()
    }

    func resolvedProjectRanges(
        for segments: [CaptureRecoverySegment],
        document: RecorderProjectDocument,
        mediaRoot: URL
    ) async throws -> [UUID: MillisecondRange] {
        var result: [UUID: MillisecondRange] = [:]
        var nextProjectStartMs: Int64 = 0
        for segment in segments {
            let range: MillisecondRange
            if let startMs = segment.projectStartMs, let durationMs = segment.durationMs {
                let (endMs, overflow) = startMs.addingReportingOverflow(durationMs)
                guard !overflow, startMs >= nextProjectStartMs else {
                    throw RecorderCaptureRecoveryServiceError.invalidRecoveryTimeline
                }
                range = try MillisecondRange(startMs: startMs, endMs: endMs)
            } else {
                let screenReferenceID = Self.referenceID(for: .screenVideo, segment: segment)
                let durationMs: Int64
                if let existing = document.manifest.media.first(where: {
                    $0.sourceReferenceID == screenReferenceID
                }) {
                    durationMs = existing.durationMs
                } else {
                    guard let artifact = segment.artifacts.first(where: { $0.role == .screenVideo }) else {
                        throw RecorderCaptureRecoveryServiceError.invalidRecoveryArtifact
                    }
                    durationMs = try await mediaDurationMs(
                        at: artifactURL(artifact, below: mediaRoot)
                    )
                }
                let (endMs, overflow) = nextProjectStartMs.addingReportingOverflow(durationMs)
                guard !overflow else {
                    throw RecorderCaptureRecoveryServiceError.invalidRecoveryTimeline
                }
                range = try MillisecondRange(startMs: nextProjectStartMs, endMs: endMs)
            }
            result[segment.timelineSegmentID] = range
            nextProjectStartMs = range.endMs
        }
        return result
    }

}
