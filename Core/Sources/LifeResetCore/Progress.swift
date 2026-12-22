import Foundation

// MARK: - Study-hour target

public enum HourTargetLevel: String, Sendable {
    case reached, comfortable, demanding, veryHigh, unrealistic, noTimeLeft

    public var label: String {
        switch self {
        case .reached: return "Target reached"
        case .comfortable: return "Realistic"
        case .demanding: return "Demanding"
        case .veryHigh: return "Very high"
        case .unrealistic: return "Not possible alongside healthy sleep"
        case .noTimeLeft: return "The target date has passed"
        }
    }
}

public struct HourTargetReport: Equatable, Sendable {
    public var doneHours: Double
    public var goalHours: Int
    public var remainingHours: Double
    public var daysLeft: Int
    /// Hours a day needed from today. Nil once reached or when no days are left.
    public var requiredPerDay: Double?
    public var level: HourTargetLevel
    /// A goal reachable at the sustainable daily rate, rounded down to 100 hours.
    public var sustainableGoal: Int
    public var progress: Double { goalHours > 0 ? min(1, doneHours / Double(goalHours)) : 0 }
}

public enum StudyHourPlanner {
    /// Average a day, school days and holidays together, that leaves room for sleep, school and rest.
    public static let sustainableHoursPerDay = 5.0

    public static func report(doneMinutes: Int, goalHours: Int, daysLeft: Int) -> HourTargetReport {
        let done = Double(max(doneMinutes, 0)) / 60
        let remaining = max(0, Double(goalHours) - done)
        let sustainable = Int((done + sustainableHoursPerDay * Double(max(daysLeft, 0))) / 100) * 100
        var required: Double?
        let level: HourTargetLevel
        if remaining <= 0 {
            level = .reached
        } else if daysLeft <= 0 {
            level = .noTimeLeft
        } else {
            let perDay = remaining / Double(daysLeft)
            required = perDay
            switch perDay {
            case ...4: level = .comfortable
            case ...6: level = .demanding
            case ...10: level = .veryHigh
            default: level = .unrealistic
            }
        }
        return HourTargetReport(doneHours: done, goalHours: goalHours, remainingHours: remaining, daysLeft: daysLeft,
                                requiredPerDay: required, level: level, sustainableGoal: sustainable)
    }
}

// MARK: - District Rank readiness

/// Each value is 0–1, or nil when nothing has been recorded.
public struct ReadinessInput: Equatable, Sendable {
    public var syllabus: Double?
    public var revision: Double?
    public var pastPapers: Double?
    public var mocks: Double?
    public var accuracy: Double?
    public var timeManagement: Double?
    public var consistency: Double?
    public var weakTopics: Double?

    public init(syllabus: Double? = nil, revision: Double? = nil, pastPapers: Double? = nil, mocks: Double? = nil,
                accuracy: Double? = nil, timeManagement: Double? = nil, consistency: Double? = nil,
                weakTopics: Double? = nil) {
        self.syllabus = syllabus
        self.revision = revision
        self.pastPapers = pastPapers
        self.mocks = mocks
        self.accuracy = accuracy
        self.timeManagement = timeManagement
        self.consistency = consistency
        self.weakTopics = weakTopics
    }
}

public enum Readiness {
    /// Weighted towards marks under exam conditions. A personal trend, not a prediction of rank.
    public static func parts(_ input: ReadinessInput) -> [ScorePart] {
        [
            ScorePart(name: "Mock exam marks", weight: 0.25, value: input.mocks,
                      explanation: "Average of your last three mocks per subject."),
            ScorePart(name: "Past-paper marks", weight: 0.20, value: input.pastPapers,
                      explanation: "Average of your last five past papers per subject."),
            ScorePart(name: "Syllabus coverage", weight: 0.20, value: input.syllabus,
                      explanation: "Share of topics completed."),
            ScorePart(name: "Revision up to date", weight: 0.10, value: input.revision,
                      explanation: "Completed topics whose revision isn't overdue."),
            ScorePart(name: "Consistency", weight: 0.10, value: input.consistency,
                      explanation: "Days with study in the last 28."),
            ScorePart(name: "Topic accuracy", weight: 0.05, value: input.accuracy,
                      explanation: "Your own scores when revising topics."),
            ScorePart(name: "Time management", weight: 0.05, value: input.timeManagement,
                      explanation: "Papers finished without running out of time."),
            ScorePart(name: "Weak topics fixed", weight: 0.05, value: input.weakTopics,
                      explanation: "Topics with past mistakes that you have revised since.")
        ]
    }

    public static func score(_ input: ReadinessInput) -> Int? { LifeScore.total(parts(input)) }
}

// MARK: - Streaks

public enum Streak {
    /// Consecutive days ending today or yesterday. Days are counted as whole numbers, e.g. days since a fixed date.
    public static func current(days: Set<Int>, today: Int) -> Int {
        var day = days.contains(today) ? today : today - 1
        var count = 0
        while days.contains(day) {
            count += 1
            day -= 1
        }
        return count
    }

    public static func longest(days: Set<Int>) -> Int {
        var best = 0
        for day in days where !days.contains(day - 1) {
            var length = 1
            while days.contains(day + length) { length += 1 }
            best = max(best, length)
        }
        return best
    }
}

// MARK: - Achievements

public struct AchievementStats: Equatable, Sendable {
    public var focusSessions = 0
    public var completedTopics = 0
    public var studyMinutes = 0
    public var longestStreak = 0
    public var mocks = 0
    public var pastPapers = 0
    public var bestGymWeek = 0
    public var finishedBusinessProjects = 0
    public var finishedGoals = 0
    public var challengeDay = 0

    public init() {}
}

public struct AchievementDefinition: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
    public var icon: String
    public var coins: Int
}

public enum AchievementCatalog {
    public static let all: [AchievementDefinition] = [
        .init(id: "first-focus", title: "First Focus Session", detail: "Finish a timed focus session.", icon: "timer", coins: 20),
        .init(id: "first-topic", title: "First Completed Topic", detail: "Complete a syllabus topic.", icon: "book.closed.fill", coins: 20),
        .init(id: "streak-7", title: "Seven-Day Consistency", detail: "Study on seven days in a row.", icon: "flame.fill", coins: 50),
        .init(id: "streak-30", title: "Thirty-Day Consistency", detail: "Study on thirty days in a row.", icon: "flame.circle.fill", coins: 150),
        .init(id: "first-paper", title: "First Past Paper", detail: "Record a past-paper result.", icon: "doc.text.fill", coins: 20),
        .init(id: "first-mock", title: "First Mock Examination", detail: "Record a mock exam result.", icon: "checkmark.seal.fill", coins: 30),
        .init(id: "gym-4", title: "Four Gym Sessions", detail: "Work out four times in one week.", icon: "figure.strengthtraining.traditional", coins: 40),
        .init(id: "first-business-project", title: "First Completed Business Project", detail: "Finish a business project.", icon: "briefcase.fill", coins: 50),
        .init(id: "first-goal", title: "First Goal Achieved", detail: "Complete a long-term goal.", icon: "flag.checkered", coins: 100),
        .init(id: "day-30", title: "Thirty Days In", detail: "Reach day 30 of the challenge.", icon: "calendar", coins: 50),
        .init(id: "hours-100", title: "100 Study Hours", detail: "Log 100 hours of study.", icon: "clock.fill", coins: 100),
        .init(id: "hours-500", title: "500 Study Hours", detail: "Log 500 hours of study.", icon: "clock.badge.checkmark.fill", coins: 250),
        .init(id: "hours-1000", title: "1,000 Study Hours", detail: "Log 1,000 hours of study.", icon: "star.fill", coins: 400),
        .init(id: "hours-3000", title: "3,000 Study Hours", detail: "Log 3,000 hours of study.", icon: "star.circle.fill", coins: 800),
        .init(id: "hours-6000", title: "6,000 Study Hours", detail: "Log 6,000 hours of study.", icon: "crown.fill", coins: 1500)
    ]

    public static func earned(_ stats: AchievementStats) -> Set<String> {
        var ids: Set<String> = []
        if stats.focusSessions >= 1 { ids.insert("first-focus") }
        if stats.completedTopics >= 1 { ids.insert("first-topic") }
        if stats.longestStreak >= 7 { ids.insert("streak-7") }
        if stats.longestStreak >= 30 { ids.insert("streak-30") }
        if stats.pastPapers >= 1 { ids.insert("first-paper") }
        if stats.mocks >= 1 { ids.insert("first-mock") }
        if stats.bestGymWeek >= 4 { ids.insert("gym-4") }
        if stats.finishedBusinessProjects >= 1 { ids.insert("first-business-project") }
        if stats.finishedGoals >= 1 { ids.insert("first-goal") }
        if stats.challengeDay >= 30 { ids.insert("day-30") }
        for hours in [100, 500, 1000, 3000, 6000] where stats.studyMinutes >= hours * 60 {
            ids.insert("hours-\(hours)")
        }
        return ids
    }

    public static func definition(_ id: String) -> AchievementDefinition? { all.first { $0.id == id } }
}

public enum Coins {
    /// One coin per 10 XP, plus achievement coins, minus what has been spent. Never below zero.
    public static func balance(xp: Int, achievementCoins: Int, spent: Int) -> Int {
        max(0, max(xp, 0) / 10 + achievementCoins - spent)
    }
}
