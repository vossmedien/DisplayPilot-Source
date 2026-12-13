import Foundation
import UniformTypeIdentifiers

struct ClipboardShelfPresentationBuilder: Sendable {
    private let textDecoder = ClipboardRepresentationTextDecoder()
    private let previewResolver = ClipboardShelfSemanticPreviewResolver()
    private let colorResolver = ClipboardColorPayloadResolver()
    private let metricsResolver = ClipboardContentMetricsResolver()
    private let visualPreviewResolver = ClipboardVisualPreviewSourceResolver()
    private let localDevice: LocalDeviceIdentity

    init(localDevice: LocalDeviceIdentity = .current) {
        self.localDevice = localDevice
    }

    func makeItem(
        from item: ClipboardItem,
        collectionNamesByID: [String: String] = [:]
    ) -> ClipboardShelfPresentationItem {
        let colorResolution = item.kind == .color ? colorResolver.resolve(in: item) : nil
        let rawPreviewText = colorResolution?.originalValue ?? preferredText(for: item)
        let visualPreviewKind = visualPreviewResolver.kind(for: item)
        let resolvedPreviewStyle = colorResolution?.payload.map { .color(hex: $0.canonicalHex) }
            ?? previewResolver.resolve(
                kind: item.kind,
                classifications: item.classifications,
                text: rawPreviewText
            )
        let previewStyle = visualPreviewKind == .video
            ? .video(name: visualPreviewResolver.firstFileURL(in: item)?.lastPathComponent ?? item.kind.localizedTitle)
            : resolvedPreviewStyle
        let previewText = formattedPreview(rawPreviewText, style: previewStyle)
        let contentMetrics = metricsResolver.resolve(
            for: item,
            fullText: rawPreviewText,
            colorResolution: colorResolution
        )
        let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let storedTitle = title.flatMap { $0.isEmpty ? nil : $0 }
        let automaticTitle = item.kind == .richText
            ? displayTitle(from: previewText, fallback: item.kind.localizedTitle)
            : storedTitle ?? item.kind.localizedTitle
        let resolvedTitle = item.customName?.value ?? automaticTitle
        return ClipboardShelfPresentationItem(
            id: item.id,
            kind: item.kind,
            title: resolvedTitle,
            hasCustomName: item.customName?.value != nil,
            previewText: previewText,
            previewStyle: previewStyle,
            colorPayload: colorResolution?.payload,
            visualPreviewKind: visualPreviewKind,
            contentMetrics: contentMetrics,
            sourceBundleIdentifier: item.source.bundleIdentifier,
            sourceApplicationName: item.source.applicationName,
            sourceWebURL: ClipboardSourceURL.sanitized(item.source.webURL),
            sourceConfidence: item.source.confidence,
            sourceDisplayName: item.source.displayName,
            sourceWorkspaceName: item.source.workspaceName,
            sourceProjectName: item.source.projectName,
            sourceDeviceName: sourceDeviceName(for: item.source),
            isFromCurrentDevice: item.source.deviceIdentifier == localDevice.identifier,
            collectionNames: collectionNames(for: item.collectionIDs, namesByID: collectionNamesByID),
            copiedAt: item.lastCopiedAt,
            copyCount: item.copyCount,
            isPinned: item.isPinned
        )
    }

    func makeItem(
        from snippet: ClipboardSnippet,
        collectionNamesByID: [String: String] = [:]
    ) -> ClipboardShelfPresentationItem {
        ClipboardShelfPresentationItem(
            id: ClipboardShelfEntryIdentifier.snippet(snippet.id),
            kind: snippet.format == .richText ? .richText : .text,
            title: snippet.name,
            previewText: boundedTextPreview(snippet.template),
            contentMetrics: metricsResolver.resolve(forSnippetText: snippet.template),
            sourceBundleIdentifier: nil,
            sourceApplicationName: nil,
            sourceConfidence: .exact,
            collectionNames: collectionNames(for: snippet.collectionIDs, namesByID: collectionNamesByID),
            copiedAt: snippet.updatedAt,
            copyCount: 1,
            isPinned: false,
            isSnippet: true
        )
    }

    private func sourceDeviceName(for source: ClipboardSource) -> String {
        if let deviceName = source.deviceName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !deviceName.isEmpty {
            return deviceName
        }
        if source.deviceIdentifier == localDevice.identifier {
            return localDevice.name
        }
        return L10n.string("clipboard.device.otherMac", "Anderer Mac")
    }

    private func collectionNames(
        for identifiers: Set<String>,
        namesByID: [String: String]
    ) -> [String] {
        identifiers.compactMap { namesByID[$0] }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func preferredText(for item: ClipboardItem) -> String {
        let preferredKinds: [ClipboardRepresentationKind] = [
            .plainText, .url, .fileURLs, .html, .richText, .color, .custom
        ]
        let textRepresentations = item.representations.filter {
            $0.typeIdentifier != ClipboardImageMetadata.representationTypeIdentifier
        }
        guard let value = textDecoder.firstText(in: textRepresentations, preferredKinds: preferredKinds)
            ?? item.ocrText else { return "" }
        return value
    }

    private func displayTitle(from text: String, fallback: String) -> String {
        guard !text.isEmpty else { return fallback }
        return String(text.prefix(160))
    }

    private func boundedTextPreview(_ value: String) -> String {
        String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
    }

    private func formattedPreview(_ value: String, style: ClipboardShelfPreviewStyle) -> String {
        switch style {
        case .code:
            return String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1_200))
        case .json:
            return prettyJSON(value) ?? String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1_200))
        case .color(let hex):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return String((trimmed.isEmpty ? hex : trimmed).prefix(500))
        case .plain, .link, .file, .video:
            return boundedTextPreview(value)
        }
    }

    private func prettyJSON(_ value: String) -> String? {
        guard let data = value.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let formatted = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: formatted, encoding: .utf8)
        else { return nil }
        return String(text.prefix(1_200))
    }
}
