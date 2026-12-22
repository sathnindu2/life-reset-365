import Foundation
import LifeResetCore
import SwiftData

/// Study hours, exam readiness and achievements, all worked out from stored records.
@MainActor
extension Insights {

    // MARK: Study hours

    static func studySessions(in context: ModelContext) -> [FocusSession] {
        Records.all(FocusSession.self, in: context).filter { $0.category.isAcademic }
    }

    /// Counts independent study since the programme's start date against the programme budget.
    static func hourReport(in context: ModelContext) -> HourTargetReport {
        let profile = Records.profile(in: context)
        let minutes = Program.countedSessions(in: context).reduce(0) { $0 + $1.minutes }
        let budget = Program.budgetHours(in: context)
        let goal = budget > 0 ? Int(budget.rounded()) : profile.studyHourGoal
        let from = max(Date.now.startOfDay, Program.studyStart(in: context))
        let daysLeft = profile.examDate.map { $0.days(since: from) } ?? profile.daysLeft
        return StudyHourPlanner.report(doneMinutes: minutes, goalHours: goal, daysLeft: daysLeft)
    }

    /// Days on which any study was logged, as day indexes.
    static func studyDays(in context: ModelContext) -> Set<Int> {
        Set(studySessions(in: context).filter { $0.minutes > 0 }.map { $0.start.dayIndex })
    }

    static func studyStreak(in context: ModelContext) -> Int {
        let start = Records.profile(in: context).startDate?.dayIndex ?? Int.min
        return Streak.current(days: studyDays(in: context).filter { $0 >= start }, today: Date.now.dayIndex)
    }

    // MARK: Readiness

    static func readinessInput(in context: ModelContext) -> ReadinessInput {
        let subjects = Records.all(Subject.self, in: context)
        var input = ReadinessInput()
        input.syllabus = syllabusCompletion(subjects)

        let completed = subjects.flatMap { $0.topics }.filter { $0.isCompleted }
        if !completed.isEmpty {
            input.revision = Double(completed.filter { !$0.revisionOverdue }.count) / Double(completed.count)
        }
        let scored = subjects.flatMap { $0.topics }.filter { $0.accuracy >= 0 }
        if !scored.isEmpty {
            input.accuracy = scored.map { $0.accuracy }.reduce(0, +) / Double(scored.count) / 100
        }

        func average(_ kind: PaperKind, last count: Int) -> Double? {
            let perSubject = subjects.compactMap { subject -> Double? in
                let papers = subject.papers.filter { $0.kind == kind }.sorted { $0.date > $1.date }.prefix(count)
                guard !papers.isEmpty else { return nil }
                return papers.map { $0.percent }.reduce(0, +) / Double(papers.count) / 100
            }
            return perSubject.isEmpty ? nil : perSubject.reduce(0, +) / Double(perSubject.count)
        }
        input.mocks = average(.mock, last: 3)
        input.pastPapers = average(.pastPaper, last: 5)

        let timed = subjects.flatMap { $0.papers }.filter { $0.kind != .schoolTest }
        if !timed.isEmpty {
            input.timeManagement = Double(timed.filter { !$0.ranOutOfTime }.count) / Double(timed.count)
        }

        let profile = Records.profile(in: context)
        let started = profile.startDate ?? Date.now.startOfDay
        let window = min(28, Date.now.startOfDay.days(since: started) + 1)
        if window >= 3 {
            let today = Date.now.dayIndex
            let days = studyDays(in: context).filter { $0 > today - window }
            input.consistency = min(1, Double(days.count) / Double(window))
        }

        let marked = subjects.flatMap { $0.topics }.filter { $0.mistakesSince != nil }
        if !marked.isEmpty {
            let fixed = marked.filter { topic in
                guard let since = topic.mistakesSince, let revised = topic.lastRevised else { return false }
                return revised > since
            }
            input.weakTopics = Double(fixed.count) / Double(marked.count)
        }
        return input
    }

    static func recordReadiness(in context: ModelContext) {
        guard let value = Readiness.score(readinessInput(in: context)) else { return }
        let today = Date.now.startOfDay
        if let existing = Records.all(ReadinessSnapshot.self, in: context).first(where: { $0.day == today }) {
            if existing.value != value { existing.value = value }
        } else {
            context.insert(ReadinessSnapshot(day: today, value: value))
        }
        try? context.save()
    }

    // MARK: Fitness

    static func workouts(inWeekOf day: Date, in context: ModelContext) -> Int {
        let start = day.startOfWeek
        let end = start.adding(days: 7)
        return Set(Records.all(Workout.self, in: context)
            .filter { $0.date >= start && $0.date < end }.map { $0.date.startOfDay }).count
    }

    // MARK: Achievements and coins

    static func achievementStats(in context: ModelContext) -> AchievementStats {
        var stats = AchievementStats()
        let sessions = Records.all(FocusSession.self, in: context)
        stats.focusSessions = sessions.filter { $0.fromTimer && $0.minutes >= 1 }.count
        stats.studyMinutes = sessions.filter { $0.category.isAcademic }.reduce(0) { $0 + $1.minutes }
        stats.longestStreak = Streak.longest(days: studyDays(in: context))
        let subjects = Records.all(Subject.self, in: context)
        stats.completedTopics = subjects.flatMap { $0.topics }.filter { $0.isCompleted }.count
        let papers = subjects.flatMap { $0.papers }
        stats.mocks = papers.filter { $0.kind == .mock }.count
        stats.pastPapers = papers.filter { $0.kind == .pastPaper }.count
        let weeks = Dictionary(grouping: Records.all(Workout.self, in: context)) { $0.date.startOfWeek }
        stats.bestGymWeek = weeks.values.map { Set($0.map { $0.date.startOfDay }).count }.max() ?? 0
        stats.finishedBusinessProjects = Records.all(Project.self, in: context)
            .filter { $0.isDone && $0.kind == .business }.count
        stats.finishedGoals = Records.all(LongTermGoal.self, in: context).filter { $0.status == .completed }.count
        stats.challengeDay = Records.profile(in: context).dayNumber
        return stats
    }

    /// Unlocks anything newly earned. Achievements stay once unlocked.
    static func evaluateAchievements(in context: ModelContext) {
        let have = Set(Records.all(Achievement.self, in: context).map { $0.key })
        var added = false
        for id in AchievementCatalog.earned(achievementStats(in: context)) where !have.contains(id) {
            context.insert(Achievement(key: id, coins: AchievementCatalog.definition(id)?.coins ?? 0))
            added = true
        }
        if added { try? context.save() }
    }

    static func coinBalance(in context: ModelContext) -> Int {
        let xp = XP.total(Records.all(XPTransaction.self, in: context))
        let earned = Records.all(Achievement.self, in: context).reduce(0) { $0 + $1.coins }
        let spent = Records.all(RewardRedemption.self, in: context).reduce(0) { $0 + $1.cost }
        return Coins.balance(xp: xp, achievementCoins: earned, spent: spent)
    }
}
