import Foundation

struct ClipboardItemFactory: Sendable {
    private let textDecoder = ClipboardRepresentationTextDecoder()

    func makeItem(
        from candidate: ClipboardCaptureCandidate,
        classifications: Set<ClipboardClassification>
    ) -> ClipboardItem {
        let representations = candidate.representations.sorted {
            ($0.pasteboardItemIndex, $0.representationIndex) < ($1.pasteboardItemIndex, $1.representationIndex)
        }
        return ClipboardItem(
            kind: itemKind(for: representations),
            representations: representations,
            source: candidate.source,
            occurredAt: min(candidate.occurredAt, candidate.observedAt),
            observedAt: candidate.observedAt,
            sequence: 0,
            title: title(for: representations),
            classifications: classifications
        )
    }

    func itemKind(for representations: [ClipboardRepresentation]) -> ClipboardItemKind {
        var families = Set(representations.map(\.kind))
        if families.isEmpty { return .unknown }
        if families.isSubset(of: [.plainText, .custom]) { return .text }
        if families.contains(.url), families.isSubset(of: [.url, .plainText, .custom]) { return .link }
        if !families.isDisjoint(with: [.richText, .html]),
           families.isSubset(of: [.plainText, .richText, .html, .custom]) { return .richText }
        if families == [.image] { return .image }
        if families == [.color] { return .color }
        if families == [.fileURLs] { return .files }
        if families == [.pdf] { return .pdf }

        families.subtract([.plainText, .custom])
        if families == [.image] { return .image }
        if families == [.color] { return .color }
        if families == [.fileURLs] { return .files }
        if families == [.pdf] { return .pdf }
        return .mixed
    }

    private func title(for representations: [ClipboardRepresentation]) -> String? {
        let preferredKinds: [ClipboardRepresentationKind] = [
            .plainText, .url, .fileURLs, .richText, .html, .color, .custom
        ]
        guard let value = textDecoder.firstText(in: representations, preferredKinds: preferredKinds) else {
            return nil
        }
        let firstLine = value.split(whereSeparator: \.isNewline).first.map(String.init) ?? value
        let collapsed = firstLine.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return String(collapsed.prefix(160))
    }
}
