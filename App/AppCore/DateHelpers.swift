import Foundation
import LifeResetCore

extension Date {
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }

    func adding(days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: self) ?? self
    }

    /// Whole calendar days from `other` to this date. Negative when this date is earlier.
    func days(since other: Date) -> Int {
        Calendar.current.dateComponents([.day], from: other.startOfDay, to: startOfDay).day ?? 0
    }

    /// Monday of this date's week.
    var startOfWeek: Date {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar.dateInterval(of: .weekOfYear, for: self)?.start ?? startOfDay
    }

    var startOfMonth: Date {
        Calendar.current.dateInterval(of: .month, for: self)?.start ?? startOfDay
    }

    /// Whole days since 1 January 2001, for streak counting.
    var dayIndex: Int { days(since: Date(timeIntervalSinceReferenceDate: 0)) }

    var minutesIntoDay: Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: self)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// Stable text for a calendar day, used in XP keys.
    var dayKey: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    var dayTitle: String {
        switch days(since: .now) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default: return formatted(.dateTime.weekday(.wide).day().month())
        }
    }

    /// "due today", "due in 3 days", "2 days late".
    var dueText: String {
        let left = days(since: .now)
        switch left {
        case 0: return "due today"
        case 1: return "due tomorrow"
        case 2...: return "due in \(left) days"
        default: return left == -1 ? "1 day late" : "\(-left) days late"
        }
    }
}

enum Weekdays {
    static let all: [Int] = [2, 3, 4, 5, 6, 7, 1]
    static let schoolDays = all.prefix(5).reduce(0) { $0 | (1 << $1) }

    static func contains(_ mask: Int, weekday: Int) -> Bool { mask & (1 << weekday) != 0 }

    static func contains(_ mask: Int, day: Date) -> Bool {
        contains(mask, weekday: Calendar.current.component(.weekday, from: day))
    }

    static func count(_ mask: Int) -> Int { all.filter { contains(mask, weekday: $0) }.count }

    static func short(_ weekday: Int) -> String { Calendar.current.shortWeekdaySymbols[weekday - 1] }

    static func text(_ mask: Int) -> String {
        if count(mask) == 7 { return "Every day" }
        if mask == schoolDays { return "Monday to Friday" }
        return all.filter { contains(mask, weekday: $0) }.map(short).joined(separator: ", ")
    }
}
