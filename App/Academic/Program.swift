import Foundation
import LifeResetCore
import SwiftData

/// The 5,000-hour programme: stage order, locks, lesson budgets and counted hours.
/// Everything is worked out from stored records; hours never unlock a subject.
@MainActor
enum Program {
    static var defaultStart: Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? Date.now.startOfDay
    }

    static func studyStart(in context: ModelContext) -> Date {
        Records.profile(in: context).studyStartDate ?? defaultStart
    }

    // MARK: Stages

    static func subjects(in context: ModelContext) -> [Subject] {
        Records.all(Subject.self, in: context).filter { $0.stageIndex >= 0 }.sorted { $0.stageIndex < $1.stageIndex }
    }

    static func isComplete(_ subject: Subject) -> Bool {
        let lessons = subject.lessons
        return !lessons.isEmpty && lessons.allSatisfy { $0.isSatisfied }
    }

    static func states(in context: ModelContext) -> [(subject: Subject, state: StageState)] {
        let list = subjects(in: context)
        let states = Progression.states(completed: list.map(isComplete))
        return Array(zip(list, states)).map { (subject: $0.0, state: $0.1) }
    }

    /// Nil for subjects outside the programme, which are never locked.
    static func state(of subject: Subject, in context: ModelContext) -> StageState? {
        states(in: context).first { $0.subject == subject }?.state
    }

    static func isLocked(_ subject: Subject, in context: ModelContext) -> Bool {
        state(of: subject, in: context) == .locked
    }

    static func activeSubject(in context: ModelContext) -> Subject? {
        states(in: context).first { $0.state == .active }?.subject
    }

    /// Subjects you may log study for: finished stages (for revision), the active stage, and anything outside the programme.
    static func studySubjects(in context: ModelContext) -> [Subject] {
        let locked = Set(states(in: context).filter { $0.state == .locked }.map { $0.subject.persistentModelID })
        return Records.all(Subject.self, in: context)
            .filter { !locked.contains($0.persistentModelID) }
            .sorted { ($0.stageIndex < 0 ? 100 + $0.order : $0.stageIndex) < ($1.stageIndex < 0 ? 100 + $1.order : $1.stageIndex) }
    }

    /// The previous stage's name, for "Unlocks after …".
    static func blocker(of subject: Subject, in context: ModelContext) -> String? {
        let list = subjects(in: context)
        guard let index = list.firstIndex(of: subject), index > 0 else { return nil }
        return list[index - 1].name
    }

    // MARK: Lessons

    static func currentLesson(_ subject: Subject) -> SyllabusUnit? {
        subject.lessons.first { !$0.isSatisfied }
    }

    static func nextLesson(_ subject: Subject) -> SyllabusUnit? {
        let open = subject.lessons.filter { !$0.isSatisfied }
        return open.count > 1 ? open[1] : nil
    }

    static func lesson(_ id: UUID?, in context: ModelContext) -> SyllabusUnit? {
        guard let id else { return nil }
        return Records.all(SyllabusUnit.self, in: context).first { $0.uid == id }
    }

    /// Share of content lessons mastered and practice lessons completed.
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

    /// Days from the later of today and the start date to the subject's target, if it has one.
    static func targetDate(_ subject: Subject, in context: ModelContext) -> Date? {
        guard subject.targetDays > 0 else { return nil }
        return studyStart(in: context).adding(days: subject.targetDays)
    }

    static func daysFromStartOrToday(to date: Date, in context: ModelContext) -> Int {
        let from = max(Date.now.startOfDay, studyStart(in: context))
        return date.days(since: from)
    }

    // MARK: Changes

    static func audit(_ kind: String, _ detail: String, reason: String = "", in context: ModelContext) {
        context.insert(AuditEntry(kind: kind, detail: detail, reason: reason))
    }

    /// Sets a lesson's status. Mastered is only accepted once every mastery check is met.
    @discardableResult
    static func setStatus(_ lesson: SyllabusUnit, _ status: LessonStatus, in context: ModelContext) -> Bool {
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

    /// Records an assessment. Below the pass mark puts the lesson into Needs revision.
    static func addAssessment(to lesson: SyllabusUnit, score: Double, outOf: Double, followUp: Bool,
                              date: Date, notes: String, in context: ModelContext) {
        let item = LessonAssessment(date: date, score: score, outOf: outOf, isFollowUp: followUp, notes: notes)
        context.insert(item)
        item.unit = lesson
        let percent = item.percent
        let next = Mastery.status(after: percent, current: lesson.lessonStatus)
        if percent < Mastery.passMark {
            lesson.mistakesReviewed = false
            if lesson.lessonStatus == .mastered, let id = lesson.uid { XP.revoke("lesson-\(id)", in: context) }
            lesson.masteredAt = nil
        }
        lesson.lessonStatusRaw = next.rawValue
        try? context.save()
        // Every requirement met: the lesson is mastered.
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

    /// First study on a lesson moves it from Not started to Learning.
    static func noteStudy(lessonID: UUID?, in context: ModelContext) {
        guard let lesson = lesson(lessonID, in: context), lesson.lessonStatus == .notStarted else { return }
        lesson.lessonStatusRaw = LessonStatus.learning.rawValue
        try? context.save()
    }

    // MARK: Setup

    /// Adds the programme's subjects and lessons with your hour budget and the official syllabus topics.
    /// Existing subjects, topics and progress are kept.
    static func install(in context: ModelContext) {
        let existing = Records.all(Subject.self, in: context)
        for (index, stage) in StudyProgram.stages.enumerated() {
            let subject: Subject
            if let found = existing.first(where: { $0.name == stage.subject }) {
                subject = found
            } else {
                subject = Subject(name: stage.subject, order: index)
                context.insert(subject)
            }
            subject.stageIndex = index
            subject.order = index
            subject.isFinalRevision = stage.isFinalRevision
            subject.targetDays = stage.targetDays

            for unit in subject.units where !unit.isProgramLesson && unit.order < 100 { unit.order += 100 }
            let have = Set(subject.units.filter { $0.isProgramLesson }.map { $0.title })
            for (position, item) in stage.lessons.enumerated() where !have.contains(item.name) {
                let lesson = SyllabusUnit(title: item.name, order: position)
                lesson.uid = UUID()
                lesson.isProgramLesson = true
                lesson.allocatedHours = item.hours
                lesson.isPractice = item.isPractice
                context.insert(lesson)
                lesson.subject = subject
                for (number, name) in item.topics.enumerated() {
                    let topic = SyllabusTopic(title: name, order: number)
                    topic.isImported = true
                    context.insert(topic)
                    topic.unit = lesson
                }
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
