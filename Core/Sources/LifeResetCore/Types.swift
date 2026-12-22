import Foundation

public enum TaskCategory: String, Codable, CaseIterable, Sendable {
    case study, revision, pastPaper, project, business
    case fitness, selfCare, personal
    case lesson, appointment, travel, meal, rest, leisure

    /// Mentally demanding work. Counts toward the daily limit and earns a break afterwards.
    public var isDemanding: Bool {
        switch self {
        case .study, .revision, .pastPaper, .project, .business, .lesson: return true
        default: return false
        }
    }

    public var isAcademic: Bool {
        switch self {
        case .study, .revision, .pastPaper: return true
        default: return false
        }
    }

    public var label: String {
        switch self {
        case .study: return "Study"
        case .revision: return "Revision"
        case .pastPaper: return "Past paper"
        case .project: return "Project"
        case .business: return "Business"
        case .fitness: return "Fitness"
        case .selfCare: return "Self-care"
        case .personal: return "Personal"
        case .lesson: return "Class"
        case .appointment: return "Appointment"
        case .travel: return "Travel"
        case .meal: return "Meal"
        case .rest: return "Break"
        case .leisure: return "Free time"
        }
    }
}

public enum PriorityLevel: Int, Codable, CaseIterable, Comparable, Sendable {
    case low = 1, medium, high, critical

    public static func < (lhs: PriorityLevel, rhs: PriorityLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        case .critical: return "Critical"
        }
    }
}

/// Times are minutes after midnight on the day being planned. A bedtime after
/// midnight is above 1440, for example 00:30 is 1470.
public enum DayTime {
    public static let day = 1440

    public static func text(_ minutes: Int) -> String {
        let m = ((minutes % day) + day) % day
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    public static func roundUp5(_ value: Double) -> Int {
        Int((value / 5).rounded(.up)) * 5
    }

    public static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }
}
