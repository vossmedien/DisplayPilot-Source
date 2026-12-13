import Foundation

enum ClipboardRetentionPolicy: String, CaseIterable, Codable, Identifiable, Sendable {
    case oneDay
    case oneWeek
    case oneMonth
    case threeMonths
    case oneYear
    case forever

    var id: String { rawValue }

    func expirationDate(relativeTo now: Date, calendar: Calendar = .current) -> Date? {
        let component: DateComponents?
        switch self {
        case .oneDay: component = DateComponents(day: -1)
        case .oneWeek: component = DateComponents(day: -7)
        case .oneMonth: component = DateComponents(month: -1)
        case .threeMonths: component = DateComponents(month: -3)
        case .oneYear: component = DateComponents(year: -1)
        case .forever: component = nil
        }
        return component.flatMap { calendar.date(byAdding: $0, to: now) }
    }
}

enum ClipboardOverlayStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case compact
    case preview

    var id: String { rawValue }
}
