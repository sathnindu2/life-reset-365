import Foundation

public enum LessonStatus: String, CaseIterable, Codable, Sendable {
    case notStarted, learning, practising, needsRevision, completed, mastered

    public var label: String {
        switch self {
        case .notStarted: return "Not started"
        case .learning: return "Learning"
        case .practising: return "Practising"
        case .needsRevision: return "Needs revision"
        case .completed: return "Completed"
        case .mastered: return "Mastered"
        }
    }

    /// Rough share of the lesson done, used only when a lesson has no syllabus topics.
    public var progress: Double {
        switch self {
        case .notStarted: return 0
        case .learning: return 0.25
        case .practising: return 0.5
        case .needsRevision: return 0.6
        case .completed: return 0.9
        case .mastered: return 1
        }
    }
}

public struct AssessmentRecord: Equatable, Sendable {
    public var percent: Double
    public var date: Date
    public var isFollowUp: Bool

    public init(percent: Double, date: Date, isFollowUp: Bool) {
        self.percent = percent
        self.date = date
        self.isFollowUp = isFollowUp
    }
}

public struct MasteryItem: Equatable, Sendable {
    public var label: String
    public var done: Bool
}

public struct MasteryCheck: Equatable, Sendable {
    public var items: [MasteryItem]
    /// The most recent assessment was below the pass mark.
    public var failedLatest: Bool
    public var isMastered: Bool { items.allSatisfy { $0.done } }
}

public enum Mastery {
    public static let passMark = 80.0
    /// A follow-up must come at least this long after the passing assessment, to check retention.
    public static let retentionDays = 7

    public static func check(theoryDone: Bool, exercisesDone: Bool, mistakesReviewed: Bool,
                             assessments: [AssessmentRecord], calendar: Calendar = .current) -> MasteryCheck {
        let sorted = assessments.sorted { $0.date < $1.date }
        let firstPass = sorted.first { !$0.isFollowUp && $0.percent >= passMark }
        var retained = false
        if let firstPass {
            let earliest = calendar.date(byAdding: .day, value: retentionDays, to: firstPass.date) ?? firstPass.date
            retained = sorted.contains { $0.isFollowUp && $0.percent >= passMark && $0.date >= earliest }
        }
        let items = [
            MasteryItem(label: "Theory completed", done: theoryDone),
            MasteryItem(label: "Exercises completed", done: exercisesDone),
            MasteryItem(label: "Topic assessment of \(Int(passMark))% or more", done: firstPass != nil),
            MasteryItem(label: "Mistakes reviewed and corrected", done: mistakesReviewed),
            MasteryItem(label: "Follow-up assessment of \(Int(passMark))% or more, \(retentionDays)+ days later", done: retained)
        ]
        let failed = (sorted.last?.percent ?? 100) < passMark
        return MasteryCheck(items: items, failedLatest: failed)
    }

    /// The status after recording an assessment. Below the pass mark always means Needs revision.
    public static func status(after percent: Double, current: LessonStatus) -> LessonStatus {
        if percent < passMark { return .needsRevision }
        switch current {
        case .notStarted, .learning, .needsRevision: return .practising
        default: return current
        }
    }
}

public enum StageState: String, Sendable {
    case completed, active, locked
}

public enum Progression {
    /// A content lesson counts only once mastered. A practice lesson counts once completed.
    public static func isSatisfied(_ status: LessonStatus, isPractice: Bool) -> Bool {
        isPractice ? (status == .completed || status == .mastered) : status == .mastered
    }

    /// Stages unlock strictly in order: the first unfinished stage is active and every later one is locked.
    /// Hours studied play no part.
    public static func states(completed: [Bool]) -> [StageState] {
        let active = completed.firstIndex(of: false) ?? completed.count
        return completed.indices.map { index in
            index < active ? .completed : index == active ? .active : .locked
        }
    }
}

public struct HourBudget: Equatable, Sendable {
    public var allocated: Double
    public var spent: Double

    public init(allocated: Double, spent: Double) {
        self.allocated = allocated
        self.spent = spent
    }

    /// Can go below zero when a lesson runs over. Unused hours are never moved elsewhere automatically.
    public var remaining: Double { allocated - spent }
    public var progress: Double { allocated > 0 ? min(1, spent / allocated) : 0 }

    /// Hours a day needed to use the rest of the budget in `days`. Nil when nothing is left or no days remain.
    public func perDay(days: Int) -> Double? {
        guard remaining > 0, days > 0 else { return nil }
        return remaining / Double(days)
    }
}
