import Foundation
import LifeResetCore
import SwiftData

/// Brings stored data up to date with the current version. Safe to run on every launch.
@MainActor
enum Migration {
    static let configVersion = 5
    static let subjects = CommercePlan.subjects
    /// The Maths stream set up by version 0.3, replaced by the Commerce stream in 0.4.
    static let mathsStream = ["Combined Mathematics", "Physics", "ICT", "Final Revision"]

    static var examDate: Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 8, day: 1)) ?? Date.now.adding(days: 210)
    }

    static func run(in context: ModelContext) {
        let profile = Records.profile(in: context)
        // An existing countdown from version 0.3 or 0.4, so a change to it can be recorded.
        let earlierGoal = profile.configVersion >= 3 ? profile.studyHourGoal : nil
        if profile.configVersion < 2 {
            applyPersonalConfiguration(profile, in: context)
            profile.configVersion = 2
        }
        if profile.configVersion < 3 {
            // The 5,000-hour programme: strict order, lesson budgets and official syllabus topics.
            if profile.studyStartDate == nil { profile.studyStartDate = Program.defaultStart }
            profile.studyHourGoal = Int(CommercePlan.totalHourGoal)
            profile.configVersion = 3
        }
        if profile.configVersion < 4 {
            switchToCommerce(profile, in: context)
            profile.configVersion = 4
        }
        if profile.configVersion < 5 {
            fitExamIn2027(profile, earlierGoal: earlierGoal, in: context)
            profile.configVersion = 5
        }
        for habit in Records.all(Habit.self, in: context) where habit.uid == nil {
            habit.uid = UUID()
        }
        try? context.save()
    }

    /// Commerce stream: Accounting, Economics and Business Studies from your three guides,
    /// strength training on Monday, Tuesday, Thursday and Friday, and your care reminders.
    private static func switchToCommerce(_ profile: UserProfile, in context: ModelContext) {
        // Maths-stream subjects go only if nothing was ever recorded for them. Otherwise they stay, outside the plan.
        let sessions = Records.all(FocusSession.self, in: context)
        let lectures = Records.all(LectureRecord.self, in: context)
        for subject in Records.all(Subject.self, in: context) where mathsStream.contains(subject.name) {
            let used = !subject.papers.isEmpty
                || sessions.contains { $0.subjectName == subject.name }
                || lectures.contains { $0.subjectName == subject.name }
                || subject.units.contains { !$0.assessments.isEmpty || $0.lessonStatus != .notStarted }
                || subject.topics.contains { $0.isCompleted && !$0.isImported }
            if used {
                subject.stageIndex = -1
                subject.isFinalRevision = false
                subject.targetDays = 0
                subject.order = 50 + subject.order
            } else {
                context.delete(subject)
            }
        }
        try? context.save()
        if profile.studyStartDate == nil { profile.studyStartDate = Program.defaultStart }
        profile.studyHourGoal = Int(CommercePlan.totalHourGoal)
        // 480 was set automatically by version 0.3. The guides ask for 3 to 5 hours on plan days,
        // and the plan sets each day's own target, so 4 hours is used on days outside it.
        if profile.studyMinutesTarget == 480 { profile.studyMinutesTarget = 240 }
        profile.gymWeeklyTarget = 4
        profile.gymWeekdays = [2, 3, 5, 6].reduce(0) { $0 | (1 << $1) }
        Program.install(in: context)

        for goal in Records.all(LongTermGoal.self, in: context) where goal.details.hasPrefix("Combined Mathematics, Physics and ICT") {
            goal.details = goal.details.replacingOccurrences(of: "Combined Mathematics, Physics and ICT",
                                                             with: "Accounting, Economics and Business Studies")
        }
        addCareHabits(in: context)
    }

    /// You said the exam is around August 2027 and asked for a countdown that fits about 5 hours a day.
    /// The exam date moves only if it was still the old 23 July 2028; set the exact date in Profile.
    private static func fitExamIn2027(_ profile: UserProfile, earlierGoal: Int?, in context: ModelContext) {
        let oldExam = Calendar.current.date(from: DateComponents(year: 2028, month: 7, day: 23))?.startOfDay
        if profile.examDate == nil || profile.examDate?.startOfDay == oldExam { profile.examDate = examDate }
        let before = earlierGoal ?? 0
        profile.studyHourGoal = Int(CommercePlan.totalHourGoal)
        Program.install(in: context)
        let after = Int(Program.budgetHours(in: context).rounded())
        if before > 0 && before != after {
            Program.audit("Hour budget changed",
                          "\(before.formatted()) h to \(after.formatted()) h. The 90 guide days keep their hours; revision gets the rest.",
                          reason: "You asked for a countdown that fits an A/L exam around August 2027, at about 5 hours a day.",
                          in: context)
        }
        for goal in Records.all(LongTermGoal.self, in: context) where goal.title.hasPrefix("A/L") {
            if goal.targetDate.startOfDay == oldExam, let exam = profile.examDate { goal.targetDate = exam }
            // Steps nobody has ticked yet are rebuilt for the shorter timeline.
            if !goal.milestones.contains(where: { $0.isDone }) {
                for milestone in goal.milestones { context.delete(milestone) }
                addAcademicSteps(to: goal, exam: goal.targetDate, in: context)
            }
        }
        try? context.save()
    }

    /// The guides' three finish dates, then weekly papers and final revision before the exam.
    static func addAcademicSteps(to goal: LongTermGoal, exam: Date, in context: ModelContext) {
        var steps: [(String, MilestoneLevel, Date)] = []
        for subject in CommercePlan.subjects {
            if let last = CommercePlan.lastOffset(of: subject) {
                steps.append(("\(subject): all 30 guide days done", .month, Program.date(ofOffset: last, in: context)))
            }
        }
        steps.append(("A full past paper every week in each subject", .month, exam.adding(days: -21)))
        steps.append(("Final revision of every weak topic", .month, exam.adding(days: -3)))
        for (index, step) in steps.enumerated() where step.2 < exam {
            let milestone = GoalMilestone(title: step.0, level: step.1, due: step.2, minutes: 60, order: index)
            context.insert(milestone)
            milestone.goal = goal
        }
    }

    /// Fin & Min at 5 AM and 7 PM every day, and the derma stamp every 2 weeks. Added once; edit or delete them freely.
    static func addCareHabits(in context: ModelContext) {
        let habits = Records.all(Habit.self, in: context)
        var order = (habits.map { $0.order }.max() ?? 0) + 1
        func add(_ title: String, _ icon: String, setup: (Habit) -> Void) {
            guard !habits.contains(where: { $0.title == title }) else { return }
            let habit = Habit(title: title, icon: icon, order: order)
            habit.uid = UUID()
            setup(habit)
            context.insert(habit)
            order += 1
        }
        add("Fin & Min (morning)", "drop.fill") { $0.reminder = 5 * 60 }
        add("Fin & Min (evening)", "drop.fill") { $0.reminder = 19 * 60 }
        add("Derma stamp", "circle.grid.cross.fill") { habit in
            habit.frequencyRaw = HabitFrequency.fortnightly.rawValue
            // First one on Sunday 3 January 2027, then every 14 days. Change the day in Lifestyle.
            habit.anchorDate = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 3))
            habit.reminder = 21 * 60
        }
    }

    /// Your settings from the spec. Anything you already entered is kept.
    private static func applyPersonalConfiguration(_ profile: UserProfile, in context: ModelContext) {
        if profile.examDate == nil { profile.examDate = examDate }
        profile.ambition = "District Rank"
        profile.studyHourGoal = 6000
        profile.gymWeeklyTarget = 4
        profile.entertainmentMinutes = 90
        if profile.waterTargetML <= 0 { profile.waterTargetML = 3000 }

        // Old default subjects go only if nothing was recorded for them.
        let sessions = Records.all(FocusSession.self, in: context)
        var kept: [Subject] = []
        for subject in Records.all(Subject.self, in: context) {
            let isUnused = subject.topics.isEmpty && subject.papers.isEmpty
                && !sessions.contains { $0.subjectName == subject.name }
            if !subjects.contains(subject.name) && isUnused {
                context.delete(subject)
            } else {
                kept.append(subject)
            }
        }
        for (index, name) in subjects.enumerated() {
            if let existing = kept.first(where: { $0.name == name }) {
                existing.order = index
            } else {
                context.insert(Subject(name: name, order: index))
            }
        }
        for (index, subject) in kept.filter({ !subjects.contains($0.name) }).enumerated() {
            subject.order = subjects.count + index
        }

        if Records.all(Exercise.self, in: context).isEmpty {
            let library: [(String, String)] = [
                ("Squat", "Legs"), ("Romanian deadlift", "Legs"), ("Lunge", "Legs"), ("Leg press", "Legs"),
                ("Calf raise", "Legs"), ("Bench press", "Chest"), ("Push-up", "Chest"), ("Incline dumbbell press", "Chest"),
                ("Pull-up", "Back"), ("Lat pulldown", "Back"), ("Seated row", "Back"), ("Deadlift", "Back"),
                ("Overhead press", "Shoulders"), ("Lateral raise", "Shoulders"), ("Bicep curl", "Arms"),
                ("Tricep pushdown", "Arms"), ("Plank", "Core"), ("Hanging knee raise", "Core"),
                ("Running", "Cardio"), ("Cycling", "Cardio"), ("Skipping", "Cardio"), ("Stretching", "Mobility")
            ]
            for (name, group) in library {
                context.insert(Exercise(name: name, group: group, isCustom: false))
            }
        }
    }

    /// Goals made from your stated ambitions after onboarding. Every one can be edited or deleted.
    static func createInitialRoadmap(in context: ModelContext) {
        guard Records.all(LongTermGoal.self, in: context).isEmpty else { return }
        let profile = Records.profile(in: context)
        let today = Date.now.startOfDay

        if let exam = profile.examDate, exam > today.adding(days: 60) {
            let goal = LongTermGoal(title: "A/L: work towards a \(profile.ambition)", category: .academic, targetDate: exam)
            goal.details = "Accounting, Economics and Business Studies. Your three 30-day guides from January to March 2027, then weekly past papers and weak topics until the exam."
            goal.priorityRaw = PriorityLevel.critical.rawValue
            goal.startDate = today
            context.insert(goal)
            addAcademicSteps(to: goal, exam: exam, in: context)
        }

        let yearEnd = today.adding(days: profile.challengeDays)
        if profile.gymWeeklyTarget > 0 {
            let goal = LongTermGoal(title: "Train at least \(profile.gymWeeklyTarget) times a week", category: .fitness,
                                    targetDate: yearEnd)
            goal.details = profile.fitnessGoal
            goal.startDate = today
            context.insert(goal)
            for month in 1...12 {
                let due = today.adding(days: profile.challengeDays * month / 12)
                let milestone = GoalMilestone(title: "Month \(month): \(profile.gymWeeklyTarget * 4) sessions",
                                              level: .month, due: due, minutes: 0, order: month)
                context.insert(milestone)
                milestone.goal = goal
            }
        }

        for business in Records.all(Business.self, in: context) where !business.name.isEmpty {
            let goal = LongTermGoal(title: "Maintain and grow \(business.name)", category: .business, targetDate: yearEnd)
            goal.details = business.objective
            goal.startDate = today
            context.insert(goal)
            for quarter in 1...4 {
                let due = today.adding(days: profile.challengeDays * quarter / 4)
                let milestone = GoalMilestone(title: "Quarter \(quarter): review results and set next targets",
                                              level: .quarter, due: due, minutes: 60, order: quarter)
                context.insert(milestone)
                milestone.goal = goal
            }
        }
        try? context.save()
    }
}
