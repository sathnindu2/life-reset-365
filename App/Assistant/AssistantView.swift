import LifeResetCore
import SwiftData
import SwiftUI

/// Answers questions from the data stored on this iPhone. Nothing is sent anywhere and
/// nothing is made up: when there's no data, it says so.
@MainActor
enum OfflineAssistant {
    static let examples = [
        "What should I study today?",
        "Am I on track for my A/L exam?",
        "Which subject needs more attention?",
        "What are my weakest topics?",
        "How many focused study hours have I done?",
        "What deadlines are coming up?",
        "What should I do for my business today?",
        "Have I hit my gym target this week?",
        "How can I improve tomorrow's schedule?",
        "Which goals are falling behind?",
        "How much XP did I earn?"
    ]

    static func answer(_ question: String, in context: ModelContext) -> String {
        let q = question.lowercased()
        func has(_ words: String...) -> Bool { words.contains { q.contains($0) } }

        if has("weak") { return weakTopics(context) }
        if has("study today", "what should i study", "study now") { return studyToday(context) }
        if has("on track", "a/l", "exam", "rank", "ready") { return onTrack(context) }
        if has("subject", "attention", "behind on") { return subjectAttention(context) }
        if has("hour") { return hours(context) }
        if has("deadline", "due", "project") { return deadlines(context) }
        if has("business", "customer", "sales") { return business(context) }
        if has("gym", "workout", "train", "fitness") { return gym(context) }
        if has("tomorrow", "improve", "schedule", "productiv") { return improve(context) }
        if has("goal") { return goals(context) }
        if has("xp", "level", "coins") { return xp(context) }
        if has("sleep") { return sleep(context) }
        return "I can answer questions about your study, exams, deadlines, business, gym, goals, sleep and XP, using what's recorded in the app. Try one of the suggestions."
    }

    private static func studyToday(_ context: ModelContext) -> String {
        let today = Date.now.startOfDay
        let planned = Records.tasks(on: today, in: context).filter { $0.category.isAcademic && $0.status == .planned }
        var lines: [String] = []
        if !planned.isEmpty {
            lines.append("Your plan for today has:")
            lines += planned.map { "• \(DayTime.text($0.start)) \($0.title) (\(DayTime.duration($0.minutes)))" }
        }
        let subjects = Records.all(Subject.self, in: context).sorted { $0.order < $1.order }
        let due = subjects.flatMap { $0.dueRevisions }
        if !due.isEmpty {
            lines.append("Revision due: " + due.prefix(4).map { $0.title }.joined(separator: ", ") + ".")
        }
        if planned.isEmpty, let active = Program.activeSubject(in: context) {
            if let lesson = Program.currentLesson(active) {
                let topic = lesson.sortedTopics.first { !$0.isCompleted }
                lines.append("Nothing is planned yet. Study \(active.name): \(lesson.title)\(topic.map { ", starting with \($0.title)" } ?? ""). It's your current lesson (\(lesson.lessonStatus.label.lowercased())), and subjects are done in order.")
            }
        } else if planned.isEmpty {
            let profile = Records.profile(in: context)
            let ranked = subjects.compactMap { subject -> (Subject, Double)? in
                Insights.pace(for: subject, profile: profile).map { (subject, $0.expected - $0.actual) }
            }.sorted { $0.1 > $1.1 }
            if let first = ranked.first, let next = first.0.nextTopics.first {
                lines.append("Nothing is planned yet. Start with \(first.0.name): \(next.title), because it's the furthest behind its target.")
            } else if subjects.allSatisfy({ $0.topics.isEmpty }) {
                lines.append("Add your syllabus in Academics first, so I can suggest topics.")
            }
        }
        return lines.isEmpty ? "Nothing is due. A good use of time is a timed past paper in your weakest subject." : lines.joined(separator: "\n")
    }

    private static func onTrack(_ context: ModelContext) -> String {
        let profile = Records.profile(in: context)
        var lines: [String] = []
        for subject in Records.all(Subject.self, in: context).sorted(by: { $0.order < $1.order }) {
            if let pace = Insights.pace(for: subject, profile: profile) {
                lines.append("• \(subject.name): \(Insights.percent(pace.actual)) of the syllabus done, \(Insights.percent(pace.expected)) expected. \(pace.status.label).")
            } else {
                lines.append("• \(subject.name): no syllabus added, so I can't tell.")
            }
        }
        if let score = Readiness.score(Insights.readinessInput(in: context)) {
            lines.append("Readiness score: \(score)/100 from your own results. It's a trend, not a rank prediction.")
        } else {
            lines.append("No papers or mocks recorded yet, so exam readiness can't be measured.")
        }
        if let days = profile.daysToExam { lines.append("\(days) days to the exam.") }
        return lines.joined(separator: "\n")
    }

    private static func subjectAttention(_ context: ModelContext) -> String {
        let profile = Records.profile(in: context)
        let subjects = Records.all(Subject.self, in: context)
        let ranked = subjects.compactMap { subject -> (String, PaceReport)? in
            Insights.pace(for: subject, profile: profile).map { (subject.name, $0) }
        }.sorted { ($0.1.expected - $0.1.actual) > ($1.1.expected - $1.1.actual) }
        var lines: [String] = []
        if let worst = ranked.first {
            lines.append("\(worst.0) needs the most attention: \(Insights.percent(worst.1.actual)) done against \(Insights.percent(worst.1.expected)) expected.")
        }
        let marks = subjects.compactMap { subject -> (String, Double)? in
            let recent = subject.papers.sorted { $0.date > $1.date }.prefix(3)
            guard !recent.isEmpty else { return nil }
            return (subject.name, recent.map { $0.percent }.reduce(0, +) / Double(recent.count))
        }.sorted { $0.1 < $1.1 }
        if let lowest = marks.first {
            lines.append("Lowest recent paper average: \(lowest.0), \(Int(lowest.1.rounded()))%.")
        }
        return lines.isEmpty ? "Add your syllabus and some paper results first, then I can compare subjects." : lines.joined(separator: "\n")
    }

    private static func weakTopics(_ context: ModelContext) -> String {
        let topics = Records.all(Subject.self, in: context).flatMap { subject in subject.topics.map { (subject.name, $0) } }
        let weak = topics.filter { $0.1.hadMistakes || ($0.1.accuracy >= 0 && $0.1.accuracy < 60) || $0.1.understanding <= 2 }
            .sorted { ($0.1.accuracy < 0 ? 100 : $0.1.accuracy) < ($1.1.accuracy < 0 ? 100 : $1.1.accuracy) }
        guard !weak.isEmpty else {
            return "No weak topics recorded. Mark topics in papers and mocks, rate your understanding, or score your revisions to find them."
        }
        return "Your weakest topics:\n" + weak.prefix(8).map { item in
            var why: [String] = []
            if item.1.hadMistakes { why.append("lost marks in a paper") }
            if item.1.accuracy >= 0 && item.1.accuracy < 60 { why.append("revision score \(Int(item.1.accuracy))%") }
            if item.1.understanding <= 2 { why.append("understanding \(item.1.understanding)/5") }
            return "• \(item.0): \(item.1.title) (\(why.joined(separator: ", ")))"
        }.joined(separator: "\n")
    }

    private static func hours(_ context: ModelContext) -> String {
        let report = Insights.hourReport(in: context)
        let sessions = Insights.studySessions(in: context)
        let timer = sessions.filter { $0.fromTimer }.reduce(0) { $0 + $1.minutes }
        var text = "\(String(format: "%.1f", report.doneHours)) hours of study recorded (\(DayTime.duration(timer)) by timer, the rest logged or ticked off) towards \(report.goalHours.formatted())."
        if let perDay = report.requiredPerDay {
            text += " Reaching the goal needs \(String(format: "%.1f", perDay)) hours a day: \(report.level.label.lowercased())."
        }
        return text
    }

    private static func deadlines(_ context: ModelContext) -> String {
        let horizon = Date.now.startOfDay.adding(days: 8)
        var lines: [String] = []
        for project in Records.all(Project.self, in: context).filter({ !$0.isDone && $0.deadline < horizon }).sorted(by: { $0.deadline < $1.deadline }) {
            lines.append("• \(project.title), \(project.deadline.dueText), \(DayTime.duration(project.remainingMinutes)) left")
        }
        for activity in Records.all(BusinessActivity.self, in: context) where !activity.isDone && (activity.due ?? .distantFuture) < horizon {
            lines.append("• Business: \(activity.title), \((activity.due ?? .now).dueText)")
        }
        for goal in Records.all(LongTermGoal.self, in: context) where goal.status == .active {
            for milestone in goal.milestones where !milestone.isDone && milestone.due < horizon {
                lines.append("• Goal step: \(milestone.title), \(milestone.due.dueText)")
            }
        }
        return lines.isEmpty ? "Nothing is due in the next 7 days." : "Due in the next 7 days:\n" + lines.joined(separator: "\n")
    }

    private static func business(_ context: ModelContext) -> String {
        let tasks = PlanBuilder.businessTasks(for: .now, in: context)
        guard !tasks.isEmpty else {
            return Records.all(Business.self, in: context).isEmpty
                ? "No business added yet. Add it in the Business tab."
                : "Nothing is due. Use the time for marketing or content that keeps customers coming."
        }
        return "For your business today:\n" + tasks.prefix(6).map { "• \($0.title) (\(DayTime.duration($0.minutes)))" }.joined(separator: "\n")
    }

    private static func gym(_ context: ModelContext) -> String {
        let profile = Records.profile(in: context)
        let done = Insights.workouts(inWeekOf: .now, in: context)
        let left = Date.now.startOfWeek.adding(days: 7).days(since: Date.now.startOfDay)
        if done >= profile.gymWeeklyTarget {
            return "Yes: \(done) of \(profile.gymWeeklyTarget) sessions this week. Rest days help you recover."
        }
        let needed = profile.gymWeeklyTarget - done
        if needed > left {
            return "\(done) of \(profile.gymWeeklyTarget) this week, with \(left) days left, so the target can't be met. Don't cram: start fresh on Monday."
        }
        return "\(done) of \(profile.gymWeeklyTarget) this week. \(needed) more in the \(left) days left."
    }

    private static func improve(_ context: ModelContext) -> String {
        var lines = Insights.recoveryConcerns(in: context)
        let week = Date.now.startOfDay.adding(days: -6)
        let stats = ReviewStats(start: week, end: Date.now.startOfDay.adding(days: 1), in: context)
        lines += stats.problems.prefix(2).map { "You noted: \($0)" }
        lines += stats.suggestions.prefix(3)
        let tasks = Records.all(PlanTask.self, in: context).filter { $0.day >= week && $0.isTrackable && $0.day < Date.now.startOfDay }
        if !tasks.isEmpty {
            let done = tasks.filter { $0.status == .done }.count
            let share = Double(done) / Double(tasks.count)
            lines.append("You finished \(Insights.percent(share)) of planned tasks this week." + (share < 0.6 ? " Plan a little less so the plan stays realistic." : ""))
        }
        return lines.isEmpty ? "Not enough history yet. Plan and review a few days first." : lines.joined(separator: "\n")
    }

    private static func goals(_ context: ModelContext) -> String {
        let active = Records.all(LongTermGoal.self, in: context).filter { $0.status == .active }
        let behind = active.filter { $0.isBehind }
        if active.isEmpty { return "No active goals. Add some in the Goals tab." }
        if behind.isEmpty { return "None of your \(active.count) active goals are behind." }
        return "Behind schedule:\n" + behind.map {
            "• \($0.title): \(Insights.percent($0.progress)) done, \(Insights.percent($0.expectedProgress)) of the time used"
        }.joined(separator: "\n")
    }

    private static func xp(_ context: ModelContext) -> String {
        let transactions = Records.all(XPTransaction.self, in: context)
        let total = XP.total(transactions)
        let level = Levels.info(xp: total)
        return "Today \(XP.total(transactions, since: Date.now.startOfDay)) XP, this week \(XP.total(transactions, since: Date.now.startOfWeek)) XP, \(total) XP in total. Level: \(level.title). Coins: \(Insights.coinBalance(in: context))."
    }

    private static func sleep(_ context: ModelContext) -> String {
        let records = Records.all(SleepRecord.self, in: context).filter { $0.day >= Date.now.startOfDay.adding(days: -6) }
        guard !records.isEmpty else { return "No sleep logged in the last week." }
        let average = records.reduce(0) { $0 + $1.minutes } / records.count
        let goal = SleepGuidance.recommendedHours(age: Records.profile(in: context).age)
        return "You averaged \(DayTime.duration(average)) over \(records.count) logged nights. \(goal.lowerBound)–\(goal.upperBound) hours is recommended for you."
    }
}

struct ChatMessage: Identifiable {
    var id: Int
    var mine: Bool
    var text: String
}

struct AssistantView: View {
    @Environment(\.modelContext) private var context
    @State private var messages: [ChatMessage] = []
    @State private var input = ""

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Offline assistant: answers come only from what's recorded on this iPhone. Nothing is sent online.",
                          systemImage: "lock.fill")
                        .font(.caption).foregroundStyle(Theme.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(OfflineAssistant.examples, id: \.self) { example in
                                Button(example) { ask(example) }
                                    .buttonStyle(.bordered)
                                    .font(.footnote)
                            }
                        }
                    }
                    ForEach(messages) { message in
                        HStack {
                            if message.mine { Spacer(minLength: 40) }
                            Text(message.text)
                                .padding(12)
                                .background(message.mine ? Theme.purple.opacity(0.8) : Theme.card,
                                            in: RoundedRectangle(cornerRadius: 16))
                                .textSelection(.enabled)
                            if !message.mine { Spacer(minLength: 40) }
                        }
                        .id(message.id)
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .onChange(of: messages.count) {
                if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                TextField("Ask about your plans and progress", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { ask(input) }
                Button("Ask", systemImage: "arrow.up.circle.fill") { ask(input) }
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
            .background(Theme.background)
        }
        .navigationTitle("Assistant")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func ask(_ question: String) {
        let text = question.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let base = (messages.last?.id ?? 0) + 1
        messages.append(ChatMessage(id: base, mine: true, text: text))
        messages.append(ChatMessage(id: base + 1, mine: false, text: OfflineAssistant.answer(text, in: context)))
        input = ""
    }
}
