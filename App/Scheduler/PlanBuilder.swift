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
}

/// Links a scheduled block back to what it is for.
struct BlockMeta: Equatable {
    var subject = ""
    var linkedID: UUID?
    var notes = ""
}

struct DraftPlan {
    var day: Date
    var result: ScheduleResult
    var meta: [UUID: BlockMeta]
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
            return saved
        }
        let profile = Records.profile(in: context)
        var answers = PlanAnswers()
        answers.wake = profile.wake
        answers.bedtime = profile.bedtime
        answers.gym = Weekdays.contains(profile.gymWeekdays, day: day)
        answers.gymStart = profile.gymStart
        answers.gymMinutes = profile.gymMinutes

        let subjects = Records.all(Subject.self, in: context).sorted { $0.order < $1.order }
        let needs = subjects.map { subject -> SubjectNeed in
            let open = subject.remainingTopics
            let difficulty = open.isEmpty ? 3 : Double(open.reduce(0) { $0 + $1.difficulty }) / Double(open.count)
            let pace = Insights.pace(for: subject, profile: profile)
            return SubjectNeed(name: subject.name, topicsRemaining: open.count, averageDifficulty: difficulty,
                               behindBy: pace.map { $0.expected - $0.actual } ?? 0)
        }
        let minutes = StudyAllocator.allocate(minutes: profile.studyMinutesTarget, subjects: needs)
        answers.study = subjects.map { subject in
            let next = subject.nextTopics.first
            return StudyChoice(subject: subject.name, minutes: minutes[subject.name] ?? 0,
                               topicID: next?.uid, topicTitle: next?.title ?? "")
        }

        let dayAfter = day.startOfDay.adding(days: 1)
        answers.revisions = subjects.flatMap { subject in
            subject.topics
                .filter { topic in topic.nextRevision.map { $0 < dayAfter } ?? false }
                .sorted { ($0.nextRevision ?? day) < ($1.nextRevision ?? day) }
                .prefix(2)
                .map { RevisionChoice(id: $0.uid, title: $0.title, subject: subject.name) }
        }
        answers.projects = projectChoices(for: day, in: context)
        answers.extras = movedTasks(to: day, in: context)
        return answers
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
            let title = choice.topicTitle.isEmpty ? choice.subject : "\(choice.subject): \(choice.topicTitle)"
            add(FlexibleTask(title: title, category: choice.mode, minutes: choice.minutes, priority: .high),
                BlockMeta(subject: choice.subject, linkedID: choice.topicID, notes: choice.goal))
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

        let oneOffs = answers.oneOffs.filter { !$0.title.isEmpty && $0.end > $0.start }.map {
            FixedBlock(id: $0.id, title: $0.title, category: .appointment,
                       start: $0.start, end: $0.end, travelMinutes: $0.travelMinutes)
        }
        return schedule(day: day, wake: answers.wake, bedtime: answers.bedtime, oneOffs: oneOffs,
                        tasks: tasks, meta: meta, in: context)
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
                meta[item.id] = BlockMeta(subject: task.subjectName, linkedID: task.linkedID, notes: task.notes)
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
