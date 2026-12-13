import AppKit
import CryptoKit
import Foundation

struct ClipboardRichTextSemanticIdentity: Sendable {
    func signature(in representations: [ClipboardRepresentation]) -> Data? {
        representations.compactMap { representation in
            guard let attributed = attributedString(from: representation) else { return nil }
            return signature(for: attributed, representationData: representation.data)
        }
            .min(by: { $0.lexicographicallyPrecedes($1) })
    }

    func signature(for attributed: NSAttributedString) -> Data {
        signature(for: attributed, representationData: Data())
    }

    private func attributedString(from representation: ClipboardRepresentation) -> NSAttributedString? {
        switch representation.kind {
        case .richText:
            NSAttributedString(rtf: representation.data, documentAttributes: nil)
        case .html:
            // Deliberately no HTML import: the importer parses with a document
            // engine that can resolve external references. HTML entries keep
            // their plain text identity instead.
            nil
        default:
            nil
        }
    }

    private func signature(for attributed: NSAttributedString, representationData: Data) -> Data {
        var hasher = SHA256()
        append("text", normalized(attributed.string), to: &hasher)
        let representationDigest = hexadecimalDigest(representationData)
        let fullRange = NSRange(location: 0, length: attributed.length)
        attributed.enumerateAttributes(in: fullRange) { attributes, range, _ in
            var values: [String] = []
            if let font = attributes[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits
                values.append([
                    "font-family=\(normalized(font.familyName ?? font.fontName))",
                    "font-face=\(normalized(font.fontName))",
                    "font-size=\(scalar(font.pointSize))",
                    "font-traits=\(traits.rawValue)"
                ].joined(separator: ","))
            }
            if let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle {
                values.append("paragraph=\(paragraphIdentity(paragraph))")
            }
            appendStyle(.underlineStyle, name: "underline", attributes: attributes, values: &values)
            appendStyle(.strikethroughStyle, name: "strike", attributes: attributes, values: &values)
            appendNumber(.kern, name: "kern", attributes: attributes, values: &values)
            appendNumber(.ligature, name: "ligature", attributes: attributes, values: &values)
            appendNumber(.baselineOffset, name: "baseline", attributes: attributes, values: &values)
            appendNumber(.strokeWidth, name: "stroke-width", attributes: attributes, values: &values)
            appendNumber(.obliqueness, name: "obliqueness", attributes: attributes, values: &values)
            appendNumber(.expansion, name: "expansion", attributes: attributes, values: &values)
            if let link = attributes[.link] {
                values.append("link=\(canonicalLink(link))")
            }
            appendColor(.foregroundColor, name: "foreground", attributes: attributes, values: &values)
            appendColor(.backgroundColor, name: "background", attributes: attributes, values: &values)
            appendColor(.strokeColor, name: "stroke", attributes: attributes, values: &values)
            if let value = (attributes[.superscript] as? NSNumber)?.intValue, value != 0 {
                values.append("superscript=\(value)")
            }
            if let attachment = attributes[.attachment] as? NSTextAttachment {
                values.append("attachment=\(attachmentIdentity(attachment, fallback: representationDigest))")
            }
            guard !values.isEmpty else { return }
            append("range", "\(range.location):\(range.length)", to: &hasher)
            append("attributes", values.sorted().joined(separator: "|"), to: &hasher)
        }
        return Data(hasher.finalize())
    }

    private func appendNumber(
        _ key: NSAttributedString.Key,
        name: String,
        attributes: [NSAttributedString.Key: Any],
        values: inout [String]
    ) {
        guard let value = attributes[key] as? NSNumber else { return }
        values.append("\(name)=\(scalar(CGFloat(value.doubleValue)))")
    }

    private func appendStyle(
        _ key: NSAttributedString.Key,
        name: String,
        attributes: [NSAttributedString.Key: Any],
        values: inout [String]
    ) {
        guard let value = (attributes[key] as? NSNumber)?.intValue, value != 0 else { return }
        values.append("\(name)=\(value)")
    }

    private func appendColor(
        _ key: NSAttributedString.Key,
        name: String,
        attributes: [NSAttributedString.Key: Any],
        values: inout [String]
    ) {
        guard let color = attributes[key] as? NSColor,
              let converted = color.usingColorSpace(.extendedSRGB)
        else { return }
        let components = [converted.redComponent, converted.greenComponent,
                          converted.blueComponent, converted.alphaComponent]
            .map { Int64(($0 * 65_535).rounded()) }
            .map(String.init)
            .joined(separator: ",")
        values.append("\(name)=extended-srgb:\(components)")
    }

    private func canonicalLink(_ value: Any) -> String {
        if let url = value as? URL { return url.absoluteString.precomposedStringWithCanonicalMapping }
        return String(describing: value).precomposedStringWithCanonicalMapping
    }

    private func attachmentIdentity(_ attachment: NSTextAttachment, fallback: String) -> String {
        let contentIdentity: String
        if let wrapper = attachment.fileWrapper,
           wrapper.isRegularFile,
           let data = wrapper.regularFileContents {
            contentIdentity = "\(wrapper.preferredFilename ?? wrapper.filename ?? "attachment"):\(hexadecimalDigest(data))"
        } else if let data = attachment.contents {
            contentIdentity = "\(attachment.fileType ?? "contents"):\(hexadecimalDigest(data))"
        } else if let data = attachment.image?.tiffRepresentation {
            contentIdentity = "image:\(hexadecimalDigest(data))"
        } else {
            contentIdentity = "opaque:\(fallback)"
        }
        let bounds = attachment.bounds
        let layout = [bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height]
            .map(scalar)
            .joined(separator: ",")
        return "\(contentIdentity),bounds=\(layout),line-padding=\(scalar(attachment.lineLayoutPadding))"
    }

    private func paragraphIdentity(_ paragraph: NSParagraphStyle) -> String {
        var values = [
            "align=\(paragraph.alignment.rawValue)",
            "direction=\(paragraph.baseWritingDirection.rawValue)",
            "line-break=\(paragraph.lineBreakMode.rawValue)",
            "line-spacing=\(scalar(paragraph.lineSpacing))",
            "paragraph-spacing=\(scalar(paragraph.paragraphSpacing))",
            "paragraph-before=\(scalar(paragraph.paragraphSpacingBefore))",
            "first-indent=\(scalar(paragraph.firstLineHeadIndent))",
            "head-indent=\(scalar(paragraph.headIndent))",
            "tail-indent=\(scalar(paragraph.tailIndent))",
            "minimum-line=\(scalar(paragraph.minimumLineHeight))",
            "maximum-line=\(scalar(paragraph.maximumLineHeight))",
            "line-multiple=\(scalar(paragraph.lineHeightMultiple))",
            "hyphenation=\(scalar(CGFloat(paragraph.hyphenationFactor)))",
            "default-tab=\(scalar(paragraph.defaultTabInterval))"
        ]
        values += paragraph.tabStops.map {
            "tab=\($0.alignment.rawValue):\(scalar($0.location))"
        }
        values += paragraph.textLists.enumerated().map { index, list in
            let marker = normalized(String(describing: list.markerFormat))
            return "list[\(index)]=\(marker):\(list.listOptions.rawValue):\(list.startingItemNumber)"
        }
        values += paragraph.textBlocks.enumerated().map { index, block in
            "block[\(index)]=\(NSStringFromClass(type(of: block))):\(archivedIdentity(block))"
        }
        values.append("header-level=\(paragraph.headerLevel)")
        return values.joined(separator: ",")
    }

    private func archivedIdentity(_ value: Any) -> String {
        guard let data = try? NSKeyedArchiver.archivedData(
            withRootObject: value,
            requiringSecureCoding: true
        ) else { return normalized(String(reflecting: type(of: value))) }
        return hexadecimalDigest(data)
    }

    private func scalar(_ value: CGFloat) -> String {
        let normalizedValue = value == 0 ? 0.0 : Double(value)
        return String(normalizedValue.bitPattern, radix: 16)
    }

    private func hexadecimalDigest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func normalized(_ value: String) -> String {
        value.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCanonicalMapping
    }

    private func append(_ marker: String, _ value: String, to hasher: inout SHA256) {
        for data in [Data(marker.utf8), Data(value.utf8)] {
            var length = UInt64(data.count).bigEndian
            withUnsafeBytes(of: &length) { hasher.update(data: Data($0)) }
            hasher.update(data: data)
        }
    }
}
