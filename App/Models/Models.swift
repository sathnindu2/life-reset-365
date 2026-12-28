import Foundation
import LifeResetCore
import SwiftData

// Every property has a default, so later versions can add fields without losing data.
// Enums are stored as raw strings and read through computed properties.
// Times of day are minutes after midnight. `weekdays` is a bit mask: bit 1 is Sunday, bit 7 Saturday.

enum AppSchema {
    static let models: [any PersistentModel.Type] = [
        UserProfile.self, Commitment.self, Business.self,
        Subject.self, SyllabusUnit.self, SyllabusTopic.self, Subtopic.self, PastPaper.self,
        Project.self, ProjectMilestone.self,
        DailyPlan.self, PlanTask.self, FocusSession.self,
        Habit.self, HabitCompletion.self, HydrationEntry.self, SleepRecord.self,
        Workout.self, ScreenTimeRecord.self, DailyReview.self,
        XPTransaction.self, ScoreSnapshot.self,
        LongTermGoal.self, GoalMilestone.self, GoalCheckIn.self,
        BusinessActivity.self, Customer.self, RevenueEntry.self,
        ExerciseSet.self, Exercise.self, EntertainmentSession.self, Skill.self,
        Achievement.self, Reward.self, RewardRedemption.self,
        JournalEntry.self, PeriodReview.self, ReadinessSnapshot.self,
        LessonAssessment.self, LectureRecord.self, AuditEntry.self, UpkeepLog.self
    ]
}

// MARK: - Profile

@Model
final class UserProfile {
    var name: String = ""
    var age: Int = 17
    var startDate: Date?
    var challengeDays: Int = 365
    var examDate: Date?

    var wake: Int = 360
    var bedtime: Int = 1320
    var peakStart: Int = 1080
    var peakEnd: Int = 1260
    var studyMinutesTarget: Int = 180
    var learningMethods: String = ""

    var gymWeekdays: Int = 0
    var gymStart: Int = 1020
    var gymMinutes: Int = 60
    var workoutPlace: String = "Gym"
    var fitnessGoal: String = ""

    var waterTargetML: Int = 3000
    var screenTargetMinutes: Int = 120
    var distractions: String = ""
    var challenges: String = ""

    var remindersOn: Bool = false
    var planningReminder: Int = 1200
    var waterReminders: Bool = true

    var onboardingStep: Int = 0
    var onboardingDone: Bool = false

    // Added in version 0.2
    var configVersion: Int = 0
    var ambition: String = "District Rank"
    var studyHourGoal: Int = 6000
    var gymWeeklyTarget: Int = 4
    var entertainmentMinutes: Int = 90
    var gymExperience: String = ""
    var currentRoutine: String = ""
    var equipment: String = ""
    var exercisePreferences: String = ""
    var recoveryNeeds: String = ""
    var skillsWanted: String = ""
    var habitsWanted: String = ""
    var entertainmentPreferences: String = ""
    var selfCareRoutine: String = ""
    var personalGoals: String = ""
    var improveAreas: String = ""
    var reviewReminders: Bool = true

    // Added in version 0.3: only independent study from this date counts towards the hour budget.
    var studyStartDate: Date?
    // Added in version 0.4: days every plan date has been moved forward, as the guides say when days are missed.
    var planShiftDays: Int = 0

    init() {}

    /// 1 on the first day of the challenge.
    var dayNumber: Int {
        guard let startDate else { return 1 }
        return max(1, Date.now.startOfDay.days(since: startDate) + 1)
    }

    var daysLeft: Int { max(0, challengeDays - dayNumber + 1) }

    var daysToExam: Int? {
        examDate.map { $0.days(since: .now) }
    }

    /// The syllabus should be finished six months before the exam, leaving time for papers and mocks.
    var syllabusDeadline: Date? {
        guard let examDate else { return nil }
        return examDate.adding(days: -180)
    }
}

/// School, tuition or an appointment. Weekly when `date` is nil, otherwise on that date only.
@Model
final class Commitment {
    var uid: UUID = UUID()
    var title: String = ""
    var categoryRaw: String = TaskCategory.lesson.rawValue
    var weekdays: Int = 0
    var date: Date?
    var start: Int = 480
    var end: Int = 540
    var travelMinutes: Int = 0

    init(title: String, category: TaskCategory, weekdays: Int, date: Date? = nil,
         start: Int, end: Int, travelMinutes: Int) {
        self.title = title
        self.categoryRaw = category.rawValue
        self.weekdays = weekdays
        self.date = date
        self.start = start
        self.end = end
        self.travelMinutes = travelMinutes
    }

    var category: TaskCategory { TaskCategory(rawValue: categoryRaw) ?? .lesson }

    func happens(on day: Date) -> Bool {
        if let date { return date.startOfDay == day.startOfDay }
        return Weekdays.contains(weekdays, day: day)
    }
}

@Model
final class Business {
    var name: String = ""
    var offer: String = ""
    var stage: String = "Idea"
    var objective: String = ""
    var monthlyTarget: String = ""
    var category: String = ""
    var details: String = ""
    var notes: String = ""
    var weeklyHours: Int = 5
    var currency: String = "LKR"
    @Relationship(deleteRule: .cascade, inverse: \BusinessActivity.business) var activities: [BusinessActivity] = []
    @Relationship(deleteRule: .cascade, inverse: \Customer.business) var customers: [Customer] = []
    @Relationship(deleteRule: .cascade, inverse: \RevenueEntry.business) var revenue: [RevenueEntry] = []

    init(name: String) { self.name = name }

    var openActivities: [BusinessActivity] {
        activities.filter { !$0.isDone }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
    }
}

// MARK: - Academic

@Model
final class Subject {
    var name: String = ""
    var order: Int = 0
    /// Share of the syllabus already done when the challenge started, 0–1.
    var baseline: Double = 0
    var targetGrade: String = "A"
    var confidence: Int = 3
    var understanding: Int = 3
    var recentMark: Double = -1
    var weakAreas: String = ""
    var resources: String = ""
    var pastPaperExperience: String = ""
    /// Position in the study plan: 0 Accounting, 1 Economics, 2 Business Studies, 3 Revision and past papers. -1 means not in it.
    var stageIndex: Int = -1
    var isFinalRevision: Bool = false
    /// Target length in days from the study start, 0 for none.
    var targetDays: Int = 0
    var completedAt: Date?

    var lessons: [SyllabusUnit] { sortedUnits.filter { $0.isProgramLesson } }
    var budgetHours: Double { lessons.reduce(0) { $0 + $1.allocatedHours } }
    @Relationship(deleteRule: .cascade, inverse: \SyllabusUnit.subject) var units: [SyllabusUnit] = []
    @Relationship(deleteRule: .cascade, inverse: \PastPaper.subject) var papers: [PastPaper] = []

    init(name: String, order: Int) {
        self.name = name
        self.order = order
    }

    var sortedUnits: [SyllabusUnit] { units.sorted { $0.order < $1.order } }
    var topics: [SyllabusTopic] { sortedUnits.flatMap { $0.sortedTopics } }
    var remainingTopics: [SyllabusTopic] { topics.filter { !$0.isCompleted } }

    /// 0–1, or nil before any topics are added.
    var completion: Double? {
        let all = topics
        return all.isEmpty ? nil : Double(all.filter { $0.isCompleted }.count) / Double(all.count)
    }

    var dueRevisions: [SyllabusTopic] {
        let tomorrow = Date.now.startOfDay.adding(days: 1)
        return topics.filter { topic in topic.nextRevision.map { $0 < tomorrow } ?? false }
            .sorted { ($0.nextRevision ?? .distantFuture) < ($1.nextRevision ?? .distantFuture) }
    }

    /// Open topics in study order: high priority first, then syllabus order.
    var nextTopics: [SyllabusTopic] {
        remainingTopics.enumerated().sorted { a, b in
            a.element.priorityRaw == b.element.priorityRaw
                ? a.offset < b.offset : a.element.priorityRaw > b.element.priorityRaw
        }.map { $0.element }
    }
}

@Model
final class SyllabusUnit {
    var title: String = ""
    var order: Int = 0
    var subject: Subject?
    @Relationship(deleteRule: .cascade, inverse: \SyllabusTopic.unit) var topics: [SyllabusTopic] = []

    // Lesson fields, added in version 0.3. A unit is a lesson when `isProgramLesson` is true.
    var uid: UUID?
    var isProgramLesson: Bool = false
    var allocatedHours: Double = 0
    var isPractice: Bool = false
    var lessonStatusRaw: String = LessonStatus.notStarted.rawValue
    var theoryDone: Bool = false
    var exercisesDone: Bool = false
    var mistakesReviewed: Bool = false
    var questionsDone: Int = 0
    var questionsTarget: Int = 0
    var lessonNotes: String = ""
    var masteredAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \LessonAssessment.unit) var assessments: [LessonAssessment] = []

    // Plan day fields, added in version 0.4. The wording comes from `CommercePlan`; only your progress is stored.
    /// Day 1 to 30 of the subject's guide, or 0 when this lesson isn't a plan day.
    var planDay: Int = 0
    /// Indices of ticked tasks, comma separated.
    var planTicksRaw: String = ""
    /// Your scores in the order of the day's pass marks, semicolon separated, empty when not entered.
    var planScoresRaw: String = ""
    var usedShortDay: Bool = false

    var plan: PlanDay? {
        guard planDay > 0, let name = subject?.name else { return nil }
        return CommercePlan.day(subject: name, number: planDay)
    }

    var planTicks: Set<Int> {
        get { Set(planTicksRaw.split(separator: ",").compactMap { Int($0) }) }
        set { planTicksRaw = newValue.sorted().map(String.init).joined(separator: ",") }
    }

    var planScores: [Int?] {
        get {
            let count = plan?.scores.count ?? 0
            var parts = planScoresRaw.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) }
            while parts.count < count { parts.append(nil) }
            return Array(parts.prefix(count))
        }
        set { planScoresRaw = newValue.map { $0.map(String.init) ?? "" }.joined(separator: ";") }
    }

    var lessonStatus: LessonStatus { LessonStatus(rawValue: lessonStatusRaw) ?? .notStarted }
    var isSatisfied: Bool { Progression.isSatisfied(lessonStatus, isPractice: isPractice) }

    var masteryCheck: MasteryCheck {
        Mastery.check(theoryDone: theoryDone, exercisesDone: exercisesDone, mistakesReviewed: mistakesReviewed,
                      assessments: assessments.map { AssessmentRecord(percent: $0.percent, date: $0.date, isFollowUp: $0.isFollowUp) })
    }

    /// Topics completed when the lesson has syllabus topics, otherwise an estimate from its status.
    var completion: Double {
        if lessonStatus == .mastered { return 1 }
        guard !topics.isEmpty else { return lessonStatus.progress }
        return Double(topics.filter { $0.isCompleted }.count) / Double(topics.count)
    }

    init(title: String, order: Int) {
        self.title = title
        self.order = order
    }

    var sortedTopics: [SyllabusTopic] { topics.sorted { $0.order < $1.order } }
}

@Model
final class SyllabusTopic {
    var uid: UUID = UUID()
    var title: String = ""
    var order: Int = 0
    var unit: SyllabusUnit?
    @Relationship(deleteRule: .cascade, inverse: \Subtopic.topic) var subtopics: [Subtopic] = []
    var difficulty: Int = 3
    var understanding: Int = 3
    var priorityRaw: Int = PriorityLevel.medium.rawValue
    var isCompleted: Bool = false
    var completedAt: Date?
    var lastStudied: Date?
    var timesRevised: Int = 0
    var lastRevised: Date?
    var nextRevision: Date?
    var hadMistakes: Bool = false
    var notes: String = ""
    var statusRaw: String = TopicStatus.notStarted.rawValue
    /// True when the topic came from a pasted syllabus document, false when typed in by hand.
    var isImported: Bool = false
    /// Your latest self-marked score when revising, 0–100. Below zero means none recorded.
    var accuracy: Double = -1
    var mistakesSince: Date?

    init(title: String, order: Int) {
        self.title = title
        self.order = order
    }

    /// Topics completed before statuses existed read as completed.
    var status: TopicStatus {
        let stored = TopicStatus(rawValue: statusRaw) ?? .notStarted
        if isCompleted && !stored.countsAsCompleted { return .completed }
        if !isCompleted && stored.countsAsCompleted { return .learning }
        return stored
    }

    var revisionOverdue: Bool {
        guard isCompleted, let next = nextRevision else { return false }
        return next < Date.now.startOfDay
    }

    var sortedSubtopics: [Subtopic] { subtopics.sorted { $0.order < $1.order } }

    func scheduleRevision(from date: Date, daysToExam: Int?) {
        let gap = SpacedRepetition.intervalDays(
            timesRevised: timesRevised, understanding: understanding, difficulty: difficulty,
            hadMistakes: hadMistakes, daysToExam: daysToExam)
        nextRevision = date.startOfDay.adding(days: gap)
    }
}

@Model
final class Subtopic {
    var title: String = ""
    var order: Int = 0
    var isDone: Bool = false
    var topic: SyllabusTopic?

    init(title: String, order: Int) {
        self.title = title
        self.order = order
    }
}

@Model
final class PastPaper {
    var uid: UUID = UUID()
    var title: String = ""
    var date: Date = Date.now
    var marks: Double = 0
    var outOf: Double = 100
    var minutes: Int = 0
    var weakAreas: String = ""
    var subject: Subject?
    var kindRaw: String = PaperKind.pastPaper.rawValue
    var year: Int = 0
    var paperType: String = ""
    var questionsDone: Int = 0
    var questionsTotal: Int = 0
    var mistakes: String = ""
    var ranOutOfTime: Bool = false
    var weakTopicIDs: [UUID] = []

    var kind: PaperKind { PaperKind(rawValue: kindRaw) ?? .pastPaper }

    init(title: String, date: Date, marks: Double, outOf: Double, minutes: Int, weakAreas: String) {
        self.title = title
        self.date = date
        self.marks = marks
        self.outOf = outOf
        self.minutes = minutes
        self.weakAreas = weakAreas
    }

    var percent: Double { outOf > 0 ? marks / outOf * 100 : 0 }
}

// MARK: - Projects

enum ProjectKind: String, CaseIterable, Identifiable {
    case assignment, report, presentation, programming, research, academic, business, personal
    var id: String { rawValue }

    var label: String {
        switch self {
        case .academic: return "Other school work"
        default: return rawValue.capitalized
        }
    }

    var isSchoolWork: Bool { self != .business && self != .personal }
}

@Model
final class Project {
    var uid: UUID = UUID()
    var title: String = ""
    var details: String = ""
    var deadline: Date = Date.now
    var priorityRaw: Int = PriorityLevel.high.rawValue
    var kindRaw: String = ProjectKind.academic.rawValue
    var estimatedMinutes: Int = 120
    /// Work done before the project was added here.
    var priorMinutes: Int = 0
    /// `priorMinutes` plus every logged session. Kept up to date by `TaskActions.syncProject`.
    var workedMinutes: Int = 0
    var isDone: Bool = false
    var completedAt: Date?
    /// Another project that has to be finished first.
    var dependsOn: UUID?
    @Relationship(deleteRule: .cascade, inverse: \ProjectMilestone.project) var milestones: [ProjectMilestone] = []

    init(title: String, deadline: Date, estimatedMinutes: Int) {
        self.title = title
        self.deadline = deadline
        self.estimatedMinutes = estimatedMinutes
    }

    var priority: PriorityLevel { PriorityLevel(rawValue: priorityRaw) ?? .medium }
    var kind: ProjectKind { ProjectKind(rawValue: kindRaw) ?? .personal }
    var sortedMilestones: [ProjectMilestone] { milestones.sorted { $0.order < $1.order } }
    var remainingMinutes: Int { isDone ? 0 : max(0, estimatedMinutes - workedMinutes) }

    var progress: Double {
        if isDone { return 1 }
        return estimatedMinutes > 0 ? min(1, Double(workedMinutes) / Double(estimatedMinutes)) : 0
    }
}

@Model
final class ProjectMilestone {
    var title: String = ""
    var minutes: Int = 30
    var due: Date = Date.now
    var order: Int = 0
    var isDone: Bool = false
    var project: Project?

    init(title: String, minutes: Int, due: Date, order: Int) {
        self.title = title
        self.minutes = minutes
        self.due = due
        self.order = order
    }
}

// MARK: - Daily plan

@Model
final class DailyPlan {
    @Attribute(.unique) var day: Date = Date.now
    var approvedAt: Date = Date.now
    var bedtime: Int = 1320
    var isRecoveryDay: Bool = false
    /// Encoded `PlanAnswers`, so the questionnaire can reopen with what was entered.
    var answers: Data?

    init(day: Date, bedtime: Int, isRecoveryDay: Bool, answers: Data?) {
        self.day = day
        self.bedtime = bedtime
        self.isRecoveryDay = isRecoveryDay
        self.answers = answers
    }
}

enum TaskStatus: String {
    case planned, done, skipped, moved, cancelled
}

@Model
final class PlanTask {
    var uid: UUID = UUID()
    var day: Date = Date.now
    var title: String = ""
    var notes: String = ""
    var categoryRaw: String = TaskCategory.personal.rawValue
    var start: Int = 0
    var end: Int = 0
    var priorityRaw: Int = PriorityLevel.medium.rawValue
    var statusRaw: String = TaskStatus.planned.rawValue
    var isFixed: Bool = false
    /// Where an unfinished task was moved to.
    var movedTo: Date?
    var subjectName: String = ""
    /// The topic or project this block works on.
    var linkedID: UUID?
    var part: Int = 1
    var parts: Int = 1
    /// Why it was skipped, moved or cancelled, if you said.
    var missReason: String = ""
    var lessonID: UUID?

    init(day: Date, title: String, category: TaskCategory, start: Int, end: Int) {
        self.day = day
        self.title = title
        self.categoryRaw = category.rawValue
        self.start = start
        self.end = end
    }

    var category: TaskCategory { TaskCategory(rawValue: categoryRaw) ?? .personal }
    var priority: PriorityLevel { PriorityLevel(rawValue: priorityRaw) ?? .medium }
    var status: TaskStatus {
        get { TaskStatus(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue }
    }
    var minutes: Int { max(0, end - start) }

    /// Meals, breaks and travel are shown in the timetable but are not things to tick off.
    var isTrackable: Bool {
        switch category {
        case .meal, .rest, .travel, .leisure: return false
        default: return true
        }
    }

    func startDate() -> Date { day.startOfDay.addingTimeInterval(TimeInterval(start * 60)) }
    func endDate() -> Date { day.startOfDay.addingTimeInterval(TimeInterval(end * 60)) }
}

/// Time actually worked: from the timer, or from ticking off a block without it.
@Model
final class FocusSession {
    var start: Date = Date.now
    var plannedMinutes: Int = 0
    var minutes: Int = 0
    var categoryRaw: String = TaskCategory.study.rawValue
    var title: String = ""
    var subjectName: String = ""
    var taskID: UUID?
    var linkedID: UUID?
    var fromTimer: Bool = true
    var distractions: Int = 0
    var uid: UUID?
    /// The programme lesson this time was spent on.
    var lessonID: UUID?
    var studyTypeRaw: String = ""
    var notes: String = ""

    init(start: Date, plannedMinutes: Int, minutes: Int, category: TaskCategory, title: String) {
        self.start = start
        self.plannedMinutes = plannedMinutes
        self.minutes = minutes
        self.categoryRaw = category.rawValue
        self.title = title
    }

    var category: TaskCategory { TaskCategory(rawValue: categoryRaw) ?? .study }
}

// MARK: - Daily tracking

@Model
final class Habit {
    var title: String = ""
    var icon: String = "checkmark"
    var order: Int = 0
    var uid: UUID?
    var frequencyRaw: String = HabitFrequency.daily.rawValue
    /// For weekly habits: how many days a week.
    var weeklyTarget: Int = 3
    /// XP for each completion. Below zero uses the app-wide amount.
    var xp: Int = -1
    /// Reminder time in minutes after midnight. Below zero means no reminder.
    var reminder: Int = -1
    var createdAt: Date = Date.now

    // Added in version 0.4
    /// For "On set days": the weekdays, as a `Weekdays` mask.
    var daysMask: Int = 0
    /// For "Every 2 weeks": a day it is due. It is due every 14 days from here.
    var anchorDate: Date?
    /// A second reminder time, in minutes after midnight. Below zero means none.
    var secondReminder: Int = -1
    var notes: String = ""

    var frequency: HabitFrequency { HabitFrequency(rawValue: frequencyRaw) ?? .daily }

    /// Whether the habit is meant to be done on this day.
    func isDue(on day: Date) -> Bool {
        switch frequency {
        case .daily, .weekly: return true
        case .days: return Weekdays.contains(daysMask, day: day)
        case .fortnightly:
            guard let anchorDate else { return false }
            let gap = day.startOfDay.days(since: anchorDate.startOfDay)
            return gap % 14 == 0
        }
    }

    /// The next due day from today on, for habits that aren't daily.
    func nextDue(from day: Date = .now) -> Date? {
        let start = day.startOfDay
        for offset in 0..<15 where isDue(on: start.adding(days: offset)) {
            return start.adding(days: offset)
        }
        return nil
    }

    /// Text such as "Mon, Tue, Thu, Fri" or "Every 2 weeks, next Sun 3 Jan".
    var scheduleText: String {
        switch frequency {
        case .daily: return "Daily"
        case .weekly: return "\(weeklyTarget)× a week"
        case .days: return Weekdays.text(daysMask)
        case .fortnightly:
            return "Every 2 weeks" + (nextDue().map { ", next \($0.formatted(.dateTime.weekday(.abbreviated).day().month()))" } ?? "")
        }
    }

    func count(inWeekOf day: Date) -> Int {
        let start = day.startOfWeek
        let end = start.adding(days: 7)
        return Set(completions.map { $0.day }.filter { $0 >= start && $0 < end }).count
    }

    /// Weeks in a row the weekly target was met, counting this week only once it is met.
    var weeklyStreak: Int {
        var week = Date.now.startOfWeek
        if count(inWeekOf: week) < weeklyTarget { week = week.adding(days: -7) }
        var streak = 0
        while count(inWeekOf: week) >= weeklyTarget, streak < 520 {
            streak += 1
            week = week.adding(days: -7)
        }
        return streak
    }
    @Relationship(deleteRule: .cascade, inverse: \HabitCompletion.habit) var completions: [HabitCompletion] = []

    init(title: String, icon: String, order: Int) {
        self.title = title
        self.icon = icon
        self.order = order
    }

    func isDone(on day: Date) -> Bool {
        completions.contains { $0.day == day.startOfDay }
    }

    /// Consecutive days up to today. A day still in progress does not break the streak.
    var streak: Int {
        let days = Set(completions.map { $0.day })
        var day = Date.now.startOfDay
        if !days.contains(day) { day = day.adding(days: -1) }
        var count = 0
        var looked = 0
        // Days the habit isn't due are skipped, so a twice-a-month habit keeps its streak.
        while looked < 800 {
            looked += 1
            if !isDue(on: day) {
                day = day.adding(days: -1)
                continue
            }
            guard days.contains(day) else { break }
            count += 1
            day = day.adding(days: -1)
        }
        return count
    }
}

@Model
final class HabitCompletion {
    var day: Date = Date.now
    var habit: Habit?
    init(day: Date) { self.day = day.startOfDay }
}

@Model
final class HydrationEntry {
    var date: Date = Date.now
    var ml: Int = 250
    init(ml: Int) { self.ml = ml }
}

@Model
final class SleepRecord {
    /// The morning you woke up.
    @Attribute(.unique) var day: Date = Date.now
    var bedtime: Int = 1320
    var wake: Int = 360

    init(day: Date, bedtime: Int, wake: Int) {
        self.day = day.startOfDay
        self.bedtime = bedtime
        self.wake = wake
    }

    var minutes: Int { max(0, SleepGuidance.minutesAsleep(bedtime: bedtime, wake: wake)) }
}

@Model
final class Workout {
    var date: Date = Date.now
    var title: String = ""
    var minutes: Int = 60
    var exercises: String = ""
    var taskID: UUID?
    var notes: String = ""
    @Relationship(deleteRule: .cascade, inverse: \ExerciseSet.workout) var sets: [ExerciseSet] = []

    var sortedSets: [ExerciseSet] { sets.sorted { $0.order < $1.order } }

    init(date: Date, title: String, minutes: Int, exercises: String) {
        self.date = date
        self.title = title
        self.minutes = minutes
        self.exercises = exercises
    }
}

@Model
final class ScreenTimeRecord {
    @Attribute(.unique) var day: Date = Date.now
    var minutes: Int = 0

    init(day: Date, minutes: Int) {
        self.day = day.startOfDay
        self.minutes = minutes
    }
}

@Model
final class DailyReview {
    @Attribute(.unique) var day: Date = Date.now
    var rating: Int = 3
    var blockers: String = ""
    var wins: String = ""
    var improve: String = ""

    init(day: Date) { self.day = day.startOfDay }
}

// MARK: - Progress

@Model
final class XPTransaction {
    /// Names the thing that earned the XP. Being unique, it stops the same thing paying twice.
    @Attribute(.unique) var key: String = ""
    var date: Date = Date.now
    var amount: Int = 0
    var reasonRaw: String = ""
    var statRaw: String = ""
    var note: String = ""

    init(key: String, date: Date, amount: Int, reason: XPReason, stat: CharacterStat, note: String) {
        self.key = key
        self.date = date
        self.amount = amount
        self.reasonRaw = reason.rawValue
        self.statRaw = stat.rawValue
        self.note = note
    }

    var reason: XPReason? { XPReason(rawValue: reasonRaw) }
}

/// One Life Score per day, for the trend chart and the rank.
@Model
final class ScoreSnapshot {
    @Attribute(.unique) var day: Date = Date.now
    var value: Int = 0

    init(day: Date, value: Int) {
        self.day = day.startOfDay
        self.value = value
    }
}
