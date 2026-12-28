import Foundation
import LifeResetCore
import SwiftData

// MARK: - Enums stored as raw strings

enum TopicStatus: String, CaseIterable, Identifiable {
    case notStarted, learning, completed, needsRevision, strong
    var id: String { rawValue }

    var label: String {
        switch self {
        case .notStarted: return "Not started"
        case .learning: return "Learning"
        case .completed: return "Completed"
        case .needsRevision: return "Needs revision"
        case .strong: return "Strong understanding"
        }
    }

    var icon: String {
        switch self {
        case .notStarted: return "circle"
        case .learning: return "circle.lefthalf.filled"
        case .completed: return "checkmark.circle.fill"
        case .needsRevision: return "exclamationmark.circle.fill"
        case .strong: return "star.circle.fill"
        }
    }

    var countsAsCompleted: Bool {
        switch self {
        case .notStarted, .learning: return false
        default: return true
        }
    }
}

enum PaperKind: String, CaseIterable, Identifiable {
    case pastPaper, mock, schoolTest
    var id: String { rawValue }

    var label: String {
        switch self {
        case .pastPaper: return "Past paper"
        case .mock: return "Mock exam"
        case .schoolTest: return "School or class test"
        }
    }
}

enum HabitFrequency: String, CaseIterable, Identifiable {
    case daily, weekly, days, fortnightly
    var id: String { rawValue }
    var label: String {
        switch self {
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        case .days: return "On set days"
        case .fortnightly: return "Every 2 weeks"
        }
    }
}

/// One weekly upkeep item done, such as a full past paper after a subject's 30 days.
@Model
final class UpkeepLog {
    var targetID: String = ""
    var date: Date = Date.now
    var note: String = ""

    init(targetID: String, date: Date, note: String = "") {
        self.targetID = targetID
        self.date = date
        self.note = note
    }
}

enum GoalCategory: String, CaseIterable, Identifiable {
    case academic, business, fitness, skills, habits, personal
    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .academic: return "graduationcap.fill"
        case .business: return "briefcase.fill"
        case .fitness: return "figure.run"
        case .skills: return "hammer.fill"
        case .habits: return "repeat"
        case .personal: return "person.fill"
        }
    }

    /// What a goal step becomes in the daily plan.
    var taskCategory: TaskCategory {
        switch self {
        case .academic: return .study
        case .business: return .business
        case .fitness: return .fitness
        case .skills, .habits, .personal: return .personal
        }
    }
}

enum GoalStatus: String, CaseIterable, Identifiable {
    case active, paused, completed, archived
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum MilestoneLevel: String, CaseIterable, Identifiable {
    case year, quarter, month, week, day
    var id: String { rawValue }

    var label: String {
        switch self {
        case .year: return "Yearly objective"
        case .quarter: return "Quarterly milestone"
        case .month: return "Monthly milestone"
        case .week: return "Weekly milestone"
        case .day: return "Daily task"
        }
    }
}

enum ActivityKind: String, CaseIterable, Identifiable {
    case task, followUp, marketing, content, sales, project, development
    var id: String { rawValue }

    var label: String {
        switch self {
        case .task: return "Task"
        case .followUp: return "Customer follow-up"
        case .marketing: return "Marketing"
        case .content: return "Content"
        case .sales: return "Sales"
        case .project: return "Project work"
        case .development: return "Business development"
        }
    }

    var icon: String {
        switch self {
        case .task: return "checklist"
        case .followUp: return "person.crop.circle.badge.checkmark"
        case .marketing: return "megaphone.fill"
        case .content: return "camera.fill"
        case .sales: return "cart.fill"
        case .project: return "folder.fill"
        case .development: return "chart.line.uptrend.xyaxis"
        }
    }
}

enum EntertainmentKind: String, CaseIterable, Identifiable {
    case tv, games, video, social, music, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .tv: return "TV and films"
        case .games: return "Games"
        case .video: return "YouTube and videos"
        case .social: return "Social media"
        case .music: return "Music"
        case .other: return "Other"
        }
    }
}

// MARK: - Goals

@Model
final class LongTermGoal {
    var uid: UUID = UUID()
    var title: String = ""
    var details: String = ""
    var categoryRaw: String = GoalCategory.personal.rawValue
    var startDate: Date = Date.now
    var targetDate: Date = Date.now
    var priorityRaw: Int = PriorityLevel.high.rawValue
    var statusRaw: String = GoalStatus.active.rawValue
    var estimatedHours: Int = 0
    var notes: String = ""
    /// Used when the goal has no milestones.
    var manualProgress: Double = 0
    var createdAt: Date = Date.now
    var completedAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \GoalMilestone.goal) var milestones: [GoalMilestone] = []
    @Relationship(deleteRule: .cascade, inverse: \GoalCheckIn.goal) var checkIns: [GoalCheckIn] = []

    init(title: String, category: GoalCategory, targetDate: Date) {
        self.title = title
        self.categoryRaw = category.rawValue
        self.targetDate = targetDate
    }

    var category: GoalCategory { GoalCategory(rawValue: categoryRaw) ?? .personal }
    var status: GoalStatus { GoalStatus(rawValue: statusRaw) ?? .active }
    var priority: PriorityLevel { PriorityLevel(rawValue: priorityRaw) ?? .medium }
    var sortedMilestones: [GoalMilestone] { milestones.sorted { ($0.due, $0.order) < ($1.due, $1.order) } }

    var progress: Double {
        if status == .completed { return 1 }
        guard !milestones.isEmpty else { return min(1, max(0, manualProgress)) }
        return Double(milestones.filter { $0.isDone }.count) / Double(milestones.count)
    }

    /// Share of the time between start and target that has passed.
    var expectedProgress: Double {
        let total = targetDate.timeIntervalSince(startDate)
        guard total > 0 else { return 1 }
        return min(1, max(0, Date.now.timeIntervalSince(startDate) / total))
    }

    var isBehind: Bool { status == .active && expectedProgress - progress > 0.1 }
}

@Model
final class GoalMilestone {
    var uid: UUID = UUID()
    var title: String = ""
    var levelRaw: String = MilestoneLevel.month.rawValue
    var due: Date = Date.now
    var minutes: Int = 60
    var order: Int = 0
    var isDone: Bool = false
    var doneAt: Date?
    var goal: LongTermGoal?

    init(title: String, level: MilestoneLevel, due: Date, minutes: Int, order: Int) {
        self.title = title
        self.levelRaw = level.rawValue
        self.due = due
        self.minutes = minutes
        self.order = order
    }

    var level: MilestoneLevel { MilestoneLevel(rawValue: levelRaw) ?? .month }
}

@Model
final class GoalCheckIn {
    var date: Date = Date.now
    var progress: Double = 0
    var note: String = ""
    var goal: LongTermGoal?

    init(progress: Double, note: String) {
        self.progress = progress
        self.note = note
    }
}

// MARK: - Business

@Model
final class BusinessActivity {
    var uid: UUID = UUID()
    var title: String = ""
    var kindRaw: String = ActivityKind.task.rawValue
    var due: Date?
    var minutes: Int = 30
    var priorityRaw: Int = PriorityLevel.medium.rawValue
    var customerName: String = ""
    var notes: String = ""
    var isDone: Bool = false
    var doneAt: Date?
    var createdAt: Date = Date.now
    var business: Business?

    init(title: String, kind: ActivityKind, due: Date?, minutes: Int) {
        self.title = title
        self.kindRaw = kind.rawValue
        self.due = due
        self.minutes = minutes
    }

    var kind: ActivityKind { ActivityKind(rawValue: kindRaw) ?? .task }
    var priority: PriorityLevel { PriorityLevel(rawValue: priorityRaw) ?? .medium }
}

@Model
final class Customer {
    var name: String = ""
    var contact: String = ""
    var notes: String = ""
    var nextFollowUp: Date?
    var createdAt: Date = Date.now
    var business: Business?

    init(name: String) { self.name = name }
}

@Model
final class RevenueEntry {
    var date: Date = Date.now
    var amount: Double = 0
    var note: String = ""
    /// Number of sales this entry covers.
    var sales: Int = 1
    var business: Business?

    init(date: Date, amount: Double, note: String, sales: Int) {
        self.date = date
        self.amount = amount
        self.note = note
        self.sales = sales
    }
}

// MARK: - Fitness and lifestyle

@Model
final class ExerciseSet {
    var exercise: String = ""
    var sets: Int = 3
    var reps: Int = 10
    var weightKg: Double = 0
    var order: Int = 0
    var workout: Workout?

    init(exercise: String, sets: Int, reps: Int, weightKg: Double, order: Int) {
        self.exercise = exercise
        self.sets = sets
        self.reps = reps
        self.weightKg = weightKg
        self.order = order
    }
}

/// An entry in your exercise library.
@Model
final class Exercise {
    var name: String = ""
    var group: String = ""
    var isCustom: Bool = true

    init(name: String, group: String, isCustom: Bool) {
        self.name = name
        self.group = group
        self.isCustom = isCustom
    }
}

@Model
final class EntertainmentSession {
    var start: Date = Date.now
    var minutes: Int = 0
    var kindRaw: String = EntertainmentKind.other.rawValue
    var fromTimer: Bool = false

    init(start: Date, minutes: Int, kind: EntertainmentKind, fromTimer: Bool) {
        self.start = start
        self.minutes = minutes
        self.kindRaw = kind.rawValue
        self.fromTimer = fromTimer
    }

    var kind: EntertainmentKind { EntertainmentKind(rawValue: kindRaw) ?? .other }
}

@Model
final class Skill {
    var uid: UUID = UUID()
    var name: String = ""
    var resources: String = ""
    var lessonsDone: Int = 0
    var lessonsTotal: Int = 10
    var projects: String = ""
    var targetDate: Date?
    var notes: String = ""
    var createdAt: Date = Date.now

    init(name: String) { self.name = name }

    var progress: Double { lessonsTotal > 0 ? min(1, Double(lessonsDone) / Double(lessonsTotal)) : 0 }
}

// MARK: - Gamification

@Model
final class Achievement {
    @Attribute(.unique) var key: String = ""
    var unlockedAt: Date = Date.now
    var coins: Int = 0
    var seen: Bool = false

    init(key: String, coins: Int) {
        self.key = key
        self.coins = coins
    }
}

@Model
final class Reward {
    var title: String = ""
    var details: String = ""
    var cost: Int = 100
    var createdAt: Date = Date.now

    init(title: String, details: String, cost: Int) {
        self.title = title
        self.details = details
        self.cost = cost
    }
}

@Model
final class RewardRedemption {
    var date: Date = Date.now
    var title: String = ""
    var cost: Int = 0

    init(title: String, cost: Int) {
        self.title = title
        self.cost = cost
    }
}

// MARK: - Journal and reviews

@Model
final class JournalEntry {
    var date: Date = Date.now
    var title: String = ""
    var content: String = ""
    var category: String = "Reflection"
    var tags: String = ""

    init(date: Date) { self.date = date }

    var tagList: [String] {
        tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// A finished weekly or monthly review. `key` is like "week-2026-12-21" or "month-2026-12".
@Model
final class PeriodReview {
    @Attribute(.unique) var key: String = ""
    var completedAt: Date = Date.now
    var notes: String = ""
    var nextFocus: String = ""

    init(key: String) { self.key = key }
}

@Model
final class ReadinessSnapshot {
    @Attribute(.unique) var day: Date = Date.now
    var value: Int = 0

    init(day: Date, value: Int) {
        self.day = day.startOfDay
        self.value = value
    }
}

// MARK: - Study programme

enum StudyType: String, CaseIterable, Identifiable {
    case theory, practice, revision, pastPaper, assessment, errorCorrection
    var id: String { rawValue }

    var label: String {
        switch self {
        case .theory: return "Theory"
        case .practice: return "Exercises"
        case .revision: return "Revision"
        case .pastPaper: return "Past paper"
        case .assessment: return "Assessment"
        case .errorCorrection: return "Error correction"
        }
    }

    var category: TaskCategory {
        switch self {
        case .theory, .practice, .assessment: return .study
        case .revision, .errorCorrection: return .revision
        case .pastPaper: return .pastPaper
        }
    }
}

@Model
final class LessonAssessment {
    var date: Date = Date.now
    var score: Double = 0
    var outOf: Double = 100
    var isFollowUp: Bool = false
    var notes: String = ""
    var unit: SyllabusUnit?

    init(date: Date, score: Double, outOf: Double, isFollowUp: Bool, notes: String) {
        self.date = date
        self.score = score
        self.outOf = outOf
        self.isFollowUp = isFollowUp
        self.notes = notes
    }

    var percent: Double { outOf > 0 ? score / outOf * 100 : 0 }
}

/// University or tuition lectures. Tracked apart from independent study and never counted in the hour budget.
@Model
final class LectureRecord {
    var date: Date = Date.now
    var subjectName: String = ""
    var minutes: Int = 60
    var topic: String = ""
    var notes: String = ""

    init(date: Date, subjectName: String, minutes: Int, topic: String, notes: String) {
        self.date = date
        self.subjectName = subjectName
        self.minutes = minutes
        self.topic = topic
        self.notes = notes
    }
}

/// A record of every correction to a study session or the hour budget.
@Model
final class AuditEntry {
    var date: Date = Date.now
    var kind: String = ""
    var detail: String = ""
    var reason: String = ""

    init(kind: String, detail: String, reason: String) {
        self.kind = kind
        self.detail = detail
        self.reason = reason
    }
}
