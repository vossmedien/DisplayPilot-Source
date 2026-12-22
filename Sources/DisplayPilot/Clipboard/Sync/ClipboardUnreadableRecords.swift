import Foundation
import OSLog

/// Counts the records of one pull that can never be read. Everything else, such
/// as cancellation or a full disk, is rethrown so the batch is fetched again.
struct ClipboardUnreadableRecords {
    private var decryptedCount = 0
    private var undecryptable: Error?
    private var skippedByKind: [ClipboardSyncEntityKind: Int] = [:]

    mutating func noteDecrypted() { decryptedCount += 1 }

    mutating func skip(_ record: ClipboardEncryptedSyncRecord, after error: Error, decrypted: Bool) throws {
        guard Self.isPermanent(error) else { throw error }
        if !decrypted { undecryptable = undecryptable ?? error }
        skippedByKind[record.entityKind, default: 0] += 1
    }

    /// Not one decryptable record means a missing or wrong key, not damaged records.
    func finish() throws {
        if decryptedCount == 0, let undecryptable { throw undecryptable }
        for (kind, count) in skippedByKind {
            DisplayPilotLog.clipboard.error(
                "Clipboard sync skipped unreadable records: type \(kind.rawValue, privacy: .public), count \(count, privacy: .public)"
            )
        }
    }

    private static func isPermanent(_ error: Error) -> Bool {
        switch error as? ClipboardSyncError {
        case .invalidPayload?, .unsupportedPayloadVersion?, .metadataMismatch?: true
        default: false
        }
    }
}
