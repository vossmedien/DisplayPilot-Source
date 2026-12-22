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
    private var settings: ClipboardSettings
    private let skipsSelfWrites: Bool

    init(
        pasteboard: NSPasteboard = .general,
        maximumItemCount: Int = 64,
        maximumRepresentationsPerItem: Int = 24,
        maximumRepresentationBytes: Int = 250 * 1_024 * 1_024,
        maximumSnapshotBytes: Int = 512 * 1_024 * 1_024,
        skipsSelfWrites: Bool = false,
        settings: ClipboardSettings = ClipboardSettings(
            isEnabled: true,
            hasAcceptedPrivacyDisclosure: true
        ),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.pasteboard = pasteboard
        self.skipsSelfWrites = skipsSelfWrites
        self.maximumItemCount = max(maximumItemCount, 1)
        self.maximumRepresentationsPerItem = max(maximumRepresentationsPerItem, 1)
        self.maximumRepresentationBytes = max(maximumRepresentationBytes, 1_024)
        self.maximumSnapshotBytes = max(maximumSnapshotBytes, self.maximumRepresentationBytes)
        self.settings = settings.normalized()
        self.now = now
    }

    func update(settings: ClipboardSettings) {
        self.settings = settings.normalized()
    }

    func changeCount() async -> Int {
        pasteboard.changeCount
    }

    func snapshot() async throws -> ClipboardPasteboardSnapshot {
        let observedAt = now()
        let changeCount = pasteboard.changeCount
        let pasteboardItems = pasteboard.pasteboardItems ?? []
        // Inspect type metadata for the complete pasteboard before limiting
        // payload reads. A protection marker on a later item must protect the
        // entire copy, even though only a bounded number of items is retained.
        let allTypes = Set(pasteboardItems.flatMap { $0.types.map(\.rawValue) })
        let items = Array(pasteboardItems.prefix(maximumItemCount))
        let firstItem = items.first
        let sourceBundleIdentifier = sanitizedBundleIdentifier(
            firstItem?.string(forType: ClipboardPasteboardTypes.source)
        )
        let selfWriteToken = sanitizedSelfWriteToken(
            firstItem?.string(forType: ClipboardPasteboardTypes.selfWrite)
        )
        let currentSettings = settings
        if shouldSkipPayloadCapture(
            settings: currentSettings,
            sourceBundleIdentifier: sourceBundleIdentifier,
            pasteboardTypes: allTypes,
            observedAt: observedAt,
            selfWriteToken: selfWriteToken
        ) {
            return ClipboardPasteboardSnapshot(
                changeCount: changeCount,
                representations: [],
                pasteboardTypes: allTypes,
                declaredSourceBundleIdentifier: sourceBundleIdentifier,
                selfWriteToken: selfWriteToken,
                observedAt: observedAt
            )
        }
        var representations: [ClipboardRepresentation] = []
        var capturedBytes = 0
        let configuredItemLimit = min(
            Int64(max(currentSettings.maximumTextBytes, currentSettings.maximumImageBytes)),
            currentSettings.maximumStorageBytes
        )
        let snapshotLimit = min(maximumSnapshotBytes, Int(configuredItemLimit))

        for (itemIndex, item) in items.enumerated() {
            let supportedTypes = item.types.compactMap { type -> (NSPasteboard.PasteboardType, ClipboardRepresentationKind)? in
                ClipboardPasteboardTypes.representationKind(for: type).map { (type, $0) }
            }
            var itemKeys: Set<RepresentationKey> = []
            var representationIndex = 0
            var capturedPlainText = false
            let skipsTIFF = hasPreferableCompressedImage(
                item: item, settings: currentSettings, remainingBytes: snapshotLimit - capturedBytes
            )
            for pair in supportedTypes {
                if skipsTIFF, pair.0 == .tiff { continue }
                guard representationIndex < maximumRepresentationsPerItem else { break }
                if pair.1 == .plainText, capturedPlainText { continue }
                guard let data = representationData(item: item, type: pair.0, kind: pair.1) else { continue }
                let typeIdentifier = ClipboardPasteboardTypes.canonicalTypeIdentifier(for: pair.0, kind: pair.1)
                guard itemKeys.insert(RepresentationKey(
                    typeIdentifier: typeIdentifier,
                    kind: pair.1,
                    data: data
                )).inserted else { continue }
                // The downstream filter rejects oversized copies as a unit.
                // Never turn an over-budget copy into an apparently safe subset.
                guard data.count <= payloadLimit(for: pair.1, settings: currentSettings),
                      capturedBytes <= snapshotLimit - data.count else {
                    return ClipboardPasteboardSnapshot(
                        changeCount: changeCount, representations: [], pasteboardTypes: allTypes,
                        declaredSourceBundleIdentifier: sourceBundleIdentifier,
                        selfWriteToken: selfWriteToken, observedAt: observedAt
                    )
                }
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

        return ClipboardPasteboardSnapshot(
            changeCount: changeCount,
            representations: representations,
            pasteboardTypes: allTypes,
            declaredSourceBundleIdentifier: sourceBundleIdentifier,
            selfWriteToken: selfWriteToken,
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

    /// Apps publish an uncompressed TIFF next to the same picture as PNG or JPEG.
    /// The TIFF must not get the whole copy rejected when the other one fits.
    private func hasPreferableCompressedImage(
        item: NSPasteboardItem,
        settings: ClipboardSettings,
        remainingBytes: Int
    ) -> Bool {
        guard item.types.contains(.tiff) else { return false }
        let compressedTypes = ["public.png", "public.jpeg", "public.heic", "public.heif"]
        guard let type = item.types.first(where: { compressedTypes.contains($0.rawValue) }),
              let compressed = item.data(forType: type)
        else { return false }
        let limit = payloadLimit(for: .image, settings: settings)
        guard compressed.count <= limit, compressed.count <= remainingBytes,
              let tiff = item.data(forType: .tiff)
        else { return false }
        return tiff.count > limit || tiff.count > remainingBytes - compressed.count
    }

    private func shouldSkipPayloadCapture(
        settings: ClipboardSettings,
        sourceBundleIdentifier: String?,
        pasteboardTypes: Set<String>,
        observedAt: Date,
        selfWriteToken: String?
    ) -> Bool {
        guard settings.canCapture(at: observedAt), !skipsSelfWrites || selfWriteToken == nil else { return true }
        guard !settings.isApplicationExcluded(sourceBundleIdentifier),
              settings.appRule(for: sourceBundleIdentifier)?.capturesHistory != false
        else { return true }
        guard pasteboardTypes.isDisjoint(with: ClipboardPasteboardTypes.passwordManagerTypes),
              pasteboardTypes.isDisjoint(with: Set(settings.excludedPasteboardTypes))
        else { return true }
        // The vault may still accept positively identified secrets with
        // transient or concealed markers. Defer those to the privacy filter.
        guard !settings.storesDetectedSecretsInProtectedVault else { return false }
        if pasteboardTypes.contains(ClipboardPasteboardTypes.concealed) { return true }
        return settings.ignoresTransientContent && !pasteboardTypes.isDisjoint(with: Set([
            ClipboardPasteboardTypes.transient,
            ClipboardPasteboardTypes.autoGenerated
        ]))
    }

    private func payloadLimit(
        for kind: ClipboardRepresentationKind,
        settings: ClipboardSettings
    ) -> Int {
        let configuredLimit: Int
        switch kind {
        case .image, .pdf:
            configuredLimit = settings.maximumImageBytes
        default:
            configuredLimit = settings.maximumTextBytes
        }
        return min(maximumRepresentationBytes, configuredLimit)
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
