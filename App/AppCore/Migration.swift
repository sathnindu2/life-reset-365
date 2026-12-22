import Foundation
import LifeResetCore
import SwiftData

/// Brings stored data up to date with the current version. Safe to run on every launch.
@MainActor
enum Migration {
    static let configVersion = 3
    static let subjects = ["Combined Mathematics", "Physics", "ICT"]

    static var examDate: Date {
        Calendar.current.date(from: DateComponents(year: 2028, month: 7, day: 23)) ?? Date.now.adding(days: 365)
    }

    static func run(in context: ModelContext) {
        let profile = Records.profile(in: context)
        if profile.configVersion < 2 {
            applyPersonalConfiguration(profile, in: context)
            profile.configVersion = 2
        }
        if profile.configVersion < 3 {
            // The 5,000-hour programme: strict order, lesson budgets and official syllabus topics.
            if profile.studyStartDate == nil { profile.studyStartDate = Program.defaultStart }
            profile.studyHourGoal = Int(StudyProgram.totalHours)
            if profile.studyMinutesTarget == 180 { profile.studyMinutesTarget = 480 }
            Program.install(in: context)
            profile.configVersion = 3
        }
        for habit in Records.all(Habit.self, in: context) where habit.uid == nil {
            habit.uid = UUID()
        }
        try? context.save()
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

        if let exam = profile.examDate, exam > today.adding(days: 60), let deadline = profile.syllabusDeadline {
            let goal = LongTermGoal(title: "A/L: work towards a \(profile.ambition)", category: .academic, targetDate: exam)
            goal.details = "Combined Mathematics, Physics and ICT. Built backwards from the exam: finish the syllabus, then past papers, then timed mocks and final revision."
            goal.priorityRaw = PriorityLevel.critical.rawValue
            goal.startDate = today
            context.insert(goal)
            var steps: [(String, MilestoneLevel, Date)] = []
            let syllabusEnd = max(deadline, today.adding(days: 30))
            let span = syllabusEnd.days(since: today)
            let quarters = max(1, span / 91)
            for quarter in 1...quarters {
                let due = quarter == quarters ? syllabusEnd : today.adding(days: span * quarter / quarters)
                let share = Int((Double(quarter) / Double(quarters) * 100).rounded())
                steps.append((quarter == quarters ? "Whole syllabus covered in all three subjects"
                              : "About \(share)% of the remaining syllabus covered", .quarter, due))
            }
            let papersEnd = min(exam.adding(days: -60), syllabusEnd.adding(days: 90))
            steps.append(("At least 10 timed past papers per subject", .quarter, papersEnd))
            steps.append(("Weekly full mock exams, weak topics fixed after each", .month, exam.adding(days: -21)))
            steps.append(("Final revision of every weak topic", .month, exam.adding(days: -3)))
            for (index, step) in steps.enumerated() {
                let milestone = GoalMilestone(title: step.0, level: step.1, due: step.2, minutes: 60, order: index)
                context.insert(milestone)
                milestone.goal = goal
            }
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
