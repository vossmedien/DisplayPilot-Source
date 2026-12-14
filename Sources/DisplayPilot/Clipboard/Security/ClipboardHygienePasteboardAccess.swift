import AppKit
import Combine
import CryptoKit
import Foundation

struct ClipboardHygienePasteboardIdentity: Equatable, Sendable {
    var changeCount: Int
    var digest: String
}

struct ClipboardHygienePasteboardSnapshot: Equatable, Sendable {
    var identity: ClipboardHygienePasteboardIdentity
    var text: String?
    var containsItems: Bool
}

@MainActor
protocol ClipboardHygienePasteboardAccess: AnyObject {
    func snapshot() -> ClipboardHygienePasteboardSnapshot
    @discardableResult
    func clear(ifMatches identity: ClipboardHygienePasteboardIdentity) -> Bool
    func replaceText(
        _ text: String,
        ifMatches identity: ClipboardHygienePasteboardIdentity
    ) -> ClipboardHygienePasteboardSnapshot?
}

@MainActor
final class NativeClipboardHygienePasteboardAccess: ClipboardHygienePasteboardAccess {
    private static let maximumDigestedTextBytes = 128 * 1_024
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    func snapshot() -> ClipboardHygienePasteboardSnapshot {
        let items = pasteboard.pasteboardItems ?? []
        let text = items.lazy.compactMap { $0.string(forType: .string) }.first
        var identityData = Data()
        for item in items {
            for type in item.types.map(\.rawValue).sorted() {
                identityData.append(contentsOf: type.utf8)
                identityData.append(0)
            }
            identityData.append(255)
        }
        if let text {
            identityData.append(contentsOf: Data(text.utf8).prefix(Self.maximumDigestedTextBytes))
        }
        let digest = SHA256.hash(data: identityData).map { String(format: "%02x", $0) }.joined()
        return ClipboardHygienePasteboardSnapshot(
            identity: .init(changeCount: pasteboard.changeCount, digest: digest),
            text: text,
            containsItems: !items.isEmpty
        )
    }

    func clear(ifMatches identity: ClipboardHygienePasteboardIdentity) -> Bool {
        guard snapshot().identity == identity else { return false }
        pasteboard.clearContents()
        return true
    }

    func replaceText(
        _ text: String,
        ifMatches identity: ClipboardHygienePasteboardIdentity
    ) -> ClipboardHygienePasteboardSnapshot? {
        guard snapshot().identity == identity else { return nil }
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString(UUID().uuidString, forType: ClipboardPasteboardTypes.selfWrite)
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else { return nil }
        return snapshot()
    }
}

