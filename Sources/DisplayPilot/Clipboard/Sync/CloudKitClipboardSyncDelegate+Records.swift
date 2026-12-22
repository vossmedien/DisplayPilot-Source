import CloudKit
import Foundation
import OSLog

extension CloudKitClipboardSyncDelegate {
    static func conflictingServerRecord(from error: Error, matching recordID: CKRecord.ID) -> CKRecord? {
        let source = error as NSError
        guard source.domain == CKErrorDomain,
              source.code == CKError.serverRecordChanged.rawValue,
              let record = source.userInfo[CKRecordChangedErrorServerRecordKey] as? CKRecord,
              record.recordID == recordID,
              record.recordType == CloudKitClipboardRecordCodec.recordType else { return nil }
        return record
    }

    static func reportUndecodable(count: Int) {
        guard count > 0 else { return }
        DisplayPilotLog.clipboard.error(
            "Clipboard sync skipped undecodable cloud records: count \(count, privacy: .public)"
        )
    }
}
