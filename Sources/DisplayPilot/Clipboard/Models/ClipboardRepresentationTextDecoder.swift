import AppKit
import Foundation

struct ClipboardRepresentationTextDecoder: Sendable {
    func firstText(
        in representations: [ClipboardRepresentation],
        preferredKinds: [ClipboardRepresentationKind]
    ) -> String? {
        for kind in preferredKinds {
            for representation in representations where representation.kind == kind {
                if let value = text(from: representation), !value.isEmpty {
                    return value
                }
            }
        }
        return nil
    }

    func text(from representation: ClipboardRepresentation) -> String? {
        switch representation.kind {
        case .richText:
            return NSAttributedString(rtf: representation.data, documentAttributes: nil)?.string
        case .html:
            // No document parser: the importer can resolve external references
            // while parsing, and clipboard HTML is untrusted input.
            return ClipboardHTMLText.plainText(from: representation.data)
        case .color:
            if let payload = ClipboardColorPayload.decode(from: representation) {
                let original = payload.originalFormattedValue
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return original.isEmpty ? payload.canonicalHex : payload.originalFormattedValue
            }
            return representation.stringValue
        case .plainText, .url, .fileURLs, .custom:
            return representation.stringValue
        case .image, .pdf:
            return nil
        }
    }
}
