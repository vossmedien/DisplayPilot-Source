import AppKit

/// Rewrites a copied URL in place: every other representation and the
/// concealed or transient markers of the source app have to survive.
@MainActor
enum ClipboardURLPasteboardRewrite {
    /// Returns nil when the pasteboard does not hold `original`, so there is nothing to preserve.
    static func items(
        on pasteboard: NSPasteboard,
        replacing original: String,
        with cleaned: String
    ) -> [NSPasteboardItem]? {
        let sources = pasteboard.pasteboardItems ?? []
        guard let index = sources.firstIndex(where: { $0.string(forType: .string) != nil }),
              sources[index].string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) == original
        else { return nil }
        return sources.enumerated().map { offset, source in
            let item = NSPasteboardItem()
            for type in source.types where type != ClipboardPasteboardTypes.selfWrite {
                guard offset == index else {
                    item.setData(source.data(forType: type) ?? Data(), forType: type)
                    continue
                }
                if type == .string || type == .URL {
                    item.setString(cleaned, forType: type)
                } else if !type.rawValue.contains("utf16") {
                    // UTF-16 flavors are dropped; they would keep the tracked address.
                    let data = source.data(forType: type) ?? Data()
                    item.setData(replacingAddress(in: data, original: original, cleaned: cleaned), forType: type)
                }
            }
            return item
        }
    }

    private static func replacingAddress(in data: Data, original: String, cleaned: String) -> Data {
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { return data }
        let escaped: (String) -> String = { $0.replacingOccurrences(of: "&", with: "&amp;") }
        let replaced = text
            .replacingOccurrences(of: escaped(original), with: escaped(cleaned))
            .replacingOccurrences(of: original, with: cleaned)
        return replaced == text ? data : Data(replaced.utf8)
    }
}
