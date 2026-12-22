import Foundation

public enum CharacterStat: String, Codable, CaseIterable, Sendable {
    case intelligence, discipline, strength, entrepreneur, focus, recovery

    public var label: String { rawValue.capitalized }
}

public enum XPReason: String, Codable, CaseIterable, Sendable {
    case focusSession, topicCompleted, pastPaper, businessTask, workout
    case dailyHabits, projectCompleted, weeklyReview, scheduledTask, timedFocus, sleepTarget, dailyReview
    case habitDone, milestoneDone, monthlyReview, weeklyChallenge

    public var defaultXP: Int {
        switch self {
        case .focusSession: return 40
        case .topicCompleted: return 60
        case .pastPaper: return 50
        case .businessTask: return 30
        case .workout: return 50
        case .dailyHabits: return 30
        case .projectCompleted: return 150
        case .weeklyReview: return 100
        case .scheduledTask: return 10
        case .timedFocus: return 10
        case .sleepTarget: return 20
        case .dailyReview: return 15
        case .habitDone: return 30
        case .milestoneDone: return 25
        case .monthlyReview: return 100
        case .weeklyChallenge: return 60
        }
    }

    public var stat: CharacterStat {
        switch self {
        case .focusSession, .topicCompleted, .pastPaper: return .intelligence
        case .timedFocus: return .focus
        case .businessTask, .projectCompleted: return .entrepreneur
        case .workout: return .strength
        case .dailyHabits, .weeklyReview, .scheduledTask, .dailyReview, .habitDone, .milestoneDone, .monthlyReview,
             .weeklyChallenge:
            return .discipline
        case .sleepTarget: return .recovery
        }
    }

    public var label: String {
        switch self {
        case .focusSession: return "45 minutes of focus"
        case .topicCompleted: return "Syllabus topic completed"
        case .pastPaper: return "Past paper"
        case .businessTask: return "Business task"
        case .workout: return "Workout"
        case .dailyHabits: return "All daily habits"
        case .projectCompleted: return "Project completed"
        case .weeklyReview: return "Weekly review"
        case .scheduledTask: return "Planned task done"
        case .timedFocus: return "Timed focus session"
        case .sleepTarget: return "Sleep target met"
        case .dailyReview: return "Evening review"
        case .habitDone: return "Daily habit"
        case .milestoneDone: return "Goal milestone"
        case .monthlyReview: return "Monthly review"
        case .weeklyChallenge: return "Weekly challenge"
        }
    }
}

public struct LevelInfo: Equatable, Sendable {
    public var title: String
    public var index: Int
    public var floor: Int
    /// `nil` at the highest level.
    public var next: Int?

    public func progress(xp: Int) -> Double {
        guard let next else { return 1 }
        return min(1, max(0, Double(xp - floor) / Double(next - floor)))
    }
}

public enum Levels {
    public static let table: [(title: String, xp: Int)] = [
        ("Beginner", 0), ("Disciplined", 1_000), ("Consistent", 3_000), ("Focused", 7_000),
        ("High Performer", 14_000), ("Elite", 25_000), ("Master", 40_000), ("Legend", 60_000)
    ]

    public static func info(xp: Int) -> LevelInfo {
        let index = table.lastIndex { $0.xp <= max(xp, 0) } ?? 0
        let next = index + 1 < table.count ? table[index + 1].xp : nil
        return LevelInfo(title: table[index].title, index: index, floor: table[index].xp, next: next)
    }

    /// Character stat levels: 100 XP for level 2, then 100 more for each step after it.
    public static func stat(xp: Int) -> LevelInfo {
        var level = 1
        var floor = 0
        while xp >= floor + level * 100 {
            floor += level * 100
            level += 1
        }
        return LevelInfo(title: "Level \(level)", index: level, floor: floor, next: floor + level * 100)
    }

    /// Focus time past 8 hours in a day earns nothing, so overworking is never rewarded.
    public static let maxRewardedFocusMinutes = 480

    /// Whole 45-minute focus units not yet paid today.
    public static func focusUnits(minutesToday: Int, alreadyPaid: Int) -> Int {
        max(0, min(minutesToday, maxRewardedFocusMinutes) / 45 - alreadyPaid)
    }
}

// MARK: - Life Score

public struct ScorePart: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var weight: Double
    /// 0–1, or `nil` when there is no data yet.
    public var value: Double?
    public var explanation: String

    public init(name: String, weight: Double, value: Double?, explanation: String) {
        self.name = name
        self.weight = weight
        self.value = value
        self.explanation = explanation
    }
}

public enum LifeScore {
    /// Weighted average of the parts that have data. `nil` when none do.
    public static func total(_ parts: [ScorePart]) -> Int? {
        let known = parts.filter { $0.value != nil }
        let weight = known.reduce(0) { $0 + $1.weight }
        guard weight > 0 else { return nil }
        let sum = known.reduce(0) { $0 + $1.weight * min(1, max(0, $1.value ?? 0)) }
        return Int((sum / weight * 100).rounded())
    }
}

// MARK: - Rank

public enum Rank: String, CaseIterable, Sendable {
    case bronze, silver, gold, platinum, diamond, master

    public var label: String { rawValue.capitalized }

    /// Based on the average Life Score of the last 28 days, so it reflects steady habits
    /// rather than one busy day. `nil` until there are 7 days of scores.
    public static func current(dailyScores: [Int]) -> Rank? {
        let recent = dailyScores.suffix(28)
        guard recent.count >= 7 else { return nil }
        switch Double(recent.reduce(0, +)) / Double(recent.count) {
        case ..<35: return .bronze
        case ..<50: return .silver
        case ..<65: return .gold
        case ..<78: return .platinum
        case ..<90: return .diamond
        default: return .master
        }
    }
}
