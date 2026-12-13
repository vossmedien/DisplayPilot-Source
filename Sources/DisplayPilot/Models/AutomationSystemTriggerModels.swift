import Foundation

enum AutomationDockingState: String, CaseIterable, Codable, Identifiable, Sendable {
    case docked
    case undocked

    var id: String { rawValue }
}

enum AutomationPowerSource: String, CaseIterable, Codable, Identifiable, Sendable {
    case externalPower
    case battery

    var id: String { rawValue }
}

enum AutomationScheduleDayGroup: String, CaseIterable, Codable, Identifiable, Sendable {
    case everyDay
    case weekdays
    case weekends

    var id: String { rawValue }

    func contains(weekday: Int) -> Bool {
        switch self {
        case .everyDay: true
        case .weekdays: (2...6).contains(weekday)
        case .weekends: weekday == 1 || weekday == 7
        }
    }
}

struct AutomationSchedule: Codable, Equatable, Sendable {
    var dayGroup: AutomationScheduleDayGroup
    var hour: Int
    var minute: Int

    init(dayGroup: AutomationScheduleDayGroup = .weekdays, hour: Int = 9, minute: Int = 0) {
        self.dayGroup = dayGroup
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    func matches(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        let components = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = components.weekday, let actualHour = components.hour, let actualMinute = components.minute else {
            return false
        }
        return dayGroup.contains(weekday: weekday) && actualHour == hour && actualMinute == minute
    }
}
