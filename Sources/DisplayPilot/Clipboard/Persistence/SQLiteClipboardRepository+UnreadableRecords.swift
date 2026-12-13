import Foundation

extension SQLiteClipboardRepository {
    /// Whether a read failure belongs to one stored record rather than to the
    /// repository: a payload sealed with another Mac's key (history copied
    /// between Macs), a damaged envelope, an undecodable plist or a lost blob.
    /// Such a record is skipped by list reads and the reindex pass so it cannot
    /// lock history, shelf, collections or sync. Database, keychain and
    /// cancellation failures are repository-wide and still propagate, so a
    /// transient fault is never mistaken for an empty result.
    static func isUnreadableRecordError(_ error: Error) -> Bool {
        switch error {
        case is CancellationError, is ClipboardKeyStoreError:
            return false
        case let error as ClipboardDatabaseError:
            return error == .corrupt
        default:
            return true
        }
    }

    /// Decodes one row, or returns nil when only that record is unreadable.
    func decodeIfReadable(row: StoredClipboardRow) async throws -> ClipboardItem? {
        do {
            return try await decode(row: row)
        } catch where Self.isUnreadableRecordError(error) {
            return nil
        }
    }
}
