import Foundation

extension ClipboardCaptureProcessor {
    func protectedText(in candidate: ClipboardCaptureCandidate) -> String? {
        let values = candidate.representations
            .sorted { protectedTextPriority($0.kind) < protectedTextPriority($1.kind) }
            .compactMap(\.stringValue)
        return values.first(where: secretDetector.containsLikelySecret)
    }

    func protectedTextPriority(_ kind: ClipboardRepresentationKind) -> Int {
        switch kind {
        case .plainText: 0
        case .url, .fileURLs: 1
        case .richText, .html: 2
        default: 3
        }
    }
}
