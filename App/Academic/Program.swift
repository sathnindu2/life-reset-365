import Foundation
import LifeResetCore
import SwiftData

/// Your study plan: Accounting in January, Economics in February, Business Studies in March, then revision.
/// Days come from your three daily guides. Dates follow the plan start and any moves you make.
/// The 5,000-hour countdown counts independent study only; hours never open a subject.
@MainActor
enum Program {
    static var defaultStart: Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? Date.now.startOfDay
    }

    static func studyStart(in context: ModelContext) -> Date {
        Records.profile(in: context).studyStartDate ?? defaultStart
    }

    // MARK: Dates

    /// Days since the plan start, after moves. Day 1 of Accounting is 0.
    static func todayOffset(in context: ModelContext, on day: Date = .now) -> Int {
        day.startOfDay.days(since: studyStart(in: context).startOfDay) - Records.profile(in: context).planShiftDays
    }

    static func date(ofOffset offset: Int, in context: ModelContext) -> Date {
        studyStart(in: context).startOfDay.adding(days: offset + Records.profile(in: context).planShiftDays)
    }

    static func date(of lesson: SyllabusUnit, in context: ModelContext) -> Date? {
        lesson.plan.map { date(ofOffset: $0.offset, in: context) }
    }

    /// The plan day on this date, if there is one.
    static func planLesson(on day: Date, in context: ModelContext) -> SyllabusUnit? {
        let offset = todayOffset(in: context, on: day)
        guard let item = CommercePlan.days.first(where: { $0.offset == offset }) else { return nil }
        return subjects(in: context).first { $0.name == item.subject }?.lessons.first { $0.planDay == item.day }
    }

    /// Earlier plan days that still need work, oldest first.
    static func overdue(in context: ModelContext, on day: Date = .now) -> [SyllabusUnit] {
        let offset = todayOffset(in: context, on: day)
        return subjects(in: context).flatMap { $0.lessons }
            .filter { ($0.plan?.offset ?? Int.max) < offset && !$0.isSatisfied }
    }

    /// Minutes the plan asks for on this day: the guide's hours, or your daily target outside the plan.
    static func targetMinutes(on day: Date, in context: ModelContext) -> Int {
        if let lesson = planLesson(on: day, in: context), let plan = lesson.plan {
            return lesson.usedShortDay ? shortDayMinutes(plan) : plan.minutes
        }
        return Records.profile(in: context).studyMinutesTarget
    }

    /// The guides put a short day at 2½ to 4 hours. Below the full day's time, never above it.
    static func shortDayMinutes(_ plan: PlanDay) -> Int {
        plan.shortDay.isEmpty ? plan.minutes : min(plan.minutes, plan.subject == "Accounting" ? 150 : 180)
    }

    // MARK: Stages

    static func subjects(in context: ModelContext) -> [Subject] {
        Records.all(Subject.self, in: context).filter { $0.stageIndex >= 0 }.sorted { $0.stageIndex < $1.stageIndex }
    }

    static func isComplete(_ subject: Subject) -> Bool {
        let lessons = subject.lessons
        return !lessons.isEmpty && lessons.allSatisfy { $0.isSatisfied }
    }

    static func firstOffset(of subject: Subject) -> Int {
        subject.isFinalRevision ? CommercePlan.revisionOffset : (CommercePlan.firstOffset(of: subject.name) ?? 0)
    }

    static func states(in context: ModelContext) -> [(subject: Subject, state: StageState)] {
        let list = subjects(in: context)
        let states = PlanStages.states(complete: list.map(isComplete), firstOffsets: list.map(firstOffset),
                                       todayOffset: todayOffset(in: context))
        return Array(zip(list, states)).map { (subject: $0.0, state: $0.1) }
    }

    /// Nil for subjects outside the plan, which are never locked.
    static func state(of subject: Subject, in context: ModelContext) -> StageState? {
        states(in: context).first { $0.subject == subject }?.state
    }

    static func isLocked(_ subject: Subject, in context: ModelContext) -> Bool {
        state(of: subject, in: context) == .locked
    }

    /// Today's subject: the one whose dates include today, else the earliest open one.
    static func activeSubject(in context: ModelContext) -> Subject? {
        if let today = planLesson(on: .now, in: context)?.subject { return today }
        let open = states(in: context).filter { $0.state == .active }.map { $0.subject }
        let offset = todayOffset(in: context)
        return open.last { firstOffset(of: $0) <= offset } ?? open.first
    }

    /// Subjects you may log study for: open and finished stages, and anything outside the plan.
    static func studySubjects(in context: ModelContext) -> [Subject] {
        let locked = Set(states(in: context).filter { $0.state == .locked }.map { $0.subject.persistentModelID })
        return Records.all(Subject.self, in: context)
            .filter { !locked.contains($0.persistentModelID) }
            .sorted { ($0.stageIndex < 0 ? 100 + $0.order : $0.stageIndex) < ($1.stageIndex < 0 ? 100 + $1.order : $1.stageIndex) }
    }

    /// "Opens on 1 February 2027", for a locked subject.
    static func opensText(_ subject: Subject, in context: ModelContext) -> String {
        "Opens on \(date(ofOffset: firstOffset(of: subject), in: context).formatted(date: .long, time: .omitted)), or earlier once \(blocker(of: subject, in: context) ?? "the subject before it") is finished"
    }

    /// The previous stage's name.
    static func blocker(of subject: Subject, in context: ModelContext) -> String? {
        let list = subjects(in: context)
        guard let index = list.firstIndex(of: subject), index > 0 else { return nil }
        return list[index - 1].name
    }

    // MARK: Lessons

    static func currentLesson(_ subject: Subject) -> SyllabusUnit? {
        subject.lessons.first { !$0.isSatisfied }
    }

    /// Today's plan day when it belongs to this subject, otherwise the first one not done.
    static func suggestedLesson(_ subject: Subject, in context: ModelContext) -> SyllabusUnit? {
        if let today = planLesson(on: .now, in: context), today.subject == subject { return today }
        return currentLesson(subject)
    }

    static func nextLesson(_ subject: Subject) -> SyllabusUnit? {
        let open = subject.lessons.filter { !$0.isSatisfied }
        return open.count > 1 ? open[1] : nil
    }

    static func lesson(_ id: UUID?, in context: ModelContext) -> SyllabusUnit? {
        guard let id else { return nil }
        return Records.all(SyllabusUnit.self, in: context).first { $0.uid == id }
    }

    /// Share of plan days done.
    static func masteryShare(_ subject: Subject) -> Double? {
        let lessons = subject.lessons
        guard !lessons.isEmpty else { return nil }
        return Double(lessons.filter { $0.isSatisfied }.count) / Double(lessons.count)
    }

    // MARK: Hours

    /// Independent study since the start date. Lectures, projects, business, gym and free time are never included.
    static func countedSessions(in context: ModelContext) -> [FocusSession] {
        let start = studyStart(in: context)
        return Records.all(FocusSession.self, in: context).filter { $0.category.isAcademic && $0.start >= start }
    }

    static func budgetHours(in context: ModelContext) -> Double {
        subjects(in: context).reduce(0) { $0 + $1.budgetHours }
    }

    static func minutes(lesson: SyllabusUnit, _ sessions: [FocusSession]) -> Int {
        guard let id = lesson.uid else { return 0 }
        return sessions.filter { $0.lessonID == id }.reduce(0) { $0 + $1.minutes }
    }

    static func minutes(subject: Subject, _ sessions: [FocusSession]) -> Int {
        sessions.filter { $0.subjectName == subject.name }.reduce(0) { $0 + $1.minutes }
    }

    static func budget(lesson: SyllabusUnit, _ sessions: [FocusSession]) -> HourBudget {
        HourBudget(allocated: lesson.allocatedHours, spent: Double(minutes(lesson: lesson, sessions)) / 60)
    }

    static func budget(subject: Subject, _ sessions: [FocusSession]) -> HourBudget {
        HourBudget(allocated: subject.budgetHours, spent: Double(minutes(subject: subject, sessions)) / 60)
    }

    /// The last day of a subject's 30 days, after moves.
    static func targetDate(_ subject: Subject, in context: ModelContext) -> Date? {
        guard !subject.isFinalRevision, let last = CommercePlan.lastOffset(of: subject.name) else { return nil }
        return date(ofOffset: last, in: context)
    }

    static func daysFromStartOrToday(to date: Date, in context: ModelContext) -> Int {
        let from = max(Date.now.startOfDay, studyStart(in: context))
        return date.days(since: from)
    }

    // MARK: Weekly upkeep

    /// Upkeep starts the day after a subject's 30 days end, as each guide says.
    static func upkeep(in context: ModelContext, on day: Date = .now) -> [UpkeepTarget] {
        let offset = todayOffset(in: context, on: day)
        return CommercePlan.upkeep.filter { item in
            (CommercePlan.lastOffset(of: item.subject) ?? .max) < offset
        }
    }

    static func upkeepDone(_ target: UpkeepTarget, inWeekOf day: Date, in context: ModelContext) -> Int {
        let start = day.startOfWeek
        let end = start.adding(days: 7)
        return Records.all(UpkeepLog.self, in: context)
            .filter { $0.targetID == target.id && $0.date >= start && $0.date < end }.count
    }

    // MARK: Changes

    static func audit(_ kind: String, _ detail: String, reason: String = "", in context: ModelContext) {
        context.insert(AuditEntry(kind: kind, detail: detail, reason: reason))
    }

    /// Works a plan day's status out from ticks, scores and study. It is never set by hand.
    static func updatePlanStatus(_ lesson: SyllabusUnit, in context: ModelContext) {
        guard let plan = lesson.plan else { return }
        let studied = minutes(lesson: lesson, Records.all(FocusSession.self, in: context)) > 0
        let status = PlanProgress.status(tasksDone: lesson.planTicks.count, tasksTotal: plan.tasks.count,
                                         scores: plan.scores, got: lesson.planScores,
                                         redone: lesson.mistakesReviewed, studied: studied)
        let key = lesson.uid.map { "lesson-\($0)" }
        if lesson.isSatisfied != Progression.isSatisfied(status, isPractice: true), let key {
            if Progression.isSatisfied(status, isPractice: true) {
                XP.award(.topicCompleted, key: key, note: "\(lesson.subject?.name ?? ""): \(lesson.title)", in: context)
            } else {
                XP.revoke(key, in: context)
            }
        }
        lesson.lessonStatusRaw = status.rawValue
        lesson.masteredAt = status == .mastered ? (lesson.masteredAt ?? .now) : nil
        try? context.save()
        refresh(in: context)
    }

    /// Sets a lesson's status. Plan days work theirs out; other lessons need every mastery check for Mastered.
    @discardableResult
    static func setStatus(_ lesson: SyllabusUnit, _ status: LessonStatus, in context: ModelContext) -> Bool {
        if lesson.plan != nil { return false }
        if status == .mastered && !lesson.isPractice && !lesson.masteryCheck.isMastered { return false }
        lesson.lessonStatusRaw = status.rawValue
        if status == .mastered {
            lesson.masteredAt = .now
            if let id = lesson.uid {
                XP.award(.topicCompleted, key: "lesson-\(id)", note: "Mastered \(lesson.title)", in: context)
            }
        } else {
            lesson.masteredAt = nil
            if let id = lesson.uid { XP.revoke("lesson-\(id)", in: context) }
        }
        try? context.save()
        refresh(in: context)
        return true
    }

    /// Records an assessment on a lesson outside the plan. Below the pass mark puts it into Needs revision.
    static func addAssessment(to lesson: SyllabusUnit, score: Double, outOf: Double, followUp: Bool,
                              date: Date, notes: String, in context: ModelContext) {
        let item = LessonAssessment(date: date, score: score, outOf: outOf, isFollowUp: followUp, notes: notes)
        context.insert(item)
        item.unit = lesson
        if lesson.plan != nil {
            try? context.save()
            return
        }
        let percent = item.percent
        let next = Mastery.status(after: percent, current: lesson.lessonStatus)
        if percent < Mastery.passMark {
            lesson.mistakesReviewed = false
            if lesson.lessonStatus == .mastered, let id = lesson.uid { XP.revoke("lesson-\(id)", in: context) }
            lesson.masteredAt = nil
        }
        lesson.lessonStatusRaw = next.rawValue
        try? context.save()
        if !lesson.isPractice, lesson.masteryCheck.isMastered, lesson.lessonStatus != .mastered {
            setStatus(lesson, .mastered, in: context)
        } else {
            refresh(in: context)
        }
    }

    /// Marks finished stages and pays the stage bonus once. A stage that becomes unfinished again loses it.
    static func refresh(in context: ModelContext) {
        for subject in subjects(in: context) {
            let done = isComplete(subject)
            let key = "stage-\(subject.name)"
            if done && subject.completedAt == nil {
                subject.completedAt = .now
                XP.award(.projectCompleted, key: key, note: "\(subject.name) finished", stat: .intelligence, in: context)
                Feedback.play(.achievement)
            } else if !done && subject.completedAt != nil {
                subject.completedAt = nil
                XP.revoke(key, in: context)
            }
        }
        try? context.save()
    }

    /// First study on a lesson moves it out of Not started.
    static func noteStudy(lessonID: UUID?, in context: ModelContext) {
        guard let lesson = lesson(lessonID, in: context), lesson.lessonStatus == .notStarted else { return }
        if lesson.plan != nil {
            updatePlanStatus(lesson, in: context)
        } else {
            lesson.lessonStatusRaw = LessonStatus.learning.rawValue
            try? context.save()
        }
    }

    /// Moves every remaining date forward (or back) and keeps the order, as the guides say after missed days.
    static func shiftDates(by days: Int, reason: String, in context: ModelContext) {
        guard days != 0 else { return }
        let profile = Records.profile(in: context)
        profile.planShiftDays += days
        audit("Plan dates moved", "\(days > 0 ? "Forward" : "Back") \(abs(days)) day\(abs(days) == 1 ? "" : "s"). Now \(profile.planShiftDays) in total.",
              reason: reason, in: context)
        try? context.save()
    }

    /// Clears every tick, score and status in the plan and puts the dates back. Study sessions are kept.
    static func resetPlanProgress(in context: ModelContext) {
        for subject in subjects(in: context) {
            for lesson in subject.lessons where lesson.plan != nil {
                if let id = lesson.uid { XP.revoke("lesson-\(id)", in: context) }
                lesson.planTicksRaw = ""
                lesson.planScoresRaw = ""
                lesson.usedShortDay = false
                lesson.mistakesReviewed = false
                lesson.masteredAt = nil
                lesson.lessonStatusRaw = LessonStatus.notStarted.rawValue
            }
        }
        for log in Records.all(UpkeepLog.self, in: context) { context.delete(log) }
        Records.profile(in: context).planShiftDays = 0
        audit("Plan progress reset", "Every plan day back to Not started, dates back to the guides.", in: context)
        try? context.save()
        refresh(in: context)
    }

    // MARK: Setup

    /// Adds Accounting, Economics and Business Studies with their 30 days each, and the revision stage.
    /// Existing progress on plan days is kept.
    static func install(in context: ModelContext) {
        let existing = Records.all(Subject.self, in: context)
        let names = CommercePlan.subjects + [CommercePlan.revisionName]
        for (index, name) in names.enumerated() {
            let subject: Subject
            if let found = existing.first(where: { $0.name == name }) {
                subject = found
            } else {
                subject = Subject(name: name, order: index)
                context.insert(subject)
            }
            subject.stageIndex = index
            subject.order = index
            subject.isFinalRevision = name == CommercePlan.revisionName
            subject.targetDays = 0

            if subject.isFinalRevision {
                let have = subject.units.first { $0.isProgramLesson }
                let lesson = have ?? SyllabusUnit(title: "Past papers and weak topics until the exam", order: 0)
                if have == nil {
                    lesson.uid = UUID()
                    lesson.isProgramLesson = true
                    lesson.isPractice = true
                    context.insert(lesson)
                    lesson.subject = subject
                }
                lesson.allocatedHours = CommercePlan.revisionHours
                continue
            }

            for unit in subject.units where unit.planDay == 0 && unit.order < 100 { unit.order += 100 }
            let have = Set(subject.units.map { $0.planDay })
            for day in CommercePlan.days(for: name) where !have.contains(day.day) {
                let lesson = SyllabusUnit(title: "Day \(day.day): \(day.title)", order: day.day - 1)
                lesson.uid = UUID()
                lesson.isProgramLesson = true
                lesson.planDay = day.day
                lesson.isPractice = true
                lesson.allocatedHours = Double(day.minutes) / 60
                context.insert(lesson)
                lesson.subject = subject
            }
        }
        for unit in Records.all(SyllabusUnit.self, in: context) where unit.uid == nil { unit.uid = UUID() }
        try? context.save()
    }
}

/// A finished timer session waiting for its details. Kept on disk so closing the app doesn't lose it.
struct SessionDraft: Codable, Equatable {
    var focus: ActiveFocus
    var measuredMinutes: Int

    private static let key = "pendingSession"

    static func load() -> SessionDraft? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(SessionDraft.self, from: $0) }
    }

    static func store(_ draft: SessionDraft?) {
        UserDefaults.standard.set(draft.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}
