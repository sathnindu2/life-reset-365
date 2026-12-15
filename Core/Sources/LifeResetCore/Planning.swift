import Foundation

// MARK: - Projects

public struct ProjectLoad: Equatable, Sendable {
    /// Minutes to put in the day being planned.
    public var minutesToday: Int
    public var daysAvailable: Int
    /// Minutes that will not fit before the deadline at this daily limit.
    public var shortfall: Int
}

public struct MilestoneSuggestion: Equatable, Sendable {
    public var title: String
    public var minutes: Int
    /// Days after the planned day. Never later than the deadline.
    public var dayOffset: Int
}

public enum ProjectPlanner {
    /// Spreads the remaining work over the days before the deadline. With three or more
    /// days in hand it aims to finish a day early.
    public static func load(remainingMinutes: Int, daysUntilDeadline: Int, maxPerDay: Int) -> ProjectLoad {
        guard remainingMinutes > 0 else { return ProjectLoad(minutesToday: 0, daysAvailable: 0, shortfall: 0) }
        var days = max(1, daysUntilDeadline)
        if days >= 3 { days -= 1 }
        var today = DayTime.roundUp5(Double(remainingMinutes) / Double(days))
        today = min(max(today, 30), remainingMinutes, max(maxPerDay, 0))
        let capacity = max(1, daysUntilDeadline) * max(maxPerDay, 0)
        return ProjectLoad(minutesToday: today, daysAvailable: max(1, daysUntilDeadline),
                           shortfall: max(0, remainingMinutes - capacity))
    }

    /// A starting breakdown the user can edit.
    public static func suggestMilestones(totalMinutes: Int, daysUntilDeadline: Int) -> [MilestoneSuggestion] {
        let last = max(0, daysUntilDeadline - 1)
        let steps: [(String, Double, Double)] = [
            ("Plan and outline", 0.15, 0.15),
            ("Make the first version", 0.55, 0.70),
            ("Review and fix", 0.20, 0.90),
            ("Final check", 0.10, 1.0)
        ]
        return steps.map { title, share, by in
            MilestoneSuggestion(title: title,
                                minutes: max(5, DayTime.roundUp5(Double(totalMinutes) * share)),
                                dayOffset: Int((Double(last) * by).rounded()))
        }
    }

    /// Days before the deadline that get an alert, leaving out any already in the past.
    public static func alertOffsets(daysUntilDeadline: Int) -> [Int] {
        [7, 3, 1, 0].filter { $0 <= daysUntilDeadline }
    }
}

// MARK: - Learning how long things really take

public struct TimeSample: Equatable, Sendable {
    public var category: TaskCategory
    public var estimated: Int
    public var actual: Int

    public init(category: TaskCategory, estimated: Int, actual: Int) {
        self.category = category
        self.estimated = estimated
        self.actual = actual
    }
}

public enum EstimateLearner {
    /// Factor to multiply a new estimate by. Starts at 1 and moves as evidence builds up,
    /// so one unusual day does not distort the plan.
    public static func multiplier(for category: TaskCategory, samples: [TimeSample]) -> Double {
        let relevant = samples.filter { $0.category == category && $0.estimated > 0 && $0.actual > 0 }.suffix(30)
        guard !relevant.isEmpty else { return 1 }
        let estimated = Double(relevant.reduce(0) { $0 + $1.estimated })
        let actual = Double(relevant.reduce(0) { $0 + $1.actual })
        let prior = 180.0
        return min(2, max(0.6, (actual + prior) / (estimated + prior)))
    }

    public static func adjusted(_ minutes: Int, category: TaskCategory, samples: [TimeSample]) -> Int {
        max(5, DayTime.roundUp5(Double(minutes) * multiplier(for: category, samples: samples) - 2.5))
    }
}

// MARK: - Recovery

public struct DaySignal: Equatable, Sendable {
    public var sleepMinutes: Int?
    public var demandingMinutes: Int
    public var rating: Int?

    public init(sleepMinutes: Int?, demandingMinutes: Int, rating: Int?) {
        self.sleepMinutes = sleepMinutes
        self.demandingMinutes = demandingMinutes
        self.rating = rating
    }
}

public enum RecoveryAdvisor {
    /// Reasons to take an easier day. Empty when nothing stands out.
    public static func concerns(lastDays: [DaySignal], age: Int) -> [String] {
        var output: [String] = []
        let target = SleepGuidance.recommendedHours(age: age).lowerBound * 60
        let sleeps = lastDays.compactMap { $0.sleepMinutes }
        let short = sleeps.filter { $0 < target - 30 }.count
        if short >= 3 {
            output.append("You slept under \(target / 60) hours on \(short) of the last \(sleeps.count) logged nights.")
        }
        let heavy = lastDays.filter { $0.demandingMinutes > 540 }.count
        if heavy >= 4 {
            output.append("\(heavy) of the last \(lastDays.count) days had more than 9 hours of work.")
        }
        let ratings = lastDays.compactMap { $0.rating }
        if ratings.count >= 3, ratings.suffix(3).allSatisfy({ $0 <= 2 }) {
            output.append("You rated your last 3 days 2 out of 5 or lower.")
        }
        return output
    }
}
