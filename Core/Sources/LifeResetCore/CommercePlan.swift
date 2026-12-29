import Foundation

/// Something the guides say to keep doing every week once a subject's 30 days are over.
public struct UpkeepTarget: Equatable, Sendable, Identifiable {
    public var id: String
    public var subject: String
    public var title: String
    public var perWeek: Int
    /// Rough time for one, from the guide's own timings.
    public var minutes: Int
    public var target: String
}

public extension CommercePlan {
    static func days(for subject: String) -> [PlanDay] { days.filter { $0.subject == subject } }

    static func day(subject: String, number: Int) -> PlanDay? {
        days.first { $0.subject == subject && $0.day == number }
    }

    static func minutes(for subject: String) -> Int { days(for: subject).reduce(0) { $0 + $1.minutes } }
    static var planMinutes: Int { days.reduce(0) { $0 + $1.minutes } }

    static func firstOffset(of subject: String) -> Int? { days(for: subject).map { $0.offset }.min() }
    static func lastOffset(of subject: String) -> Int? { days(for: subject).map { $0.offset }.max() }

    /// The day after the last plan day: 2 April 2027 before any moves.
    static var revisionOffset: Int { (days.map { $0.offset }.max() ?? 0) + 1 }

    /// Hours left for revision after the three 30-day plans, keeping the total.
    /// 1,000 hours fits an exam around August 2027 at about 5 hours a day.
    static var revisionHours: Double { totalHourGoal - Double(planMinutes) / 60 }

    /// From the "After Day 30" advice in each guide.
    static let upkeep: [UpkeepTarget] = [
        UpkeepTarget(id: "acc-paper", subject: "Accounting", title: "One full past paper under time", perWeek: 1,
                     minutes: 310, target: "Aim for 270 of 300 (90%)"),
        UpkeepTarget(id: "acc-p1", subject: "Accounting", title: "20 Paper I questions", perWeek: 2,
                     minutes: 25, target: "70 seconds each"),
        UpkeepTarget(id: "econ-paper", subject: "Economics", title: "One full past paper", perWeek: 1,
                     minutes: 310, target: "Aim for Paper I 46 of 50, Paper II 88 of 100"),
        UpkeepTarget(id: "econ-p1", subject: "Economics", title: "40 wrong Paper I questions", perWeek: 1,
                     minutes: 80, target: "2 minutes each"),
        UpkeepTarget(id: "bs-paper", subject: "Business Studies", title: "One full past paper", perWeek: 1,
                     minutes: 310, target: "Aim for Paper I 47 of 50, Paper II 88 of 100"),
        UpkeepTarget(id: "bs-p1", subject: "Business Studies", title: "40 wrong Paper I questions", perWeek: 1,
                     minutes: 80, target: "2 minutes each")
    ]

    /// Extra advice that applies only in some cases, word for word from the guides.
    static let upkeepNotes: [String: String] = [
        "Accounting": "If Mock 2 was under 85%, repeat Days 15 to 24 for your two weakest topics first.",
        "Economics": "Refresh growth, inflation, policy rate, reserves and debt in the last week before the exam.",
        "Business Studies": "Check tax rates, the policy rate, the reserve ratio, inflation and the minimum wage again in the last week before the exam."
    ]
}

public enum PlanProgress {
    /// True when every score meets its pass mark, false when one doesn't, nil until all are entered.
    public static func passed(_ scores: [PlanScore], got: [Int?]) -> Bool? {
        guard !scores.isEmpty, got.count == scores.count else { return nil }
        var result = true
        for (score, value) in zip(scores, got) {
            guard let value else { return nil }
            if value < score.need { result = false }
        }
        return result
    }

    /// Worked out from what you ticked and scored, never set by hand.
    /// Missing a pass mark means redoing the lost questions next morning, then carrying on, as the guides say.
    public static func status(tasksDone: Int, tasksTotal: Int, scores: [PlanScore], got: [Int?],
                              redone: Bool, studied: Bool) -> LessonStatus {
        let allTicked = tasksTotal > 0 && tasksDone >= tasksTotal
        let started = tasksDone > 0 || studied || got.contains { $0 != nil }
        if scores.isEmpty {
            if allTicked { return .completed }
            return started ? .learning : .notStarted
        }
        switch passed(scores, got: got) {
        case .some(false):
            return redone ? .completed : .needsRevision
        case .some(true):
            if !allTicked && tasksTotal > 0 { return .practising }
            return redone ? .mastered : .completed
        case .none:
            if allTicked { return .practising }
            return started ? .learning : .notStarted
        }
    }
}

public enum PlanStages {
    /// The guides run on dates, so a subject opens on its first day. It can open earlier
    /// once the subject before it is finished. Hours studied play no part.
    public static func states(complete: [Bool], firstOffsets: [Int], todayOffset: Int) -> [StageState] {
        complete.indices.map { index in
            if complete[index] { return .completed }
            // The first subject is always open, so you can start before day 1 if you want to.
            if index == 0 || todayOffset >= firstOffsets[index] { return .active }
            if index > 0 && complete[index - 1] { return .active }
            return .locked
        }
    }
}
