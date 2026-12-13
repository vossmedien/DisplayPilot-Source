import AppKit
import Foundation

@MainActor
final class NativeClipboardPasteboardReader: ClipboardPasteboardReading {
    private let pasteboard: NSPasteboard
    private let now: @Sendable () -> Date
    private let maximumItemCount: Int
    private let maximumRepresentationsPerItem: Int
    private let maximumRepresentationBytes: Int
    private let maximumSnapshotBytes: Int

    init(
        pasteboard: NSPasteboard = .general,
        maximumItemCount: Int = 64,
        maximumRepresentationsPerItem: Int = 24,
        maximumRepresentationBytes: Int = 250 * 1_024 * 1_024,
        maximumSnapshotBytes: Int = 512 * 1_024 * 1_024,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.pasteboard = pasteboard
        self.maximumItemCount = max(maximumItemCount, 1)
        self.maximumRepresentationsPerItem = max(maximumRepresentationsPerItem, 1)
        self.maximumRepresentationBytes = max(maximumRepresentationBytes, 1_024)
        self.maximumSnapshotBytes = max(maximumSnapshotBytes, self.maximumRepresentationBytes)
        self.now = now
    }

    func changeCount() async -> Int {
        pasteboard.changeCount
    }

    func snapshot() async throws -> ClipboardPasteboardSnapshot {
        let observedAt = now()
        let changeCount = pasteboard.changeCount
        let items = Array((pasteboard.pasteboardItems ?? []).prefix(maximumItemCount))
        let allTypes = Set(items.flatMap { $0.types.map(\.rawValue) })
        var representations: [ClipboardRepresentation] = []
        var capturedBytes = 0

        for (itemIndex, item) in items.enumerated() {
            let supportedTypes = item.types.compactMap { type -> (NSPasteboard.PasteboardType, ClipboardRepresentationKind)? in
                ClipboardPasteboardTypes.representationKind(for: type).map { (type, $0) }
            }
            var itemKeys: Set<RepresentationKey> = []
            var representationIndex = 0
            var capturedPlainText = false
            for pair in supportedTypes {
                guard representationIndex < maximumRepresentationsPerItem else { break }
                if pair.1 == .plainText, capturedPlainText { continue }
                guard let data = representationData(item: item, type: pair.0, kind: pair.1) else { continue }
                guard data.count <= maximumRepresentationBytes,
                      capturedBytes <= maximumSnapshotBytes - data.count else { continue }
                let typeIdentifier = ClipboardPasteboardTypes.canonicalTypeIdentifier(for: pair.0, kind: pair.1)
                guard itemKeys.insert(RepresentationKey(
                    typeIdentifier: typeIdentifier,
                    kind: pair.1,
                    data: data
                )).inserted else { continue }
                representations.append(ClipboardRepresentation(
                    pasteboardItemIndex: itemIndex,
                    representationIndex: representationIndex,
                    typeIdentifier: typeIdentifier,
                    kind: pair.1,
                    data: data
                ))
                capturedBytes += data.count
                representationIndex += 1
                if pair.1 == .plainText { capturedPlainText = true }
            }
        }

        let firstItem = items.first
        return ClipboardPasteboardSnapshot(
            changeCount: changeCount,
            representations: representations,
            pasteboardTypes: allTypes,
            declaredSourceBundleIdentifier: sanitizedBundleIdentifier(
                firstItem?.string(forType: ClipboardPasteboardTypes.source)
            ),
            selfWriteToken: sanitizedSelfWriteToken(
                firstItem?.string(forType: ClipboardPasteboardTypes.selfWrite)
            ),
            observedAt: observedAt
        )
    }

    private func representationData(
        item: NSPasteboardItem,
        type: NSPasteboard.PasteboardType,
        kind: ClipboardRepresentationKind
    ) -> Data? {
        if ClipboardPasteboardTypes.isStringBacked(kind), let value = item.string(forType: type) {
            return Data(value.utf8)
        }
        guard let data = item.data(forType: type) else { return nil }
        if kind == .plainText,
           type.rawValue == "public.utf16-external-plain-text",
           let value = String(data: data, encoding: .utf16) {
            return Data(value.utf8)
        }
        return data
    }

    private func sanitizedBundleIdentifier(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        guard !trimmed.isEmpty, trimmed.count <= 255,
              trimmed.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return trimmed
    }

    private func sanitizedSelfWriteToken(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, trimmed.count <= 128 else { return nil }
        return trimmed
    }
}

private struct RepresentationKey: Hashable {
    var typeIdentifier: String
    var kind: ClipboardRepresentationKind
    var data: Data
}
