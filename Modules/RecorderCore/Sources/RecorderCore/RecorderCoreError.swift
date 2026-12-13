import Foundation

public enum RecorderCoreError: Error, Equatable, Sendable {
    case invalidTimeRange(startMs: Int64, endMs: Int64)
    case invalidProjectPath(String)
    case unsupportedSchemaVersion(Int)
    case duplicateIdentifier(String)
    case overlappingClips(trackID: UUID)
    case invalidLinkedGroup(UUID)
    case invalidEdit(String)
    case missingRequiredFile(String)
    case unsafePackagePath(String)
    case unexpectedPackageFile(String)
    case checksumMismatch(String)
    case invalidManifestReference(String)
}
