import LifeResetCore
import SwiftData
import SwiftUI

enum ReviewPeriod: String {
    case week, month

    func start(containing date: Date) -> Date { self == .week ? date.startOfWeek : date.startOfMonth }

    func end(from start: Date) -> Date {
        self == .week ? start.adding(days: 7) : (Calendar.current.date(byAdding: .month, value: 1, to: start) ?? start.adding(days: 30))
    }

    func previous(_ start: Date) -> Date {
        self == .week ? start.adding(days: -7) : (Calendar.current.date(byAdding: .month, value: -1, to: start) ?? start)
    }

    func key(_ start: Date) -> String {
        self == .week ? "week-\(start.dayKey)" : "month-\(String(start.dayKey.prefix(7)))"
    }

    func title(_ start: Date) -> String {
        self == .week ? "Week of \(start.formatted(.dateTime.day().month()))" : start.formatted(.dateTime.month(.wide).year())
    }
}

struct ReviewsView: View {
    @Query(sort: \PeriodReview.completedAt, order: .reverse) private var done: [PeriodReview]

    var body: some View {
        let thisWeek = Date.now.startOfWeek
        let lastWeek = ReviewPeriod.week.previous(thisWeek)
        let thisMonth = Date.now.startOfMonth
        let lastMonth = ReviewPeriod.month.previous(thisMonth)
        let keys = Set(done.map { $0.key })
        List {
            Section("Weekly") {
                row(.week, lastWeek, keys)
                row(.week, thisWeek, keys)
            }
            .listRowBackground(Theme.card)
            Section("Monthly") {
                row(.month, lastMonth, keys)
                row(.month, thisMonth, keys)
            }
            .listRowBackground(Theme.card)
            if !done.isEmpty {
                Section("Finished reviews") {
                    ForEach(done.prefix(30)) { review in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(review.key).font(.subheadline)
                            if !review.nextFocus.isEmpty { Text("Focus: \(review.nextFocus)").secondaryText() }
                        }
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .themedForm()
        .navigationTitle("Reviews")
    }

    private func row(_ period: ReviewPeriod, _ start: Date, _ keys: Set<String>) -> some View {
        NavigationLink { PeriodReviewView(period: period, start: start) } label: {
            HStack {
                Text(period.title(start))
                Spacer()
                if keys.contains(period.key(start)) {
                    Label("Done", systemImage: "checkmark.circle.fill").labelStyle(.iconOnly).foregroundStyle(Theme.green)
                } else if period.end(from: start) <= Date.now {
                    Text("Ready").font(.caption).foregroundStyle(Theme.amber)
                } else {
                    Text("In progress").font(.caption).foregroundStyle(Theme.secondary)
                }
            }
        }
    }
}

struct PeriodReviewView: View {
    @Environment(\.modelContext) private var context
    var period: ReviewPeriod
    var start: Date
    @State private var notes = ""
    @State private var nextFocus = ""
    @State private var isDone = false

    private var end: Date { period.end(from: start) }
    private var key: String { period.key(start) }

    var body: some View {
        let stats = ReviewStats(start: start, end: end, in: context)
        Form {
            Section("Study") {
                LabeledContent("Hours", value: String(format: "%.1f", Double(stats.studyMinutes) / 60))
                LabeledContent("Counted towards the countdown", value: String(format: "%.1f h", Double(stats.countedMinutes) / 60))
                LabeledContent("Lectures (not counted)", value: DayTime.duration(stats.lectureMinutes))
                LabeledContent("Lessons mastered", value: "\(stats.lessonsMastered)")
                LabeledContent("Lesson assessments", value: stats.assessments == 0 ? "None" : "\(stats.assessments), average \(Int(stats.assessmentAverage.rounded()))%")
                ForEach(stats.subjectMinutes.indices, id: \.self) { index in
                    LabeledContent("  \(stats.subjectMinutes[index].0)", value: DayTime.duration(stats.subjectMinutes[index].1))
                }
                LabeledContent("Topics completed", value: "\(stats.topicsCompleted)")
                LabeledContent("Revisions done", value: "\(stats.revisions)")
                LabeledContent("Papers and mocks", value: stats.papers == 0 ? "None" : "\(stats.papers), average \(Int(stats.paperAverage.rounded()))%")
            }
            Section("Work and life") {
                LabeledContent("Projects finished", value: "\(stats.projectsDone)")
                LabeledContent("Business activities done", value: "\(stats.businessDone)")
                if stats.revenue > 0 { LabeledContent("Revenue", value: stats.revenue.formatted(.number.precision(.fractionLength(0)))) }
                LabeledContent("Gym sessions", value: "\(stats.workouts) of \(stats.gymTarget)")
                LabeledContent("Habits kept", value: stats.habitShare.map(Insights.percent) ?? "No habits")
                LabeledContent("Average sleep", value: stats.sleepAverage.map { DayTime.duration($0) } ?? "Not logged")
                LabeledContent("Social media a day", value: stats.screenAverage.map { DayTime.duration($0) } ?? "Not logged")
                LabeledContent("Free time a day", value: DayTime.duration(stats.funAverage))
                LabeledContent("XP earned", value: "\(stats.xp)")
                LabeledContent("Goal milestones done", value: "\(stats.milestonesDone)")
                if period == .month { LabeledContent("Goals achieved", value: "\(stats.goalsDone)") }
            }
            if !stats.problems.isEmpty {
                Section("What held you back") {
                    ForEach(stats.problems, id: \.self) { Text($0) }
                }
            }
            Section(period == .week ? "Suggested for next week" : "Priorities for next month") {
                ForEach(stats.suggestions, id: \.self) { Label($0, systemImage: "arrow.right.circle") }
            }
            if period == .month && !stats.behindGoals.isEmpty {
                Section("Roadmap: goals behind schedule") {
                    ForEach(stats.behindGoals) { goal in
                        NavigationLink { GoalDetail(goal: goal) } label: { GoalRow(goal: goal) }
                    }
                }
            }
            Section("Your review") {
                TextField("What went well, what didn't", text: $notes, axis: .vertical)
                TextField("Main focus for next \(period.rawValue)", text: $nextFocus, axis: .vertical)
                Button(isDone ? "Update review" : "Finish review") { save() }
            }
        }
        .themedForm()
        .navigationTitle(period.title(start))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        guard let existing = Records.all(PeriodReview.self, in: context).first(where: { $0.key == key }) else { return }
        notes = existing.notes
        nextFocus = existing.nextFocus
        isDone = true
    }

    private func save() {
        let review = Records.all(PeriodReview.self, in: context).first { $0.key == key } ?? {
            let item = PeriodReview(key: key)
            context.insert(item)
            return item
        }()
        review.notes = notes
        review.nextFocus = nextFocus
        review.completedAt = .now
        XP.award(period == .week ? .weeklyReview : .monthlyReview, key: "review-\(key)", note: period.title(start), in: context)
        try? context.save()
        isDone = true
    }
}

/// Everything recorded between `start` and `end`.
@MainActor
struct ReviewStats {
    var studyMinutes = 0
    var countedMinutes = 0
    var lectureMinutes = 0
    var lessonsMastered = 0
    var assessments = 0
    var assessmentAverage = 0.0
    var subjectMinutes: [(String, Int)] = []
    var topicsCompleted = 0
    var revisions = 0
    var papers = 0
    var paperAverage = 0.0
    var projectsDone = 0
    var businessDone = 0
    var revenue = 0.0
    var workouts = 0
    var gymTarget = 0
    var habitShare: Double?
    var sleepAverage: Int?
    var screenAverage: Int?
    var funAverage = 0
    var xp = 0
    var milestonesDone = 0
    var goalsDone = 0
    var problems: [String] = []
    var suggestions: [String] = []
    var behindGoals: [LongTermGoal] = []

    init(start: Date, end: Date, in context: ModelContext) {
        let profile = Records.profile(in: context)
        let days = max(1, min(end, Date.now.startOfDay.adding(days: 1)).days(since: start))
        func inRange(_ date: Date?) -> Bool { guard let date else { return false }; return date >= start && date < end }

        let study = Insights.studySessions(in: context).filter { inRange($0.start) }
        studyMinutes = study.reduce(0) { $0 + $1.minutes }
        countedMinutes = Program.countedSessions(in: context).filter { inRange($0.start) }.reduce(0) { $0 + $1.minutes }
        lectureMinutes = Records.all(LectureRecord.self, in: context).filter { inRange($0.date) }.reduce(0) { $0 + $1.minutes }
        lessonsMastered = Records.all(SyllabusUnit.self, in: context).filter { inRange($0.masteredAt) }.count
        let tests = Records.all(LessonAssessment.self, in: context).filter { inRange($0.date) }
        assessments = tests.count
        assessmentAverage = tests.isEmpty ? 0 : tests.map { $0.percent }.reduce(0, +) / Double(tests.count)
        subjectMinutes = Dictionary(grouping: study) { $0.subjectName.isEmpty ? "Other" : $0.subjectName }
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.minutes }) }
            .sorted { $0.1 > $1.1 }

        let subjects = Records.all(Subject.self, in: context)
        let topics = subjects.flatMap { $0.topics }
        topicsCompleted = topics.filter { inRange($0.completedAt) }.count
        revisions = topics.filter { inRange($0.lastRevised) }.count
        let paperList = subjects.flatMap { $0.papers }.filter { inRange($0.date) }
        papers = paperList.count
        paperAverage = paperList.isEmpty ? 0 : paperList.map { $0.percent }.reduce(0, +) / Double(paperList.count)

        projectsDone = Records.all(Project.self, in: context).filter { inRange($0.completedAt) }.count
        businessDone = Records.all(BusinessActivity.self, in: context).filter { inRange($0.doneAt) }.count
        revenue = Records.all(RevenueEntry.self, in: context).filter { inRange($0.date) }.reduce(0) { $0 + $1.amount }

        workouts = Set(Records.all(Workout.self, in: context).filter { inRange($0.date) }.map { $0.date.startOfDay }).count
        gymTarget = Int((Double(profile.gymWeeklyTarget) * Double(end.days(since: start)) / 7).rounded())

        let habits = Records.all(Habit.self, in: context)
        if !habits.isEmpty {
            let shares = habits.map { habit -> Double in
                let count = Set(habit.completions.map { $0.day }.filter { inRange($0) }).count
                let expected = habit.frequency == .daily ? days : max(1, habit.weeklyTarget * days / 7)
                return min(1, Double(count) / Double(expected))
            }
            habitShare = shares.reduce(0, +) / Double(shares.count)
        }
        let nights = Records.all(SleepRecord.self, in: context).filter { inRange($0.day) }
        if !nights.isEmpty { sleepAverage = nights.reduce(0) { $0 + $1.minutes } / nights.count }
        let screens = Records.all(ScreenTimeRecord.self, in: context).filter { inRange($0.day) }
        if !screens.isEmpty { screenAverage = screens.reduce(0) { $0 + $1.minutes } / screens.count }
        funAverage = Records.all(EntertainmentSession.self, in: context).filter { inRange($0.start) }
            .reduce(0) { $0 + $1.minutes } / days
        xp = Records.all(XPTransaction.self, in: context).filter { inRange($0.date) }.reduce(0) { $0 + $1.amount }
        let goals = Records.all(LongTermGoal.self, in: context)
        milestonesDone = goals.flatMap { $0.milestones }.filter { inRange($0.doneAt) }.count
        goalsDone = goals.filter { inRange($0.completedAt) }.count
        behindGoals = goals.filter { $0.isBehind }

        // What held you back: reasons you gave for missed tasks.
        let missed = Records.all(PlanTask.self, in: context).filter {
            inRange($0.day) && !$0.missReason.isEmpty && $0.status != .done
        }
        let reasons = Dictionary(grouping: missed) { $0.missReason.lowercased() }.sorted { $0.value.count > $1.value.count }
        problems = reasons.prefix(3).map { "\($0.value.count)× \($0.key)" }
        let blockers = Records.all(DailyReview.self, in: context).filter { inRange($0.day) && !$0.blockers.isEmpty }
        problems += blockers.suffix(3).map { $0.blockers }

        // Suggestions from the data, most important first.
        let behind = subjects.compactMap { subject -> (String, PaceReport)? in
            Insights.pace(for: subject, profile: profile).map { (subject.name, $0) }
        }.filter { $0.1.status == .slightlyBehind || $0.1.status == .significantlyBehind }
            .sorted { ($0.1.expected - $0.1.actual) > ($1.1.expected - $1.1.actual) }
        let dailyTarget = profile.studyMinutesTarget
        if countedMinutes < dailyTarget * days * 3 / 4 {
            suggestions.append("Programme hours were \(DayTime.duration(countedMinutes)) against a target of \(DayTime.duration(dailyTarget * days)). Protect your study blocks in each plan.")
        }
        if let active = Program.activeSubject(in: context), let lesson = Program.currentLesson(active) {
            suggestions.append("Keep going with \(active.name): \(lesson.title) (\(lesson.lessonStatus.label.lowercased())).")
        }
        let needsRevision = Records.all(SyllabusUnit.self, in: context).filter { $0.lessonStatus == .needsRevision }
        if !needsRevision.isEmpty {
            suggestions.append("Revise and retest: " + needsRevision.prefix(3).map { $0.title }.joined(separator: ", ") + ".")
        }
        if let worst = behind.first {
            suggestions.append("Give \(worst.0) more time: about \(String(format: "%.1f", worst.1.topicsPerWeekNeeded)) topics a week keeps it on track.")
        }
        let overdue = topics.filter { $0.revisionOverdue }.count
        if overdue > 0 { suggestions.append("Clear \(overdue) overdue revisions, 20 minutes each.") }
        let weak = topics.filter { $0.hadMistakes }.count
        if weak > 0 { suggestions.append("Revise the \(weak) topics that lost marks in papers.") }
        if paperList.isEmpty, let exam = profile.daysToExam, exam < 400 {
            suggestions.append("Sit at least one timed past paper per subject.")
        }
        let nextEnd = end.adding(days: 7)
        for project in Records.all(Project.self, in: context) where !project.isDone && project.deadline >= end && project.deadline < nextEnd {
            suggestions.append("\(project.title) is due \(project.deadline.formatted(.dateTime.weekday().day().month())): \(DayTime.duration(project.remainingMinutes)) left.")
        }
        if workouts < gymTarget {
            suggestions.append("Pick your \(profile.gymWeeklyTarget) gym days now so they're in each evening plan.")
        }
        let sleepGoal = SleepGuidance.recommendedHours(age: profile.age).lowerBound * 60
        if let sleepAverage, sleepAverage < sleepGoal {
            suggestions.append("Sleep averaged \(DayTime.duration(sleepAverage)). Move bedtime earlier by \(DayTime.duration(sleepGoal - sleepAverage)).")
        }
        if let screenAverage, screenAverage > profile.screenTargetMinutes {
            suggestions.append("Social media averaged \(DayTime.duration(screenAverage)) a day, over your \(DayTime.duration(profile.screenTargetMinutes)) limit.")
        }
        for goal in behindGoals.prefix(2) { suggestions.append("\(goal.title) is behind. Plan its next milestone.") }
        if suggestions.isEmpty { suggestions.append("Keep the same rhythm. Nothing is falling behind.") }
    }
}
