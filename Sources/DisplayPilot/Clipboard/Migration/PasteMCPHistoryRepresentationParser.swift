import Foundation

enum PasteMCPHistoryRepresentationParser {
    private static let maximumRepresentationBytes = 12 * 1_024 * 1_024

    static func representations(
        in result: [String: Any],
        identifier: String,
        sourceType: String
    ) -> [ClipboardRepresentation] {
        let binary = binaryRepresentations(in: result, identifier: identifier)
        if !binary.isEmpty { return binary }
        guard let content = textualContent(in: result),
              !content.isEmpty,
              content.utf8.count <= maximumRepresentationBytes
        else { return [] }

        switch normalizedSourceType(sourceType) {
        case "file", "files":
            return fileRepresentations(from: content, identifier: identifier)
        case "link", "url":
            return [textRepresentation(
                content,
                identifier: identifier,
                typeIdentifier: "public.url",
                kind: .url
            )]
        case "color":
            return [textRepresentation(
                content,
                identifier: identifier,
                typeIdentifier: "public.utf8-plain-text",
                kind: .color
            )]
        case "html":
            return [textRepresentation(
                content,
                identifier: identifier,
                typeIdentifier: "public.html",
                kind: .html
            )]
        default:
            return [textRepresentation(
                content,
                identifier: identifier,
                typeIdentifier: "public.utf8-plain-text",
                kind: .plainText
            )]
        }
    }

    private static func binaryRepresentations(
        in result: [String: Any],
        identifier: String
    ) -> [ClipboardRepresentation] {
        guard let blocks = result["content"] as? [[String: Any]] else { return [] }
        return blocks.enumerated().compactMap { index, block in
            guard block["type"] as? String == "image",
                  let encoded = block["data"] as? String,
                  encoded.utf8.count <= maximumRepresentationBytes * 2,
                  let data = Data(base64Encoded: encoded),
                  !data.isEmpty,
                  data.count <= maximumRepresentationBytes
            else { return nil }
            let mimeType = (block["mimeType"] as? String)?.lowercased() ?? "image/png"
            return ClipboardRepresentation(
                id: "paste-\(identifier)-\(index)",
                pasteboardItemIndex: 0,
                representationIndex: index,
                typeIdentifier: imageTypeIdentifier(for: mimeType),
                kind: .image,
                data: data
            )
        }
    }

    private static func textualContent(in result: [String: Any]) -> String? {
        if let structured = result["structuredContent"] as? [String: Any],
           let content = structured["content"] as? String {
            return content
        }
        guard let blocks = result["content"] as? [[String: Any]] else { return nil }
        for block in blocks where block["type"] as? String == "text" {
            guard let text = block["text"] as? String else { continue }
            if let data = text.data(using: .utf8),
               data.count <= PasteMCPProtocol.maximumResponseBytes,
               let decoded = try? JSONSerialization.jsonObject(with: data),
               let object = decoded as? [String: Any],
               let content = object["content"] as? String {
                return content
            }
            return text
        }
        return nil
    }

    private static func fileRepresentations(
        from content: String,
        identifier: String
    ) -> [ClipboardRepresentation] {
        content.split(whereSeparator: \.isNewline).prefix(100).enumerated().compactMap { index, rawLine in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, line.utf8.count <= 8_192 else { return nil }
            let value: String
            if let url = URL(string: line), url.scheme != nil {
                value = url.absoluteString
            } else if line.hasPrefix("/") {
                value = URL(fileURLWithPath: line).absoluteString
            } else {
                return nil
            }
            return ClipboardRepresentation(
                id: "paste-\(identifier)-\(index)",
                pasteboardItemIndex: index,
                representationIndex: 0,
                typeIdentifier: "public.file-url",
                kind: .fileURLs,
                data: Data(value.utf8)
            )
        }
    }

    private static func textRepresentation(
        _ value: String,
        identifier: String,
        typeIdentifier: String,
        kind: ClipboardRepresentationKind
    ) -> ClipboardRepresentation {
        ClipboardRepresentation(
            id: "paste-\(identifier)-0",
            pasteboardItemIndex: 0,
            representationIndex: 0,
            typeIdentifier: typeIdentifier,
            kind: kind,
            data: Data(value.utf8)
        )
    }

    private static func normalizedSourceType(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter }
    }

    private static func imageTypeIdentifier(for mimeType: String) -> String {
        switch mimeType {
        case "image/jpeg", "image/jpg": "public.jpeg"
        case "image/tiff": "public.tiff"
        case "image/heic", "image/heif": "public.heic"
        default: "public.png"
        }
    }
}
