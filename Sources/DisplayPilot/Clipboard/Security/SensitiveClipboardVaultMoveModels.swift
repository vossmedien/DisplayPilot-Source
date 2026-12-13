import Foundation

/// One record a move wants to store. Collected before anything is written.
struct SensitiveClipboardVaultMoveDraft: Sendable, Equatable {
    var text: String
    var title: String
    var sourceExtensionID: String
    var sourceWebURL: String?
}

/// Capacity report for a planned protected move. The vault never evicts
/// existing records for a move, so the caller checks this first.
struct SensitiveClipboardVaultMoveCapacity: Equatable, Sendable {
    let freeSlots: Int
    let freeBytes: Int
    let newRecordCount: Int
    let requiredBytes: Int

    static let unlimited = SensitiveClipboardVaultMoveCapacity(
        freeSlots: .max,
        freeBytes: .max,
        newRecordCount: 0,
        requiredBytes: 0
    )

    var fits: Bool { newRecordCount <= freeSlots && requiredBytes <= freeBytes }
}
