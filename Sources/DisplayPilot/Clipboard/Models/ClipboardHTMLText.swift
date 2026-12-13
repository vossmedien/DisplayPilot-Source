import Foundation

/// Plain text from HTML without a document parser.
///
/// Clipboard content comes from any application. The AppKit HTML importer can
/// resolve external references while parsing, so it may touch the file system or
/// the network. This scanner only reads the bytes it was given: comments,
/// script, style and head bodies are dropped, tags are removed and the usual
/// entities are decoded.
enum ClipboardHTMLText {
    /// Elements whose content is not visible text.
    private static let skippedElements: Set<String> = ["script", "style", "head", "title"]
    /// Elements that separate text blocks.
    private static let blockElements: Set<String> = [
        "p", "div", "br", "li", "ul", "ol", "tr", "td", "th", "table", "hr",
        "h1", "h2", "h3", "h4", "h5", "h6", "section", "article", "header",
        "footer", "blockquote", "pre"
    ]

    static func plainText(from data: Data) -> String? {
        guard let markup = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else { return nil }
        return plainText(fromMarkup: markup).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func plainText(fromMarkup markup: String) -> String {
        var output = ""
        var cursor = markup.startIndex
        while cursor < markup.endIndex,
              let open = markup[cursor...].firstIndex(of: "<") {
            output += markup[cursor..<open]
            if markup[open...].hasPrefix("<!--") {
                guard let comment = markup.range(of: "-->", range: open..<markup.endIndex) else {
                    return decodeEntities(in: output)
                }
                cursor = comment.upperBound
                continue
            }
            guard let tag = tag(in: markup, at: open) else {
                // An unterminated tag is literal text.
                output += markup[open...]
                return decodeEntities(in: output)
            }
            if skippedElements.contains(tag.name) {
                guard let end = closingTagEnd(named: tag.name, in: markup, after: tag.end) else {
                    // Nothing visible follows an unterminated script or style.
                    return decodeEntities(in: output)
                }
                cursor = end
                continue
            }
            if tag.name == "br" || blockElements.contains(tag.name) { output += "\n" }
            cursor = tag.end
        }
        if cursor < markup.endIndex { output += markup[cursor...] }
        return decodeEntities(in: output)
    }

    /// The tag at `open`, with the index just after its closing bracket. Quoted
    /// attribute values may contain `>` and must not end the tag early.
    private static func tag(
        in markup: String,
        at open: String.Index
    ) -> (name: String, end: String.Index)? {
        var index = markup.index(after: open)
        var quote: Character?
        while index < markup.endIndex {
            let character = markup[index]
            if let current = quote {
                if character == current { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == ">" {
                let body = markup[markup.index(after: open)..<index]
                return (elementName(body), markup.index(after: index))
            }
            index = markup.index(after: index)
        }
        return nil
    }

    private static func elementName(_ body: Substring) -> String {
        let withoutMarkers = body.drop { $0 == "/" || $0 == "!" || $0 == "?" || $0.isWhitespace }
        return withoutMarkers.prefix { !$0.isWhitespace && $0 != "/" }.lowercased()
    }

    private static func closingTagEnd(
        named name: String,
        in markup: String,
        after index: String.Index
    ) -> String.Index? {
        var cursor = index
        while cursor < markup.endIndex,
              let open = markup.range(of: "</", range: cursor..<markup.endIndex) {
            guard let tag = tag(in: markup, at: open.lowerBound) else { return nil }
            if tag.name == name { return tag.end }
            cursor = tag.end
        }
        return nil
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "ndash": "–", "mdash": "—", "hellip": "…", "middot": "·", "deg": "°",
        "copy": "©", "reg": "®", "laquo": "«", "raquo": "»", "euro": "€",
        "szlig": "ß", "auml": "ä", "ouml": "ö", "uuml": "ü",
        "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü"
    ]

    private static func decodeEntities(in text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var cursor = text.startIndex
        while cursor < text.endIndex, let amp = text[cursor...].firstIndex(of: "&") {
            result += text[cursor..<amp]
            let afterAmp = text.index(after: amp)
            guard let semicolon = text[afterAmp...].firstIndex(of: ";"),
                  text.distance(from: amp, to: semicolon) <= 10 else {
                result += "&"
                cursor = afterAmp
                continue
            }
            let body = String(text[afterAmp..<semicolon])
            result += entity(body) ?? "&\(body);"
            cursor = text.index(after: semicolon)
        }
        if cursor < text.endIndex { result += text[cursor...] }
        return result
    }

    private static func entity(_ body: String) -> String? {
        guard body.hasPrefix("#") else { return namedEntities[body] }
        let digits = body.dropFirst()
        let value: UInt32?
        if digits.hasPrefix("x") || digits.hasPrefix("X") {
            value = UInt32(digits.dropFirst(), radix: 16)
        } else {
            value = UInt32(digits)
        }
        guard let value, let scalar = Unicode.Scalar(value) else { return nil }
        return String(Character(scalar))
    }
}
