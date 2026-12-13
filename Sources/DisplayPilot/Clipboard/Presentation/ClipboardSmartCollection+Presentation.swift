import Foundation

extension ClipboardSmartDateScope {
    var localizedTitle: String {
        switch self {
        case .anyTime: L10n.string("clipboard.smartCollection.date.any", "Beliebig")
        case .today: L10n.string("clipboard.smartCollection.date.today", "Heute")
        case .lastSevenDays: L10n.string("clipboard.smartCollection.date.sevenDays", "Letzte 7 Tage")
        case .lastThirtyDays: L10n.string("clipboard.smartCollection.date.thirtyDays", "Letzte 30 Tage")
        }
    }
}

enum ClipboardSmartPinnedScope: String, CaseIterable, Identifiable {
    case any
    case pinned
    case unpinned

    var id: String { rawValue }

    init(_ value: Bool?) {
        switch value {
        case true: self = .pinned
        case false: self = .unpinned
        case nil: self = .any
        }
    }

    var value: Bool? {
        switch self {
        case .any: nil
        case .pinned: true
        case .unpinned: false
        }
    }

    var localizedTitle: String {
        switch self {
        case .any: L10n.string("clipboard.smartCollection.pinned.any", "Alle")
        case .pinned: L10n.string("clipboard.smartCollection.pinned.only", "Nur angeheftete")
        case .unpinned: L10n.string("clipboard.smartCollection.pinned.excluded", "Nicht angeheftete")
        }
    }
}
