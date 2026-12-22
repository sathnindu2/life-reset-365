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
        let existing = Records.all(FocusSession.self, in: context)
        let hasTimer = existing.contains { $0.taskID == taskID && $0.fromTimer }
        // Time already recorded in this slot, for example by a timer not linked to the task, isn't counted twice.
        let blockStart = task.startDate(), blockEnd = task.endDate()
        let overlaps = existing.contains { session in
            session.category.isAcademic == task.category.isAcademic
                && session.start < blockEnd && blockStart < session.start.addingTimeInterval(Double(session.minutes * 60))
        }
        if task.category.isDemanding, !task.isFixed, !hasTimer, !overlaps {
            let session = FocusSession(start: blockStart, plannedMinutes: task.minutes, minutes: task.minutes,
                                       category: task.category, title: task.title)
            session.uid = UUID()
            session.fromTimer = false
            session.taskID = task.uid
            session.linkedID = task.linkedID
            session.lessonID = task.lessonID
            session.subjectName = task.subjectName
            session.studyTypeRaw = task.category == .revision ? StudyType.revision.rawValue
                : task.category == .pastPaper ? StudyType.pastPaper.rawValue : task.category == .study ? StudyType.theory.rawValue : ""
            context.insert(session)
            Program.noteStudy(lessonID: task.lessonID, in: context)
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
        if let milestone = milestone(task.linkedID, in: context) {
            setMilestone(milestone, done: true, in: context)
        }
        if let activity = activity(task.linkedID, in: context) {
            setActivity(activity, done: true, in: context)
        }
        XP.award(.scheduledTask, key: "task-\(task.uid)", note: task.title, date: task.day, in: context)
        if task.category == .business {
            XP.award(.businessTask, key: "business-\(task.linkedID ?? task.uid)", note: task.title, date: task.day, in: context)
        }
        Feedback.play(.complete)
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
        if let milestone = milestone(task.linkedID, in: context) {
            setMilestone(milestone, done: false, in: context)
        }
        if let activity = activity(task.linkedID, in: context) {
            setActivity(activity, done: false, in: context)
        }
        XP.revoke("task-\(task.uid)", in: context)
        XP.revoke("business-\(task.linkedID ?? task.uid)", in: context)
        task.status = .planned
        task.missReason = ""
        task.movedTo = nil
        finish(task, in: context)
    }

    /// Not done today and not carried over. Missing a task costs no XP.
    static func skip(_ task: PlanTask, reason: String = "", in context: ModelContext) {
        task.status = .skipped
        task.missReason = reason
        try? context.save()
    }

    /// Dropped for good, for example when it is no longer needed.
    static func cancel(_ task: PlanTask, reason: String = "", in context: ModelContext) {
        task.status = .cancelled
        task.missReason = reason
        try? context.save()
    }

    /// The task leaves this day and is offered in the questionnaire for `day`.
    static func move(_ task: PlanTask, to day: Date, reason: String = "", in context: ModelContext) {
        task.status = .moved
        task.movedTo = day.startOfDay
        if !reason.isEmpty { task.missReason = reason }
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

    static func setStatus(_ topic: SyllabusTopic, _ status: TopicStatus, in context: ModelContext) {
        if status.countsAsCompleted != topic.isCompleted {
            setCompleted(topic, status.countsAsCompleted, in: context)
        }
        topic.statusRaw = status.rawValue
        switch status {
        case .learning:
            topic.lastStudied = .now
        case .needsRevision:
            topic.nextRevision = Date.now.startOfDay
        case .strong:
            topic.understanding = max(topic.understanding, 4)
        default:
            break
        }
        try? context.save()
    }

    static func setCompleted(_ topic: SyllabusTopic, _ completed: Bool, in context: ModelContext) {
        topic.isCompleted = completed
        if completed && !(TopicStatus(rawValue: topic.statusRaw)?.countsAsCompleted ?? false) {
            topic.statusRaw = TopicStatus.completed.rawValue
        } else if !completed {
            topic.statusRaw = TopicStatus.learning.rawValue
        }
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

    /// Counts at most once a day. `score` is your own mark for the revision, 0–100.
    static func markRevised(_ topic: SyllabusTopic, score: Double? = nil, in context: ModelContext) {
        if let score { topic.accuracy = min(100, max(0, score)) }
        if let last = topic.lastRevised, last.startOfDay == Date.now.startOfDay {
            try? context.save()
            return
        }
        if topic.status == .needsRevision { topic.statusRaw = TopicStatus.completed.rawValue }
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
            let stat: CharacterStat = project.kind.isSchoolWork ? .intelligence : project.kind == .business ? .entrepreneur : .discipline
            XP.award(.projectCompleted, key: "project-\(project.uid)", note: project.title, stat: stat, in: context)
        } else {
            XP.revoke("project-\(project.uid)", in: context)
        }
        try? context.save()
    }

    // MARK: Goals and business

    static func milestone(_ id: UUID?, in context: ModelContext) -> GoalMilestone? {
        guard let id else { return nil }
        let descriptor = FetchDescriptor<GoalMilestone>(predicate: #Predicate { $0.uid == id })
        return (try? context.fetch(descriptor))?.first
    }

    static func activity(_ id: UUID?, in context: ModelContext) -> BusinessActivity? {
        guard let id else { return nil }
        let descriptor = FetchDescriptor<BusinessActivity>(predicate: #Predicate { $0.uid == id })
        return (try? context.fetch(descriptor))?.first
    }

    static func setMilestone(_ milestone: GoalMilestone, done: Bool, in context: ModelContext) {
        milestone.isDone = done
        milestone.doneAt = done ? .now : nil
        let key = "milestone-\(milestone.uid)"
        if done {
            XP.award(.milestoneDone, key: key, note: milestone.title, in: context)
        } else {
            XP.revoke(key, in: context)
        }
        try? context.save()
    }

    static func setActivity(_ activity: BusinessActivity, done: Bool, in context: ModelContext) {
        activity.isDone = done
        activity.doneAt = done ? .now : nil
        let key = "business-\(activity.uid)"
        if done {
            XP.award(.businessTask, key: key, note: activity.title, in: context)
        } else {
            XP.revoke(key, in: context)
        }
        try? context.save()
    }

    static func setGoal(_ goal: LongTermGoal, status: GoalStatus, in context: ModelContext) {
        goal.statusRaw = status.rawValue
        goal.completedAt = status == .completed ? .now : nil
        let key = "goal-\(goal.uid)"
        if status == .completed {
            let stat: CharacterStat = goal.category == .business ? .entrepreneur
                : goal.category == .fitness ? .strength : goal.category == .academic ? .intelligence : .discipline
            XP.award(.projectCompleted, key: key, note: goal.title, stat: stat, in: context)
        } else {
            XP.revoke(key, in: context)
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

        if habit.uid == nil { habit.uid = UUID() }
        let key = "habit-\(habit.uid?.uuidString ?? habit.title)-\(target.dayKey)"
        if habit.isDone(on: target) {
            XP.award(.habitDone, key: key, note: habit.title, date: target,
                     amount: habit.xp >= 0 ? habit.xp : nil, in: context)
            Feedback.play(.complete)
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
