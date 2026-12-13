import Foundation
import RecorderCore
import RecorderExport

actor RecorderExportArtifactInspector {
    func inspect(
        artifactURL: URL,
        resultURL: URL,
        videoID: UUID?,
        revision: Int?
    ) throws -> RecorderExportResultSummary {
        try Task.checkCancellation()
        let values = try artifactURL.resourceValues(forKeys: [
            .fileSizeKey,
            .isRegularFileKey,
            .isSymbolicLinkKey
        ])
        guard values.isRegularFile == true,
              values.isSymbolicLink != true,
              let fileSize = values.fileSize,
              fileSize > 0
        else {
            throw RecorderExportAdapterError.exportFailed
        }
        let digest = try FileSHA256.hexadecimalDigest(of: artifactURL) {
            try Task.checkCancellation()
        }
        try Task.checkCancellation()
        return RecorderExportResultSummary(
            outputURL: resultURL,
            byteCount: Int64(fileSize),
            sha256: digest,
            videoID: videoID,
            revision: revision
        )
    }
}

extension RecorderExportResultSummary {
    var recoveryArtifact: ExportRecoveryArtifact {
        ExportRecoveryArtifact(
            byteCount: byteCount,
            sha256: sha256,
            videoID: videoID,
            revision: revision
        )
    }
}

@MainActor
extension RecorderExportStore {
    func complete(_ summary: RecorderExportResultSummary) {
        result = summary
        resultActionError = nil
        progressFraction = 1
        phase = .completed
    }

    static func thumbnailTimestamps(durationMs: Int64) -> [Int64] {
        guard durationMs > 0 else { return [0] }
        return Array(Set([
            Int64.zero,
            max(durationMs / 2, 0),
            max(durationMs - 1, 0)
        ])).sorted()
    }

    static func safeSuggestedName(_ value: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\")
        let cleaned = value.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "DisplayPilot-Video" : String(cleaned.prefix(120))
    }
}
