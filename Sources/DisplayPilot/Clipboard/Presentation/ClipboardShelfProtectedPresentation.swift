import Foundation

extension ClipboardShelfPresentationBuilder {
    func makeItem(from record: SensitiveClipboardVaultRecord) -> ClipboardShelfPresentationItem {
        ClipboardShelfPresentationItem(
            id: ClipboardShelfEntryIdentifier.protected(record.id),
            kind: .text,
            title: record.displayName,
            hasCustomName: record.customName?.value != nil,
            previewText: String(
                record.text
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .prefix(500)
            ),
            sourceBundleIdentifier: record.sourceExtensionID,
            sourceApplicationName: record.title,
            sourceWebURL: ClipboardSourceURL.sanitized(record.sourceWebURL),
            sourceConfidence: .exact,
            copiedAt: record.createdAt,
            copyCount: 1,
            isPinned: false,
            isProtected: true
        )
    }
}
