import AppKit
import Foundation

struct SmartPastePasteboardSnapshot: Sendable {
    struct Representation: Sendable {
        var typeIdentifier: String
        var data: Data
    }

    var items: [[Representation]]
    var changeCount: Int
}

struct SmartPastePasteboardRestoreLease: Sendable {
    let id: UUID
    let ownerToken: String
    let snapshot: SmartPastePasteboardSnapshot
    let expectedChangeCount: Int
}

@MainActor
final class SmartPastePasteboardTransaction {
    private let pasteboard: NSPasteboard
    private let publishTemporaryItems: ([any NSPasteboardWriting]) -> Bool

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
        publishTemporaryItems = { pasteboard.writeObjects($0) }
    }

    init(
        pasteboard: NSPasteboard,
        publishTemporaryItems: @escaping ([any NSPasteboardWriting]) -> Bool
    ) {
        self.pasteboard = pasteboard
        self.publishTemporaryItems = publishTemporaryItems
    }

    func snapshot(maximumBytes: Int = 512 * 1_024 * 1_024) throws -> SmartPastePasteboardSnapshot {
        var usedBytes = 0
        var items: [[SmartPastePasteboardSnapshot.Representation]] = []
        for item in pasteboard.pasteboardItems ?? [] {
            var representations: [SmartPastePasteboardSnapshot.Representation] = []
            for type in item.types {
                guard let data = item.data(forType: type) else { continue }
                guard data.count <= maximumBytes - usedBytes else { throw SmartPasteError.inputTooLarge }
                representations.append(.init(typeIdentifier: type.rawValue, data: data))
                usedBytes += data.count
            }
            if !representations.isEmpty { items.append(representations) }
        }
        return SmartPastePasteboardSnapshot(items: items, changeCount: pasteboard.changeCount)
    }

    func sourceItems(maximumBytes: Int) throws -> (items: [ClipboardItem], sourceText: String, sourceFormat: String) {
        let pasteboardItems = pasteboard.pasteboardItems ?? []
        var result: [ClipboardItem] = []
        var texts: [String] = []
        var totalBytes = 0
        var sawRichText = false

        for pasteboardItem in pasteboardItems.prefix(100) {
            let text = extractText(from: pasteboardItem)
            guard let text, !text.isEmpty else { continue }
            totalBytes += text.utf8.count
            guard totalBytes <= maximumBytes else { throw SmartPasteError.inputTooLarge }
            sawRichText = sawRichText || pasteboardItem.types.contains(.rtf) || pasteboardItem.types.contains(.html)
            texts.append(text)
            result.append(makeItem(text: text))
        }
        guard !result.isEmpty else { throw SmartPasteError.noText }
        return (result, texts.joined(separator: "\n"), sawRichText ? "Rich Text" : "Plain Text")
    }

    /// Publishes the transformed value and returns its restore lease without an
    /// actor suspension. The caller can therefore register the lease in the same
    /// main-actor turn before lock, feature or task cancellation can run.
    func beginTemporaryWrite(
        _ text: String,
        asTabularText: Bool = false,
        keeping markers: [SmartPastePasteboardSnapshot.Representation] = [],
        restoring snapshot: SmartPastePasteboardSnapshot
    ) throws -> SmartPastePasteboardRestoreLease {
        guard pasteboard.changeCount == snapshot.changeCount else {
            throw SmartPasteError.pasteboardWriteFailed
        }
        let leaseID = UUID()
        let ownerToken = "smart-paste:\(leaseID.uuidString)"
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if asTabularText { item.setString(text, forType: .tabularText) }
        for marker in markers {
            item.setData(marker.data, forType: .init(marker.typeIdentifier))
        }
        item.setString(ownerToken, forType: ClipboardPasteboardTypes.selfWrite)

        pasteboard.clearContents()
        let clearedChangeCount = pasteboard.changeCount
        guard publishTemporaryItems([item]) else {
            restoreAfterFailedPublication(
                snapshot,
                ownerToken: ownerToken,
                clearedChangeCount: clearedChangeCount
            )
            throw SmartPasteError.pasteboardWriteFailed
        }
        let lease = SmartPastePasteboardRestoreLease(
            id: leaseID,
            ownerToken: ownerToken,
            snapshot: snapshot,
            expectedChangeCount: pasteboard.changeCount
        )
        guard owns(lease) else {
            restoreAfterFailedPublication(
                snapshot,
                ownerToken: ownerToken,
                clearedChangeCount: clearedChangeCount
            )
            throw SmartPasteError.pasteboardWriteFailed
        }
        return lease
    }

    /// Replaces the current text only when the caller still owns the exact
    /// pasteboard generation it inspected. The check and publication run on
    /// the main actor without an asynchronous persistence gap, so a newer user
    /// copy cannot be overwritten by a delayed Clean URL action.
    /// `original` names the value being replaced. When the pasteboard holds it,
    /// its other representations and markers are kept.
    func replaceText(
        _ text: String,
        replacing original: String? = nil,
        ifCurrentChangeCount expected: Int
    ) -> Int? {
        guard pasteboard.changeCount == expected else { return nil }
        let preserved = original.flatMap {
            ClipboardURLPasteboardRewrite.items(on: pasteboard, replacing: $0, with: text)
        }
        let plain = NSPasteboardItem()
        plain.setString(text, forType: .string)
        let items = preserved ?? [plain]
        items.first?.setString(UUID().uuidString, forType: ClipboardPasteboardTypes.selfWrite)
        pasteboard.clearContents()
        guard pasteboard.writeObjects(items) else { return nil }
        return pasteboard.changeCount
    }

    @discardableResult
    func restore(_ snapshot: SmartPastePasteboardSnapshot, ifCurrentChangeCount expected: Int? = nil) -> Bool {
        if let expected, pasteboard.changeCount != expected { return false }
        let items = snapshot.items.map { source -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for representation in source {
                item.setData(representation.data, forType: .init(representation.typeIdentifier))
            }
            return item
        }
        // A restore is an internal pasteboard transaction, just like the temporary
        // transformed value. Mark it before publishing so the polling capture pipeline
        // cannot mistake the restored external snapshot for a fresh user copy.
        // The marker is additive; every original representation remains byte-for-byte.
        items.first?.setString(UUID().uuidString, forType: ClipboardPasteboardTypes.selfWrite)
        pasteboard.clearContents()
        return items.isEmpty || pasteboard.writeObjects(items)
    }

    @discardableResult
    func restore(_ lease: SmartPastePasteboardRestoreLease) -> Bool {
        guard owns(lease) else { return false }
        return restore(lease.snapshot, ifCurrentChangeCount: lease.expectedChangeCount)
    }

    private func owns(_ lease: SmartPastePasteboardRestoreLease) -> Bool {
        pasteboard.changeCount == lease.expectedChangeCount
            && pasteboard.string(forType: ClipboardPasteboardTypes.selfWrite) == lease.ownerToken
    }

    private func restoreAfterFailedPublication(
        _ snapshot: SmartPastePasteboardSnapshot,
        ownerToken: String,
        clearedChangeCount: Int
    ) {
        let currentChangeCount = pasteboard.changeCount
        let stillOwnsPasteboard = currentChangeCount == clearedChangeCount
            || pasteboard.string(forType: ClipboardPasteboardTypes.selfWrite) == ownerToken
        guard stillOwnsPasteboard else { return }
        _ = restore(snapshot, ifCurrentChangeCount: currentChangeCount)
    }

    private func extractText(from item: NSPasteboardItem) -> String? {
        if let text = item.string(forType: .string) { return text }
        if let data = item.data(forType: .rtf),
           let value = try? NSAttributedString(data: data, options: [:], documentAttributes: nil) {
            return value.string
        }
        if let data = item.data(forType: .html),
           let value = ClipboardHTMLText.plainText(from: data),
           !value.isEmpty {
            // No document parser: pasteboard HTML is untrusted input and the
            // importer can resolve external references while parsing.
            return value
        }
        return nil
    }

    private func makeItem(text: String) -> ClipboardItem {
        let now = Date()
        return ClipboardItem(
            kind: .text,
            representations: [.init(
                typeIdentifier: "public.utf8-plain-text",
                kind: .plainText,
                data: Data(text.utf8)
            )],
            source: .init(
                bundleIdentifier: nil,
                applicationName: nil,
                deviceIdentifier: "local",
                workspaceIdentifier: nil,
                projectIdentifier: nil,
                confidence: .inferred
            ),
            occurredAt: now,
            observedAt: now,
            sequence: 0,
            title: String(text.prefix(160)),
            classifications: [.text]
        )
    }
}
