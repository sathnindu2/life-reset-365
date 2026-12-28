import Foundation
import LifeResetCore
import SwiftData

// MARK: - Questionnaire answers

struct StudyChoice: Codable, Identifiable, Equatable {
    var id: String { subject }
    var subject: String
    var minutes: Int
    var modeRaw: String = TaskCategory.study.rawValue
    var topicID: UUID?
    var topicTitle: String = ""
    var goal: String = ""
    var lessonID: UUID?
    var lessonTitle: String = ""

    var mode: TaskCategory { TaskCategory(rawValue: modeRaw) ?? .study }
}

struct RevisionChoice: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var subject: String
    var include: Bool = true
}

struct ProjectChoice: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var minutes: Int
    var daysLeft: Int
    var shortfall: Int
}

struct QuickTask: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var minutes = 30
    var priorityRaw = PriorityLevel.medium.rawValue
    var categoryRaw = TaskCategory.personal.rawValue
    var subject = ""
    var linkedID: UUID?

    var category: TaskCategory { TaskCategory(rawValue: categoryRaw) ?? .personal }
    var priority: PriorityLevel { PriorityLevel(rawValue: priorityRaw) ?? .medium }
}

struct OneOff: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var start = 900
    var end = 960
    var travelMinutes = 0
}

struct PlanAnswers: Codable, Equatable {
    var wake = 360
    var bedtime = 1320
    var study: [StudyChoice] = []
    var revisions: [RevisionChoice] = []
    var projects: [ProjectChoice] = []
    var business: [QuickTask] = []
    var extras: [QuickTask] = []
    var oneOffs: [OneOff] = []
    var gym = false
    var gymStart = 1020
    var gymMinutes = 60
    var gymFocus = ""
    var selfCareMinutes = 20
    var readingMinutes = 0
    var isRecoveryDay = false
    var goalSteps: [GoalStepChoice] = []
    var freeTimeMinutes = 60
}

struct GoalStepChoice: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var goal: String
    var categoryRaw: String
    var minutes: Int
    var due: Date
    var include: Bool

    var category: TaskCategory { TaskCategory(rawValue: categoryRaw) ?? .personal }
}

/// Links a scheduled block back to what it is for.
struct BlockMeta: Equatable {
    var subject = ""
    var linkedID: UUID?
    var notes = ""
    var lessonID: UUID?
}

struct DraftPlan {
    var day: Date
    var result: ScheduleResult
    var meta: [UUID: BlockMeta]
    /// Why the timetable looks the way it does, in plain words.
    var notes: [String] = []
}

// MARK: - Builder

@MainActor
enum PlanBuilder {

    static func savedPlan(for day: Date, in context: ModelContext) -> DailyPlan? {
        let target = day.startOfDay
        let descriptor = FetchDescriptor<DailyPlan>(predicate: #Predicate { $0.day == target })
        return (try? context.fetch(descriptor))?.first
    }

    /// Fills in everything already known, so the questionnaire only needs corrections.
    static func startingAnswers(for day: Date, in context: ModelContext) -> PlanAnswers {
        if let data = savedPlan(for: day, in: context)?.answers,
           var saved = try? JSONDecoder().decode(PlanAnswers.self, from: data) {
            // Pick up anything added since this plan was approved.
            saved.extras += movedTasks(to: day, in: context)
            let listed = Set(saved.projects.map { $0.id })
            saved.projects += projectChoices(for: day, in: context).filter { !listed.contains($0.id) }
            let linked = Set((saved.business + saved.extras).compactMap { $0.linkedID })
            saved.business += businessTasks(for: day, in: context).filter { item in
                item.linkedID.map { !linked.contains($0) } ?? !saved.business.contains { $0.title == item.title }
            }
            let steps = Set(saved.goalSteps.map { $0.id })
            saved.goalSteps += goalSteps(for: day, in: context).filter { !steps.contains($0.id) }
            return saved
        }
        let profile = Records.profile(in: context)
        var answers = PlanAnswers()
        answers.wake = profile.wake
        answers.bedtime = profile.bedtime
        answers.gym = suggestsGym(on: day, profile: profile, in: context)
        answers.freeTimeMinutes = min(profile.entertainmentMinutes, 120)
        answers.gymStart = profile.gymStart
        answers.gymMinutes = profile.gymMinutes

        let subjects = Records.all(Subject.self, in: context).sorted { $0.order < $1.order }
        // The guide's day for this date, with its own hours. Outside the guides, your daily target.
        if let lesson = Program.planLesson(on: day, in: context), let plan = lesson.plan {
            answers.study = [StudyChoice(subject: plan.subject, minutes: Program.targetMinutes(on: day, in: context),
                                         goal: plan.goal, lessonID: lesson.uid, lessonTitle: lesson.title)]
        } else if let active = Program.activeSubject(in: context) {
            let lesson = Program.suggestedLesson(active, in: context)
            let topic = lesson?.sortedTopics.first { !$0.isCompleted }
            answers.study = [StudyChoice(subject: active.name, minutes: profile.studyMinutesTarget,
                                         topicID: topic?.uid, topicTitle: topic?.title ?? "",
                                         lessonID: lesson?.uid, lessonTitle: lesson?.title ?? "")]
        }
        // A missed pass mark: the lost questions are redone the next morning, as the guides say.
        let yesterday = day.startOfDay.adding(days: -1)
        if let missed = Program.planLesson(on: yesterday, in: context), missed.lessonStatus == .needsRevision,
           let plan = missed.plan {
            let redo = "Redo the questions lost on Day \(plan.day)"
            if let index = answers.study.firstIndex(where: { $0.subject == plan.subject }) {
                answers.study[index].minutes += 30
                answers.study[index].goal = answers.study[index].goal.isEmpty ? redo : "\(redo), then \(answers.study[index].goal)"
            } else {
                answers.study.append(StudyChoice(subject: plan.subject, minutes: 30, modeRaw: TaskCategory.revision.rawValue,
                                                 goal: redo, lessonID: missed.uid, lessonTitle: missed.title))
            }
        }

        let dayAfter = day.startOfDay.adding(days: 1)
        answers.revisions = subjects.flatMap { subject in
            subject.topics
                .filter { topic in topic.nextRevision.map { $0 < dayAfter } ?? false }
                .sorted { ($0.nextRevision ?? day) < ($1.nextRevision ?? day) }
                .prefix(2)
                .map { RevisionChoice(id: $0.uid, title: $0.title, subject: subject.name) }
        }
        // Topics that lost marks in a paper or mock come back even before their revision date.
        let listed = Set(answers.revisions.map { $0.id })
        answers.revisions += subjects.compactMap { subject in
            subject.topics.first { $0.hadMistakes && $0.isCompleted && !listed.contains($0.uid) }
                .map { RevisionChoice(id: $0.uid, title: "\($0.title) (weak in a paper)", subject: subject.name) }
        }
        answers.projects = projectChoices(for: day, in: context)
        answers.extras = movedTasks(to: day, in: context)
        answers.business = businessTasks(for: day, in: context)
        answers.goalSteps = goalSteps(for: day, in: context)
        return answers
    }

    /// On a usual training day, or when the weekly target can only be met by training today.
    static func suggestsGym(on day: Date, profile: UserProfile, in context: ModelContext) -> Bool {
        let workouts = Records.all(Workout.self, in: context)
        if workouts.contains(where: { $0.date.startOfDay == day.startOfDay }) { return false }
        if Weekdays.contains(profile.gymWeekdays, day: day) { return true }
        let weekStart = day.startOfWeek
        let done = Set(workouts.filter { $0.date >= weekStart && $0.date < day.startOfDay }.map { $0.date.startOfDay }).count
        let needed = profile.gymWeeklyTarget - done
        let daysLeft = weekStart.adding(days: 7).days(since: day.startOfDay)
        return needed > 0 && needed >= daysLeft
    }

    /// Business activities due by this day, high-priority ones with no date, and customer follow-ups.
    static func businessTasks(for day: Date, in context: ModelContext) -> [QuickTask] {
        let end = day.startOfDay.adding(days: 1)
        var items: [QuickTask] = []
        for activity in Records.all(BusinessActivity.self, in: context) where !activity.isDone {
            let isDue = activity.due.map { $0 < end } ?? (activity.priority >= .high)
            guard isDue else { continue }
            items.append(QuickTask(title: activity.title, minutes: activity.minutes, priorityRaw: activity.priorityRaw,
                                   categoryRaw: TaskCategory.business.rawValue, linkedID: activity.uid))
        }
        for customer in Records.all(Customer.self, in: context) where (customer.nextFollowUp ?? .distantFuture) < end {
            items.append(QuickTask(title: "Follow up with \(customer.name)", minutes: 15,
                                   priorityRaw: PriorityLevel.high.rawValue, categoryRaw: TaskCategory.business.rawValue))
        }
        return items.sorted { $0.priorityRaw > $1.priorityRaw }
    }

    /// Unfinished milestones of active goals due within a week. Those due within two days start switched on.
    static func goalSteps(for day: Date, in context: ModelContext) -> [GoalStepChoice] {
        let horizon = day.startOfDay.adding(days: 7)
        let soon = day.startOfDay.adding(days: 2)
        return Records.all(LongTermGoal.self, in: context)
            .filter { $0.status == .active }
            .flatMap { goal in
                goal.milestones.filter { !$0.isDone && $0.minutes > 0 && $0.due < horizon }.map { milestone in
                    GoalStepChoice(id: milestone.uid, title: milestone.title, goal: goal.title,
                                   categoryRaw: goal.category.taskCategory.rawValue, minutes: min(milestone.minutes, 180),
                                   due: milestone.due, include: milestone.due < soon)
                }
            }
            .sorted { $0.due < $1.due }
            .prefix(5)
            .map { $0 }
    }

    /// Unfinished work that was moved to this day. Projects are left out because their
    /// remaining hours are already counted by `projectChoices`.
    private static func movedTasks(to day: Date, in context: ModelContext) -> [QuickTask] {
        let target = day.startOfDay
        return Records.all(PlanTask.self, in: context)
            .filter { $0.status == .moved && $0.movedTo == target && $0.category != .project }
            .map { task in
                QuickTask(title: task.title, minutes: task.minutes,
                          priorityRaw: max(task.priorityRaw, PriorityLevel.high.rawValue),
                          categoryRaw: task.categoryRaw, subject: task.subjectName, linkedID: task.linkedID)
            }
    }

    static func projectChoices(for day: Date, in context: ModelContext) -> [ProjectChoice] {
        Records.all(Project.self, in: context)
            .filter { !$0.isDone && $0.remainingMinutes > 0 }
            .sorted { $0.deadline < $1.deadline }
            .compactMap { project in
                let daysLeft = project.deadline.days(since: day)
                let load = ProjectPlanner.load(remainingMinutes: project.remainingMinutes,
                                               daysUntilDeadline: daysLeft, maxPerDay: 240)
                guard load.minutesToday > 0 else { return nil }
                return ProjectChoice(id: project.uid, title: project.title, minutes: load.minutesToday,
                                     daysLeft: daysLeft, shortfall: load.shortfall)
            }
    }

    /// Minimum Viable Day: one study block, whatever is due now, one business task, basic care.
    static func reducedForRecovery(_ answers: PlanAnswers) -> PlanAnswers {
        var reduced = answers
        reduced.isRecoveryDay = true
        let main = answers.study.max { $0.minutes < $1.minutes }?.subject
        for index in reduced.study.indices {
            let isMain = reduced.study[index].subject == main
            reduced.study[index].minutes = isMain ? min(45, reduced.study[index].minutes) : 0
        }
        for index in reduced.revisions.indices { reduced.revisions[index].include = false }
        reduced.projects = answers.projects.filter { $0.daysLeft <= 1 }
        reduced.business = Array(answers.business.sorted { $0.priorityRaw > $1.priorityRaw }.prefix(1))
        reduced.extras = answers.extras.filter { $0.priority == .critical }
        reduced.gym = false
        reduced.readingMinutes = 0
        for index in reduced.goalSteps.indices { reduced.goalSteps[index].include = false }
        return reduced
    }

    // MARK: Timetable

    static func draft(for day: Date, answers: PlanAnswers, in context: ModelContext) -> DraftPlan {
        var meta: [UUID: BlockMeta] = [:]
        var tasks: [FlexibleTask] = []
        let samples = timeSamples(in: context)

        func add(_ task: FlexibleTask, _ info: BlockMeta) {
            guard task.minutes > 0 else { return }
            tasks.append(task)
            meta[task.id] = info
        }

        for choice in answers.study {
            let detail = choice.topicTitle.isEmpty ? choice.lessonTitle : choice.topicTitle
            let title = detail.isEmpty ? choice.subject : "\(choice.subject): \(detail)"
            add(FlexibleTask(title: title, category: choice.mode, minutes: choice.minutes, priority: .high),
                BlockMeta(subject: choice.subject, linkedID: choice.topicID, notes: choice.goal, lessonID: choice.lessonID))
        }
        for revision in answers.revisions where revision.include {
            add(FlexibleTask(title: "Revise \(revision.title)", category: .revision, minutes: 20, priority: .medium),
                BlockMeta(subject: revision.subject, linkedID: revision.id))
        }

        // Projects keep their order: one that depends on another unfinished project waits for it.
        let projects = Records.all(Project.self, in: context)
        let open = Set(projects.filter { !$0.isDone }.map { $0.uid })
        for choice in answers.projects {
            guard let project = projects.first(where: { $0.uid == choice.id }), !project.isDone else { continue }
            var blockers: [UUID] = []
            if let blocker = projects.first(where: { $0.uid == project.dependsOn }), open.contains(blocker.uid) {
                // Same-day work is fine only if the first project gets finished that day.
                let planned = answers.projects.first { $0.id == blocker.uid }?.minutes ?? 0
                blockers = [planned >= blocker.remainingMinutes ? blocker.uid : UUID()]
            }
            add(FlexibleTask(id: project.uid, title: project.title, category: .project,
                             minutes: min(EstimateLearner.adjusted(choice.minutes, category: .project, samples: samples), 300),
                             priority: project.priority, dueInDays: choice.daysLeft, dependsOn: blockers),
                BlockMeta(linkedID: project.uid,
                          notes: project.sortedMilestones.first { !$0.isDone }?.title ?? ""))
        }
        for item in answers.business + answers.extras where !item.title.isEmpty {
            let minutes = item.category == .business
                ? EstimateLearner.adjusted(item.minutes, category: .business, samples: samples) : item.minutes
            add(FlexibleTask(title: item.title, category: item.category, minutes: minutes, priority: item.priority),
                BlockMeta(subject: item.subject, linkedID: item.linkedID))
        }
        for step in answers.goalSteps where step.include {
            add(FlexibleTask(title: step.title, category: step.category, minutes: step.minutes, priority: .medium,
                             dueInDays: max(0, step.due.days(since: day))),
                BlockMeta(linkedID: step.id, notes: step.goal))
        }
        if answers.gym {
            let title = answers.gymFocus.isEmpty ? "Workout" : "Workout: \(answers.gymFocus)"
            add(FlexibleTask(title: title, category: .fitness, minutes: answers.gymMinutes,
                             preferredStart: answers.gymStart, canSplit: false),
                BlockMeta(notes: answers.gymFocus))
        }
        let bedtime = answers.bedtime < 720 ? answers.bedtime + DayTime.day : answers.bedtime
        add(FlexibleTask(title: "Self-care", category: .selfCare, minutes: answers.selfCareMinutes,
                         priority: .low, preferredStart: bedtime - 90, canSplit: false), BlockMeta())
        add(FlexibleTask(title: "Reading", category: .personal, minutes: answers.readingMinutes,
                         priority: .low, canSplit: false), BlockMeta())
        add(FlexibleTask(title: "Free time", category: .leisure, minutes: answers.freeTimeMinutes,
                         priority: .low, preferredStart: bedtime - 150, canSplit: false), BlockMeta())

        let oneOffs = answers.oneOffs.filter { !$0.title.isEmpty && $0.end > $0.start }.map {
            FixedBlock(id: $0.id, title: $0.title, category: .appointment,
                       start: $0.start, end: $0.end, travelMinutes: $0.travelMinutes)
        }
        var draft = schedule(day: day, wake: answers.wake, bedtime: answers.bedtime, oneOffs: oneOffs,
                             tasks: tasks, meta: meta, in: context)
        draft.notes = explanations(for: answers, day: day, result: draft.result, in: context)
        return draft
    }

    private static func explanations(for answers: PlanAnswers, day: Date, result: ScheduleResult,
                                     in context: ModelContext) -> [String] {
        var notes: [String] = []
        let profile = Records.profile(in: context)
        if answers.isRecoveryDay {
            notes.append("Recovery day: only the essentials are planned, and nothing is held against you.")
        }
        if let active = Program.activeSubject(in: context) {
            notes.append("Only \(active.name) gets new study: subjects are done in order, and the next one unlocks when every lesson is finished.")
        }
        let study = answers.study.filter { $0.minutes > 0 }.sorted { $0.minutes > $1.minutes }
        if let top = study.first, study.count > 1 {
            let subject = Records.all(Subject.self, in: context).first { $0.name == top.subject }
            let pace = subject.flatMap { Insights.pace(for: $0, profile: profile) }
            let reason = pace.map { $0.status == .slightlyBehind || $0.status == .significantlyBehind ? ", as it is \($0.status.label.lowercased())" : "" } ?? ""
            notes.append("\(top.subject) gets the most study time (\(DayTime.duration(top.minutes)))\(reason).")
        }
        for project in answers.projects where project.minutes > 0 && project.daysLeft <= 2 {
            notes.append("\(project.title) is due \(project.daysLeft <= 0 ? "on this day" : project.daysLeft == 1 ? "the next day" : "in two days"), so \(DayTime.duration(project.minutes)) of it goes in first.")
        }
        let weak = answers.revisions.filter { $0.include && $0.title.hasSuffix("(weak in a paper)") }
        if !weak.isEmpty {
            notes.append("Revision of \(weak.count == 1 ? "a topic" : "\(weak.count) topics") you lost marks on in a paper is included.")
        }
        if answers.gym && !Weekdays.contains(profile.gymWeekdays, day: day) {
            notes.append("A workout is planned because it's needed to reach \(profile.gymWeeklyTarget) sessions this week.")
        }
        let sleep = SleepGuidance.minutesAsleep(bedtime: result.bedtime % DayTime.day, wake: profile.wake)
        notes.append("Bedtime \(DayTime.text(result.bedtime)) keeps \(DayTime.duration(max(0, sleep))) for sleep. Work stops 30 minutes before.")
        if result.demandingMinutes >= 540 {
            notes.append("This is a heavy day (\(DayTime.duration(result.demandingMinutes)) of classes and work). Breaks are kept between blocks.")
        }
        if answers.freeTimeMinutes > 0 {
            notes.append("\(DayTime.duration(answers.freeTimeMinutes)) of free time is kept in the evening.")
        }
        return notes
    }

    /// Fits today's unfinished blocks into the time that is left.
    static func replanToday(in context: ModelContext) -> DraftPlan {
        let today = Date.now.startOfDay
        let open = Records.tasks(on: today, in: context).filter {
            $0.status == .planned && $0.isTrackable && !$0.isFixed
        }
        var merged: [String: FlexibleTask] = [:]
        var order: [String] = []
        var meta: [UUID: BlockMeta] = [:]
        for task in open {
            let key = "\(task.title)|\(task.categoryRaw)"
            if merged[key] != nil {
                merged[key]?.minutes += task.minutes
            } else {
                let item = FlexibleTask(title: task.title, category: task.category, minutes: task.minutes,
                                        priority: task.priority,
                                        canSplit: task.category != .fitness)
                merged[key] = item
                order.append(key)
                meta[item.id] = BlockMeta(subject: task.subjectName, linkedID: task.linkedID, notes: task.notes,
                                          lessonID: task.lessonID)
            }
        }
        let profile = Records.profile(in: context)
        let plan = savedPlan(for: today, in: context)
        let saved = plan?.answers.flatMap { try? JSONDecoder().decode(PlanAnswers.self, from: $0) }
        let oneOffs = (saved?.oneOffs ?? []).filter { !$0.title.isEmpty && $0.end > $0.start }.map {
            FixedBlock(id: $0.id, title: $0.title, category: .appointment,
                       start: $0.start, end: $0.end, travelMinutes: $0.travelMinutes)
        }
        return schedule(day: today, wake: saved?.wake ?? profile.wake, bedtime: plan?.bedtime ?? profile.bedtime,
                        oneOffs: oneOffs, tasks: order.compactMap { merged[$0] }, meta: meta, in: context)
    }

    private static func schedule(day: Date, wake: Int, bedtime: Int, oneOffs: [FixedBlock], tasks: [FlexibleTask],
                                 meta: [UUID: BlockMeta], in context: ModelContext) -> DraftPlan {
        let profile = Records.profile(in: context)
        var meta = meta
        var settings = SchedulerSettings()
        settings.peakStart = profile.peakStart
        settings.peakEnd = profile.peakEnd

        // Blocks already finished on this day stay where they are.
        let finished = Records.tasks(on: day, in: context).filter { $0.status == .done }
        let finishedIDs = Set(finished.compactMap { $0.isFixed ? $0.linkedID : nil })
        var fixed = finished.map {
            FixedBlock(id: $0.uid, title: $0.title, category: $0.category, start: $0.start, end: $0.end)
        }
        for commitment in Records.all(Commitment.self, in: context)
        where commitment.happens(on: day) && !finishedIDs.contains(commitment.uid) {
            fixed.append(FixedBlock(id: commitment.uid, title: commitment.title, category: commitment.category,
                                    start: commitment.start, end: commitment.end,
                                    travelMinutes: commitment.travelMinutes))
            meta[commitment.uid] = BlockMeta(linkedID: commitment.uid)
        }
        fixed += CalendarService.fixedBlocks(on: day)
        for block in oneOffs where !finishedIDs.contains(block.id) {
            fixed.append(block)
            meta[block.id] = BlockMeta(linkedID: block.id)
        }

        var notBefore: Int?
        if day.startOfDay == Date.now.startOfDay {
            let now = DayTime.roundUp5(Double(Date.now.minutesIntoDay))
            notBefore = now
            settings.meals.removeAll { $0.preferredStart < now }
        }
        let request = DayRequest(wake: wake, bedtime: bedtime < 720 ? bedtime + DayTime.day : bedtime,
                                 nextWake: profile.wake, age: profile.age, notBefore: notBefore,
                                 fixed: fixed, tasks: tasks, settings: settings)
        return DraftPlan(day: day.startOfDay, result: Scheduler.plan(request), meta: meta)
    }

    /// Writes the approved timetable. Finished, skipped and moved blocks are kept as history.
    static func approve(_ draft: DraftPlan, answers: PlanAnswers?, in context: ModelContext) {
        let existing = Records.tasks(on: draft.day, in: context)
        let finished = Set(existing.filter { $0.status == .done }.map { $0.uid })
        for task in existing where task.status == .planned { context.delete(task) }

        for block in draft.result.blocks {
            if let source = block.sourceID, finished.contains(source) { continue }
            let task = PlanTask(day: draft.day, title: block.title, category: block.category,
                                start: block.start, end: block.end)
            let info = block.sourceID.flatMap { draft.meta[$0] } ?? BlockMeta()
            task.priorityRaw = block.priority.rawValue
            task.isFixed = block.isFixed
            task.part = block.part
            task.parts = block.parts
            task.subjectName = info.subject
            task.linkedID = info.linkedID
            task.lessonID = info.lessonID
            task.notes = info.notes
            context.insert(task)
        }

        // Moved tasks offered in this plan have been dealt with.
        if answers != nil {
            for task in Records.all(PlanTask.self, in: context)
            where task.status == .moved && task.movedTo == draft.day {
                task.movedTo = nil
            }
        }

        let encoded = answers.flatMap { try? JSONEncoder().encode($0) }
        if let plan = savedPlan(for: draft.day, in: context) {
            plan.approvedAt = .now
            plan.bedtime = draft.result.bedtime
            if let answers {
                plan.answers = encoded
                plan.isRecoveryDay = answers.isRecoveryDay
            }
        } else {
            context.insert(DailyPlan(day: draft.day, bedtime: draft.result.bedtime,
                                     isRecoveryDay: answers?.isRecoveryDay ?? false, answers: encoded))
        }
        try? context.save()
        Reminders.rebuild(in: context)
    }

    /// Planned against actual time, for finished blocks that were timed.
    private static func timeSamples(in context: ModelContext) -> [TimeSample] {
        var worked: [UUID: Int] = [:]
        for session in Records.all(FocusSession.self, in: context) where session.fromTimer {
            if let id = session.taskID { worked[id, default: 0] += session.minutes }
        }
        return Records.all(PlanTask.self, in: context)
            .filter { $0.status == .done }
            .sorted { $0.day < $1.day }
            .compactMap { task in
                worked[task.uid].map { TimeSample(category: task.category, estimated: task.minutes, actual: $0) }
            }
    }
}
