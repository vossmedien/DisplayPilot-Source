import CryptoKit
import Foundation

struct ClipboardContentIdentity: Sendable {
    private let textDecoder = ClipboardRepresentationTextDecoder()
    private let richTextIdentity = ClipboardRichTextSemanticIdentity()

    func digest(for item: ClipboardItem) -> Data {
        var hasher = SHA256()
        append(Data("DisplayPilot.Clipboard.ContentIdentity.v3".utf8), to: &hasher)
        for component in components(for: item) {
            append(component, to: &hasher)
        }
        return Data(hasher.finalize())
    }

    private func components(for item: ClipboardItem) -> [Data] {
        if isTextual(item.kind) {
            let values = textualComponents(for: item)
            if !values.isEmpty { return values }
        }
        if item.kind == .color, let value = canonicalColor(in: item.representations) {
            return [component(marker: "color", value: value)]
        }
        return rawComponents(for: item)
    }

    private func textualComponents(for item: ClipboardItem) -> [Data] {
        Dictionary(grouping: item.representations, by: \.pasteboardItemIndex)
            .sorted { $0.key < $1.key }
            .flatMap { _, representations -> [Data] in
                guard let text = textDecoder.firstText(
                    in: representations,
                    preferredKinds: preferredTextKinds(for: item.kind)
                ) else { return [] }
                let normalized = normalizeText(text)
                var result = [component(marker: "text", value: Data(normalized.utf8))]
                if item.kind == .richText,
                   let signature = richTextIdentity.signature(in: representations) {
                    result.append(component(marker: "rich-semantic", value: signature))
                }
                return result
            }
    }

    private func preferredTextKinds(for kind: ClipboardItemKind) -> [ClipboardRepresentationKind] {
        if kind == .link { return [.url, .plainText, .richText, .html, .custom] }
        return [.plainText, .richText, .html, .url, .custom]
    }

    private func canonicalColor(in representations: [ClipboardRepresentation]) -> Data? {
        guard let payload = representations.compactMap({ ClipboardColorPayload.decode(from: $0) }).first else {
            return nil
        }
        let colorSpace = payload.sourceColorSpaceName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0 == "_" })
            .joined(separator: "-")
        var data = Data()
        appendLengthPrefixed(Data(colorSpace.utf8), to: &data)
        for channel in [payload.red, payload.green, payload.blue, payload.alpha] {
            var bits = channel.bitPattern.bigEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }
        appendLengthPrefixed(Data((payload.outputFormat?.rawValue ?? "").utf8), to: &data)
        appendLengthPrefixed(Data(normalizeText(payload.originalFormattedValue).utf8), to: &data)
        return data
    }

    private func appendLengthPrefixed(_ value: Data, to data: inout Data) {
        var length = UInt64(value.count).bigEndian
        withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
        data.append(value)
    }

    private func rawComponents(for item: ClipboardItem) -> [Data] {
        var values = item.representations.map { representation in
            (
                key: "\(representation.pasteboardItemIndex)|\(representation.kind.rawValue)|\(representation.typeIdentifier)",
                data: representation.data
            )
        }
        values.sort {
            if $0.key != $1.key { return $0.key < $1.key }
            return $0.data.lexicographicallyPrecedes($1.data)
        }
        let kind = component(marker: "kind", value: Data(item.kind.rawValue.utf8))
        return [kind] + values.map { component(marker: $0.key, value: $0.data) }
    }

    private func component(marker: String, value: Data) -> Data {
        var data = Data(marker.utf8)
        data.append(0)
        data.append(value)
        return data
    }

    private func append(_ value: Data, to hasher: inout SHA256) {
        var length = UInt64(value.count).bigEndian
        withUnsafeBytes(of: &length) { hasher.update(data: Data($0)) }
        hasher.update(data: value)
    }

    private func isTextual(_ kind: ClipboardItemKind) -> Bool {
        kind == .text || kind == .richText || kind == .link
    }

    private func normalizeText(_ value: String) -> String {
        value.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCanonicalMapping
    }
}
