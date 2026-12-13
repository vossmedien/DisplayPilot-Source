import Foundation

/// Which clipboard entries may become a protected vault record at all.
extension ClipboardProtectedTransfer {
    /// Only genuine text moves. Images, PDFs, files, colors and mixed items
    /// would otherwise lose their binary content and land as a bare string.
    static func isTextOnly(_ item: ClipboardItem) -> Bool {
        guard [.text, .richText, .link].contains(item.kind) else { return false }
        return !item.representations.contains {
            $0.kind == .image || $0.kind == .pdf || $0.kind == .fileURLs || $0.kind == .custom
        }
    }

    /// Markers Cocoa writes into RTF when it carries a picture, an attachment or
    /// an embedded object. `\NeXTGraphic` is what RTFD uses for its attachments.
    private static let richTextMediaMarkers = [
        "\\pict", "\\object", "\\shppict", "\\objdata", "\\NeXTGraphic"
    ]
    private static let flatRTFDTypeIdentifier = "com.apple.flat-rtfd"
    private static let htmlMediaMarkers = [
        "<img", "<picture", "<object", "<embed", "<video", "<audio", "data:image",
        "<svg", "<iframe", "<canvas", "url("
    ]

    /// Rich text and HTML may carry pictures, attachments or embedded objects
    /// that a plain-text vault record cannot hold. Those entries are refused
    /// instead of silently losing the embedded content.
    static func containsEmbeddedMedia(_ item: ClipboardItem) -> Bool {
        item.representations.contains { representation in
            switch representation.kind {
            case .richText:
                let text = String(decoding: representation.data, as: UTF8.self)
                if richTextMediaMarkers.contains(where: { text.contains($0) }) { return true }
                // A flat RTFD appends its attachment bytes to the RTF body;
                // without attachments it stays plain text.
                return representation.typeIdentifier == flatRTFDTypeIdentifier
                    && representation.data.contains(0)
            case .html:
                let text = String(decoding: representation.data, as: UTF8.self).lowercased()
                return htmlMediaMarkers.contains { text.contains($0) }
            default:
                return false
            }
        }
    }
}
