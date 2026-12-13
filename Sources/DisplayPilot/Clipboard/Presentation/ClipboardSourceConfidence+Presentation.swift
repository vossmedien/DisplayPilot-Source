import Foundation

extension ClipboardSourceConfidence {
    var isVerifiedForPresentation: Bool {
        self == .exact || self == .declared
    }

    var localizedPresentationDetail: String {
        switch self {
        case .exact:
            L10n.string("clipboard.source.confidence.exact", "Quelle über Kopierereignis bestätigt")
        case .declared:
            L10n.string("clipboard.source.confidence.declared", "Quelle wurde vom Zwischenablageinhalt angegeben")
        case .inferred, .observed:
            L10n.string("clipboard.source.confidence.estimated", "Quelle automatisch geschätzt")
        case .unknown:
            L10n.string("clipboard.source.confidence.unknown", "Quelle nicht verifizierbar")
        }
    }
}
