@preconcurrency import AVFoundation
import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore

extension RecorderCaptureRecoveryService {
    func cursorEvents(
        from segments: [CaptureRecoverySegment],
        mediaRoot: URL
    ) throws -> [CursorEvent] {
        let decoder = JSONDecoder()
        var events: [CursorEvent] = []
        for segment in segments {
            guard let artifact = segment.artifacts.first(where: { $0.role == .cursorEvents }) else {
                continue
            }
            let data = try Data(
                contentsOf: artifactURL(artifact, below: mediaRoot),
                options: .mappedIfSafe
            )
            for line in data.split(separator: 0x0A) where !line.isEmpty {
                events.append(try decoder.decode(CursorEvent.self, from: Data(line)))
            }
        }
        return events
    }

    func cursorEvents(at url: URL) throws -> [CursorEvent] {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let decoder = JSONDecoder()
        return try data.split(separator: 0x0A).filter { !$0.isEmpty }.map {
            try decoder.decode(CursorEvent.self, from: Data($0))
        }
    }

    func mediaContainsTrack(at url: URL, mediaType: AVMediaType) async -> Bool {
        guard let tracks = try? await AVURLAsset(url: url).loadTracks(withMediaType: mediaType) else {
            return false
        }
        return !tracks.isEmpty
    }

    func mediaDurationMs(at url: URL) async throws -> Int64 {
        let duration = try await AVURLAsset(url: url).load(.duration)
        guard duration.isValid, duration.isNumeric, !duration.isIndefinite, duration > .zero else {
            throw RecorderCaptureRecoveryServiceError.invalidRecoveryArtifact
        }
        let milliseconds = CMTimeConvertScale(
            duration,
            timescale: 1_000,
            method: .roundHalfAwayFromZero
        ).value
        guard milliseconds > 0 else {
            throw RecorderCaptureRecoveryServiceError.invalidRecoveryArtifact
        }
        return milliseconds
    }

    func artifactURL(
        _ artifact: CaptureRecoveryArtifact,
        below mediaRoot: URL
    ) throws -> URL {
        try PackagePathPolicy.resolvedURL(for: artifact.relativePath, below: mediaRoot)
    }

    func regularFileSize(_ url: URL, below root: URL) throws -> Int64 {
        guard try hasSafeDirectoryChain(
            from: url.deletingLastPathComponent(),
            through: root
        ), try isSafeRegularFile(url) else {
            throw RecorderCaptureRecoveryServiceError.invalidRecoveryArtifact
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let size = (attributes[.size] as? NSNumber)?.int64Value, size > 0 else {
            throw RecorderCaptureRecoveryServiceError.invalidRecoveryArtifact
        }
        return size
    }

    func isSafeDirectory(_ url: URL) throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    func isSafeRegularFile(_ url: URL) throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    func hasSafeDirectoryChain(from directory: URL, through root: URL) throws -> Bool {
        let standardizedRoot = root.standardizedFileURL
        var current = directory.standardizedFileURL
        guard current == standardizedRoot || current.path.hasPrefix(standardizedRoot.path + "/") else {
            return false
        }
        while true {
            guard try isSafeDirectory(current) else { return false }
            if current == standardizedRoot { return true }
            let parent = current.deletingLastPathComponent().standardizedFileURL
            guard parent != current else { return false }
            current = parent
        }
    }

    static func referenceID(
        for role: CaptureArtifactRole,
        segment: CaptureRecoverySegment
    ) -> String {
        "\(segment.timelineSegmentID.uuidString.lowercased()):\(role.rawValue)"
    }
}
