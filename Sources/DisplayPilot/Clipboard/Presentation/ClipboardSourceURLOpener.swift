import AppKit

@MainActor
enum ClipboardSourceURLOpener {
    @discardableResult
    static func open(_ value: String?) -> Bool {
        guard let url = ClipboardSourceURL.url(value) else { return false }
        return NSWorkspace.shared.open(url)
    }
}

@MainActor
extension ClipboardShelfStore {
    func openSourceWebsite(itemID: String) {
        guard !isSessionSecuritySuspended, isPresented else { return }
        let sourceURL: String?
        if ClipboardShelfEntryIdentifier.isProtected(itemID) {
            guard isProtectedVaultUnlocked else { return }
            sourceURL = protectedRecordsByCellID[itemID]?.sourceWebURL
        } else {
            sourceURL = rawItemsByID[itemID]?.source.webURL
        }
        if !ClipboardSourceURLOpener.open(sourceURL) { showNotice(.actionFailed) }
    }
}

@MainActor
extension ClipboardLibraryStore {
    func openSourceWebsite(itemID: String) {
        guard !isSessionSecuritySuspended, let item = rawItemsByID[itemID] else { return }
        ClipboardSourceURLOpener.open(item.source.webURL)
    }
}

@MainActor
extension SensitiveClipboardVaultStore {
    func openSourceWebsite(recordID: String) {
        guard isUnlocked, !isWorking, let record = records.first(where: { $0.id == recordID }) else { return }
        ClipboardSourceURLOpener.open(record.sourceWebURL)
    }
}
