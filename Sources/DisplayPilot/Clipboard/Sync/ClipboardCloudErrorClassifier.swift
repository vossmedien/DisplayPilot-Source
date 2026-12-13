import CloudKit
import Foundation

enum ClipboardCloudErrorClassifier {
    static func classify(_ error: Error) -> ClipboardCloudSyncError {
        if let syncError = error as? ClipboardCloudSyncError { return syncError }
        guard let cloudError = error as? CKError else {
            let nsError = error as NSError
            return .unknown(code: nsError.code)
        }
        switch cloudError.code {
        case .notAuthenticated, .accountTemporarilyUnavailable:
            return .accountUnavailable
        case .missingEntitlement, .badContainer:
            return .missingEntitlement
        case .networkUnavailable, .networkFailure:
            return .networkUnavailable
        case .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return .serviceUnavailable(retryAfter: cloudError.retryAfterSeconds)
        case .quotaExceeded:
            return .quotaExceeded
        case .permissionFailure:
            return .permissionDenied
        case .partialFailure:
            return .partialFailure
        case .serverRecordChanged:
            return .serverRecordChanged
        case .zoneNotFound, .userDeletedZone:
            return .zoneUnavailable
        case .serverRejectedRequest, .invalidArguments:
            return .invalidRecord
        default:
            return .unknown(code: cloudError.errorCode)
        }
    }
}
