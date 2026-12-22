import Foundation

/// Some uploads were saved before the operation failed. The saved ones still have
/// to be acknowledged, or the same head of the queue is sent again and again.
struct ClipboardSyncPartialPushError: LocalizedError, Equatable {
    var results: [ClipboardSyncPushResult]
    var cause: ClipboardCloudSyncError

    var errorDescription: String? { cause.errorDescription }
}
