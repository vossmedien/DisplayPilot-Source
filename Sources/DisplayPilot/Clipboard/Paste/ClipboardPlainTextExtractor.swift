import Foundation

actor ClipboardPlainTextExtractor: ClipboardPlainTextExtracting {
    private let decoder = ClipboardRepresentationTextDecoder()

    func text(from item: ClipboardItem) -> String? {
        decoder.firstText(
            in: item.representations,
            preferredKinds: [.plainText, .url, .fileURLs, .color, .custom, .richText, .html]
        )
    }
}
