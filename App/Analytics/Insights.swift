import Foundation
import LifeResetCore
import SwiftData

/// Figures worked out from what is stored. Anything without data is nil, never a guess.
@MainActor
enum Insights {

    /// Progress against a straight line from the start to the syllabus deadline, which is
    /// six months before the exam. Without an exam date the challenge length is used.
    static func pace(for subject: Subject, profile: UserProfile) -> PaceReport? {
        guard let completion = subject.completion else { return nil }
        // Programme subjects are studied one at a time, so pace only applies to the active one with a target date.
        if subject.stageIndex >= 0 {
            guard subject.targetDays > 0, let context = subject.modelContext,
                  Program.state(of: subject, in: context) == .active else { return nil }
            let start = Program.studyStart(in: context)
            let day = max(1, Date.now.startOfDay.days(since: start) + 1)
            return PaceTracker.report(baseline: subject.baseline, actual: completion, dayNumber: day,
                                      totalDays: subject.targetDays, topicsRemaining: subject.remainingTopics.count)
        }
        let start = profile.startDate ?? Date.now.startOfDay
        var total = profile.challengeDays
        if let deadline = profile.syllabusDeadline, deadline.days(since: start) >= 30 {
            total = deadline.days(since: start) + 1
        }
        let day = Date.now.startOfDay.days(since: start) + 1
        return PaceTracker.report(baseline: subject.baseline, actual: completion, dayNumber: max(1, day),
                                  totalDays: total, topicsRemaining: subject.remainingTopics.count)
    }

    /// Completed topics over all topics, across subjects. Nil before any syllabus is added.
    static func syllabusCompletion(_ subjects: [Subject]) -> Double? {
        let topics = subjects.flatMap { $0.topics }
        guard !topics.isEmpty else { return nil }
        return Double(topics.filter { $0.isCompleted }.count) / Double(topics.count)
    }

    static func scoreParts(in context: ModelContext) -> [ScorePart] {
        let profile = Records.profile(in: context)
        let today = Date.now.startOfDay
        let weekAgo = today.adding(days: -6)
        let fortnightAgo = today.adding(days: -13)
        let started = profile.startDate ?? today
        let daysActive = min(7, today.days(since: started) + 1)

        // Academic
        let reports = Records.all(Subject.self, in: context).compactMap { pace(for: $0, profile: profile) }
        var academic: Double?
        var academicText = "Add your syllabus to start this score."
        if !reports.isEmpty {
            let actual = reports.map { $0.actual }.reduce(0, +) / Double(reports.count)
            let expected = reports.map { $0.expected }.reduce(0, +) / Double(reports.count)
            if expected > 0.001 { academic = min(1, actual / expected) }
            academicText = "Syllabus \(percent(actual)) done, \(percent(expected)) expected by today."
        }

        // Past days count in full; today only counts what is already finished or should be.
        let now = Date.now.minutesIntoDay
        let tasks = Records.all(PlanTask.self, in: context).filter {
            $0.isTrackable && $0.status != .moved && $0.day >= fortnightAgo
                && ($0.day < today || ($0.day == today && ($0.end <= now || $0.status == .done)))
        }

        // Business
        let work = tasks.filter { $0.category == .business || $0.category == .project }
        let workDone = work.filter { $0.status == .done }.count
        let business = work.isEmpty ? nil : Double(workDone) / Double(work.count)

        // Fitness
        let trainingDays = max(profile.gymWeeklyTarget, 0)
        let workoutDays = Set(Records.all(Workout.self, in: context)
            .filter { $0.date >= weekAgo }.map { $0.date.startOfDay }).count
        var fitness: Double?
        if trainingDays > 0, daysActive == 7 || workoutDays > 0 {
            fitness = min(1, Double(workoutDays) / Double(trainingDays))
        }

        // Personal development
        let habits = Records.all(Habit.self, in: context)
        var habitShares: [Double] = []
        for habit in habits {
            let recent = Set(habit.completions.map { $0.day }.filter { $0 >= weekAgo }).count
            let expected: Int
            switch habit.frequency {
            case .daily: expected = daysActive
            case .weekly: expected = min(habit.weeklyTarget, daysActive)
            case .days, .fortnightly:
                expected = (0..<daysActive).filter { habit.isDue(on: Date.now.startOfDay.adding(days: -$0)) }.count
            }
            if expected > 0 { habitShares.append(min(1, Double(recent) / Double(expected))) }
        }
        let personal = habitShares.isEmpty ? nil : habitShares.reduce(0, +) / Double(habitShares.count)

        // Discipline
        let week = tasks.filter { $0.day >= weekAgo }
        let weekDone = week.filter { $0.status == .done }.count
        let discipline = week.isEmpty ? nil : Double(weekDone) / Double(week.count)

        // Focus
        let minutes = Records.all(FocusSession.self, in: context)
            .filter { $0.start >= weekAgo }.reduce(0) { $0 + $1.minutes }
        let target = profile.studyMinutesTarget * daysActive
        let focus = minutes == 0 || target == 0 ? nil : min(1, Double(minutes) / Double(target))

        // Recovery
        let goal = SleepGuidance.recommendedHours(age: profile.age).lowerBound * 60
        let nights = Records.all(SleepRecord.self, in: context).filter { $0.day >= weekAgo }
        let goodNights = nights.filter { $0.minutes >= goal - 15 }.count
        let recovery = nights.isEmpty ? nil : Double(goodNights) / Double(nights.count)

        return [
            ScorePart(name: "Academic", weight: 0.22, value: academic, explanation: academicText),
            ScorePart(name: "Discipline", weight: 0.15, value: discipline,
                      explanation: week.isEmpty ? "Approve a daily plan to start this score."
                        : "\(weekDone) of \(week.count) planned tasks done in 7 days."),
            ScorePart(name: "Sleep and recovery", weight: 0.18, value: recovery,
                      explanation: nights.isEmpty ? "Log your sleep to start this score."
                        : "\(goodNights) of \(nights.count) logged nights reached \(goal / 60) hours."),
            ScorePart(name: "Business", weight: 0.13, value: business,
                      explanation: work.isEmpty ? "No business or project work planned yet."
                        : "\(workDone) of \(work.count) business and project tasks done in 14 days."),
            ScorePart(name: "Fitness", weight: 0.12, value: fitness,
                      explanation: trainingDays == 0 ? "No weekly gym target set."
                        : "\(workoutDays) of \(trainingDays) workouts in the last 7 days."),
            ScorePart(name: "Personal development", weight: 0.10, value: personal,
                      explanation: habits.isEmpty ? "Add habits to start this score."
                        : "How often you kept your habits in the last 7 days."),
            ScorePart(name: "Focus", weight: 0.10, value: focus,
                      explanation: "\(DayTime.duration(minutes)) of focused work in 7 days. Going past your target adds nothing.")
        ]
    }

    /// Saves today's score so the trend chart has one value per day.
    static func recordTodayScore(in context: ModelContext) {
        guard let value = LifeScore.total(scoreParts(in: context)) else { return }
        let today = Date.now.startOfDay
        if let existing = Records.all(ScoreSnapshot.self, in: context).first(where: { $0.day == today }) {
            if existing.value != value { existing.value = value }
        } else {
            context.insert(ScoreSnapshot(day: today, value: value))
        }
        try? context.save()
    }

    static func recoveryConcerns(in context: ModelContext) -> [String] {
        let profile = Records.profile(in: context)
        let today = Date.now.startOfDay
        let sleep = Records.all(SleepRecord.self, in: context)
        let reviews = Records.all(DailyReview.self, in: context)
        let days = (0..<7).reversed().map { offset -> DaySignal in
            let day = today.adding(days: -offset)
            let worked = Records.sessions(on: day, in: context).reduce(0) { $0 + $1.minutes }
            return DaySignal(sleepMinutes: sleep.first { $0.day == day }?.minutes, demandingMinutes: worked,
                             rating: reviews.first { $0.day == day }?.rating)
        }
        return RecoveryAdvisor.concerns(lastDays: days, age: profile.age)
    }

    nonisolated static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}
