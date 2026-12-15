import Foundation
import LifeResetCore
import SwiftData

/// What happens when something is ticked off, undone or moved.
@MainActor
enum TaskActions {

    // MARK: Timetable blocks

    static func complete(_ task: PlanTask, in context: ModelContext) {
        guard task.isTrackable, task.status != .done else { return }
        task.status = .done

        let taskID = task.uid
        let hasTimer = Records.all(FocusSession.self, in: context).contains { $0.taskID == taskID && $0.fromTimer }
        if task.category.isDemanding, !task.isFixed, !hasTimer {
            let session = FocusSession(start: task.startDate(), plannedMinutes: task.minutes, minutes: task.minutes,
                                       category: task.category, title: task.title)
            session.fromTimer = false
            session.taskID = task.uid
            session.linkedID = task.linkedID
            session.subjectName = task.subjectName
            context.insert(session)
        }
        if task.category == .fitness {
            let workout = Workout(date: task.startDate(), title: task.title, minutes: task.minutes, exercises: task.notes)
            workout.taskID = task.uid
            context.insert(workout)
            XP.award(.workout, key: "workout-\(task.day.dayKey)", note: task.title, date: task.day, in: context)
        }
        if let linkedTopic = Self.topic(task.linkedID, in: context) {
            linkedTopic.lastStudied = .now
            if task.category == .revision { markRevised(linkedTopic, in: context) }
        }
        XP.award(.scheduledTask, key: "task-\(task.uid)", note: task.title, date: task.day, in: context)
        if task.category == .business {
            XP.award(.businessTask, key: "business-\(task.uid)", note: task.title, date: task.day, in: context)
        }
        finish(task, in: context)
    }

    static func reopen(_ task: PlanTask, in context: ModelContext) {
        let taskID = task.uid
        for session in Records.all(FocusSession.self, in: context) where session.taskID == taskID && !session.fromTimer {
            context.delete(session)
        }
        for workout in Records.all(Workout.self, in: context) where workout.taskID == taskID {
            context.delete(workout)
            XP.revoke("workout-\(task.day.dayKey)", in: context)
        }
        XP.revoke("task-\(task.uid)", in: context)
        XP.revoke("business-\(task.uid)", in: context)
        task.status = .planned
        task.movedTo = nil
        finish(task, in: context)
    }

    static func skip(_ task: PlanTask, in context: ModelContext) {
        task.status = .skipped
        try? context.save()
    }

    /// The task leaves this day and is offered in the questionnaire for `day`.
    static func move(_ task: PlanTask, to day: Date, in context: ModelContext) {
        task.status = .moved
        task.movedTo = day.startOfDay
        try? context.save()
    }

    /// Keeps the first half where it is and moves the second half to the next day.
    static func splitAcrossDays(_ task: PlanTask, in context: ModelContext) {
        let half = max(5, DayTime.roundUp5(Double(task.minutes) / 2))
        guard task.minutes > half else { return }
        let rest = PlanTask(day: task.day, title: task.title, category: task.category,
                            start: task.start + half, end: task.end)
        rest.notes = task.notes
        rest.priorityRaw = task.priorityRaw
        rest.subjectName = task.subjectName
        rest.linkedID = task.linkedID
        context.insert(rest)
        task.end = task.start + half
        move(rest, to: task.day.adding(days: 1), in: context)
    }

    private static func finish(_ task: PlanTask, in context: ModelContext) {
        try? context.save()
        XP.syncFocus(on: task.day, in: context)
        syncProject(task.linkedID, in: context)
        try? context.save()
    }

    // MARK: Topics

    static func topic(_ id: UUID?, in context: ModelContext) -> SyllabusTopic? {
        guard let id else { return nil }
        let descriptor = FetchDescriptor<SyllabusTopic>(predicate: #Predicate { $0.uid == id })
        return (try? context.fetch(descriptor))?.first
    }

    static func setCompleted(_ topic: SyllabusTopic, _ completed: Bool, in context: ModelContext) {
        topic.isCompleted = completed
        if completed {
            topic.completedAt = .now
            topic.lastStudied = .now
            topic.timesRevised = 0
            topic.lastRevised = nil
            topic.scheduleRevision(from: .now, daysToExam: Records.profile(in: context).daysToExam)
            XP.award(.topicCompleted, key: "topic-\(topic.uid)", note: topic.title, in: context)
        } else {
            topic.completedAt = nil
            topic.nextRevision = nil
            XP.revoke("topic-\(topic.uid)", in: context)
        }
        try? context.save()
    }

    /// Counts at most once a day.
    static func markRevised(_ topic: SyllabusTopic, in context: ModelContext) {
        if let last = topic.lastRevised, last.startOfDay == Date.now.startOfDay { return }
        topic.timesRevised += 1
        topic.lastRevised = .now
        topic.lastStudied = .now
        topic.hadMistakes = false
        topic.scheduleRevision(from: .now, daysToExam: Records.profile(in: context).daysToExam)
        try? context.save()
    }

    // MARK: Projects

    static func syncProject(_ id: UUID?, in context: ModelContext) {
        guard let id else { return }
        let descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.uid == id })
        guard let project = (try? context.fetch(descriptor))?.first else { return }
        let logged = Records.all(FocusSession.self, in: context)
            .filter { $0.linkedID == id }.reduce(0) { $0 + $1.minutes }
        project.workedMinutes = project.priorMinutes + logged
    }

    static func setDone(_ project: Project, _ done: Bool, in context: ModelContext) {
        project.isDone = done
        project.completedAt = done ? .now : nil
        if done {
            let stat: CharacterStat = project.kind == .academic ? .intelligence : .entrepreneur
            XP.award(.projectCompleted, key: "project-\(project.uid)", note: project.title, stat: stat, in: context)
        } else {
            XP.revoke("project-\(project.uid)", in: context)
        }
        try? context.save()
    }

    // MARK: Habits and sleep

    static func toggle(_ habit: Habit, on day: Date, in context: ModelContext) {
        let target = day.startOfDay
        if let existing = habit.completions.first(where: { $0.day == target }) {
            habit.completions.removeAll { $0.day == target }
            context.delete(existing)
        } else {
            let completion = HabitCompletion(day: target)
            context.insert(completion)
            completion.habit = habit
        }
        try? context.save()

        let habits = Records.all(Habit.self, in: context)
        let key = "habits-\(target.dayKey)"
        if !habits.isEmpty, habits.allSatisfy({ $0.isDone(on: target) }) {
            XP.award(.dailyHabits, key: key, date: target, in: context)
        } else {
            XP.revoke(key, in: context)
        }
        try? context.save()
    }

    static func logSleep(day: Date, bedtime: Int, wake: Int, in context: ModelContext) {
        let target = day.startOfDay
        let record: SleepRecord
        if let existing = Records.all(SleepRecord.self, in: context).first(where: { $0.day == target }) {
            existing.bedtime = bedtime
            existing.wake = wake
            record = existing
        } else {
            record = SleepRecord(day: target, bedtime: bedtime, wake: wake)
            context.insert(record)
        }
        let goal = SleepGuidance.recommendedHours(age: Records.profile(in: context).age).lowerBound * 60
        let key = "sleep-\(target.dayKey)"
        if record.minutes >= goal {
            XP.award(.sleepTarget, key: key, date: target, in: context)
        } else {
            XP.revoke(key, in: context)
        }
        try? context.save()
    }
}
