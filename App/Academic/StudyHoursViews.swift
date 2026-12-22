import Charts
import LifeResetCore
import SwiftData
import SwiftUI

// MARK: - 6,000-hour dashboard

struct StudyHoursView: View {
    @Environment(\.modelContext) private var context
    @Query private var sessions: [FocusSession]
    @Query private var profiles: [UserProfile]
    @State private var isChangingGoal = false

    private var study: [FocusSession] { sessions.filter { $0.category.isAcademic } }

    var body: some View {
        let report = Insights.hourReport(in: context)
        Page {
            Card {
                HStack(spacing: 18) {
                    Ring(value: report.progress, label: Insights.percent(report.progress), size: 96)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(String(format: "%.1f", report.doneHours)) hours").font(.title2.weight(.bold))
                        Text("of \(report.goalHours.formatted()) · \(Int(report.remainingHours.rounded()).formatted()) left").secondaryText()
                        Text("\(report.daysLeft) days to go").secondaryText()
                    }
                }
                split
            }
            requirementCard(report)
            averagesCard
            subjectCard
            trendCard
        }
        .navigationTitle("Study hours")
        .sheet(isPresented: $isChangingGoal) {
            if let profile = profiles.first { HourGoalEditor(profile: profile, suggested: report.sustainableGoal) }
        }
    }

    private var split: some View {
        let timer = study.filter { $0.fromTimer }.reduce(0) { $0 + $1.minutes }
        let logged = study.filter { !$0.fromTimer }.reduce(0) { $0 + $1.minutes }
        return HStack {
            Label("Timer: \(DayTime.duration(timer))", systemImage: "timer")
            Spacer()
            Label("Logged: \(DayTime.duration(logged))", systemImage: "square.and.pencil")
        }
        .font(.caption)
        .foregroundStyle(Theme.secondary)
    }

    private func requirementCard(_ report: HourTargetReport) -> some View {
        Card("What it takes") {
            if let perDay = report.requiredPerDay {
                Text("\(String(format: "%.1f", perDay)) hours a day, every day, from today.").font(.headline)
                Label(report.level.label, systemImage: report.level == .comfortable ? "checkmark.circle" : "exclamationmark.triangle")
                    .foregroundStyle(report.level == .comfortable ? Theme.green
                                     : report.level == .demanding ? Theme.blue : Theme.amber)
                if report.level == .veryHigh || report.level == .unrealistic {
                    Text("That leaves too little time for school, sleep and rest. At a steady \(Int(StudyHourPlanner.sustainableHoursPerDay)) hours a day you'd reach about \(report.sustainableGoal.formatted()) hours by the exam. Hours alone don't decide a rank: papers, mocks and fixing weak topics matter more.")
                        .secondaryText()
                    Button("Change my goal") { isChangingGoal = true }.buttonStyle(.bordered)
                }
            } else {
                Text(report.level.label).font(.headline)
            }
            Text("Only real study counts: timer sessions, time you log, and planned study blocks you tick off. Breaks and paused time never count.")
                .font(.caption).foregroundStyle(Theme.secondary)
        }
    }

    private var averagesCard: some View {
        let today = Date.now.startOfDay
        func average(days: Int) -> Double {
            let from = today.adding(days: 1 - days)
            return Double(study.filter { $0.start >= from }.reduce(0) { $0 + $1.minutes }) / 60 / Double(days)
        }
        return Card("Daily average") {
            HStack {
                figure("7 days", average(days: 7))
                figure("30 days", average(days: 30))
                figure("90 days", average(days: 90))
            }
            Text("Weekly average over 30 days: \(String(format: "%.1f", average(days: 30) * 7)) h. Monthly: \(String(format: "%.0f", average(days: 30) * 30)) h.")
                .secondaryText()
        }
    }

    private func figure(_ label: String, _ hours: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(format: "%.1f h", hours)).font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct SubjectHours: Identifiable {
        var subject: String
        var hours: Double
        var id: String { subject }
    }

    private var subjectCard: some View {
        let groups = Dictionary(grouping: study) { $0.subjectName.isEmpty ? "Not linked to a subject" : $0.subjectName }
        let rows = groups.map { SubjectHours(subject: $0.key, hours: Double($0.value.reduce(0) { $0 + $1.minutes }) / 60) }
            .sorted { $0.hours > $1.hours }
        return Card("By subject") {
            if rows.isEmpty {
                Text("No study logged yet.").secondaryText()
            } else {
                Chart(rows) { row in
                    BarMark(x: .value("Hours", row.hours), y: .value("Subject", row.subject))
                        .foregroundStyle(Theme.purple)
                        .annotation(position: .trailing) { Text(String(format: "%.1f", row.hours)).font(.caption) }
                }
                .frame(height: CGFloat(rows.count) * 44 + 20)
            }
        }
    }

    private struct WeekPoint: Identifiable {
        var week: Date
        var hours: Double
        var id: Date { week }
    }

    private var trendCard: some View {
        let thisWeek = Date.now.startOfWeek
        let weeks = (0..<12).reversed().map { thisWeek.adding(days: -7 * $0) }
        let points = weeks.map { start in
            WeekPoint(week: start, hours: Double(study.filter { $0.start >= start && $0.start < start.adding(days: 7) }
                .reduce(0) { $0 + $1.minutes }) / 60)
        }
        return Card("Hours per week, last 12 weeks") {
            Chart(points) { point in
                BarMark(x: .value("Week", point.week, unit: .weekOfYear), y: .value("Hours", point.hours))
                    .foregroundStyle(Theme.accent)
            }
            .frame(height: 160)
        }
    }
}

private struct HourGoalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var profile: UserProfile
    var suggested: Int
    @State private var goal = 6000

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("\(goal.formatted()) hours", value: $goal, in: 100...10000, step: 100)
                    Button("Use the sustainable figure: \(suggested.formatted()) hours") { goal = max(100, suggested) }
                } footer: {
                    Text("Your goal only changes when you tap Save.")
                }
            }
            .themedForm()
            .navigationTitle("Study-hour goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        profile.studyHourGoal = goal
                        dismiss()
                    }
                }
            }
            .onAppear { goal = profile.studyHourGoal }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Sessions

struct StudySessionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \FocusSession.start, order: .reverse) private var sessions: [FocusSession]
    @State private var isLogging = false

    var body: some View {
        List {
            if sessions.isEmpty {
                ContentUnavailableView("No sessions yet", systemImage: "timer",
                                       description: Text("Use the study timer or log time you studied."))
                    .listRowBackground(Color.clear)
            }
            ForEach(sessions.prefix(300)) { session in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(session.title.isEmpty ? session.category.label : session.title)
                        Spacer()
                        Text(DayTime.duration(session.minutes)).monospacedDigit()
                    }
                    HStack(spacing: 6) {
                        Image(systemName: session.fromTimer ? "timer" : "square.and.pencil")
                        Text(session.fromTimer ? "Timer" : (session.taskID == nil ? "Logged by hand" : "Ticked off in plan"))
                        if !session.subjectName.isEmpty { Text("· \(session.subjectName)") }
                        Text("· \(session.start.formatted(date: .abbreviated, time: .shortened))")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                }
                .listRowBackground(Theme.card)
            }
            .onDelete { offsets in
                let items = Array(sessions.prefix(300))
                let days = Set(offsets.map { items[$0].start.startOfDay })
                let linked = offsets.compactMap { items[$0].linkedID }
                for index in offsets { context.delete(items[index]) }
                try? context.save()
                for day in days { XP.syncFocus(on: day, in: context) }
                for id in linked { TaskActions.syncProject(id, in: context) }
                try? context.save()
            }
        }
        .themedForm()
        .navigationTitle("Sessions")
        .toolbar { Button("Log time", systemImage: "plus") { isLogging = true } }
        .sheet(isPresented: $isLogging) { ManualStudyEditor() }
    }
}

/// Time studied without the timer. Saved as a logged session, kept apart from timer sessions.
struct ManualStudyEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var subject: Subject?
    @State private var topic: SyllabusTopic?
    @State private var mode: TaskCategory = .study
    @State private var date = Date.now
    @State private var minutes = 60

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Subject", selection: $subject) {
                        Text("Choose").tag(Subject?.none)
                        ForEach(subjects) { Text($0.name).tag(Subject?.some($0)) }
                    }
                    if let subject, !subject.topics.isEmpty {
                        Picker("Topic", selection: $topic) {
                            Text("None").tag(SyllabusTopic?.none)
                            ForEach(subject.topics) { Text($0.title).tag(SyllabusTopic?.some($0)) }
                        }
                    }
                    Picker("Kind", selection: $mode) {
                        Text("Theory").tag(TaskCategory.study)
                        Text("Revision").tag(TaskCategory.revision)
                        Text("Past paper").tag(TaskCategory.pastPaper)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    DatePicker("When", selection: $date, in: ...Date.now)
                    DurationStepper(title: "Focused time", minutes: $minutes, range: 5...300, step: 5)
                } footer: {
                    Text("Only count time you actually spent studying, not breaks. It's marked as logged by hand.")
                }
            }
            .themedForm()
            .navigationTitle("Log study time")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: subject) { topic = nil }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(subject == nil) }
            }
        }
    }

    private func save() {
        guard let subject else { return }
        let start = date.addingTimeInterval(-Double(minutes * 60))
        let session = FocusSession(start: start, plannedMinutes: minutes, minutes: minutes, category: mode,
                                   title: topic.map { "\(subject.name): \($0.title)" } ?? subject.name)
        session.fromTimer = false
        session.subjectName = subject.name
        session.linkedID = topic?.uid
        context.insert(session)
        topic?.lastStudied = date
        try? context.save()
        XP.syncFocus(on: start, in: context)
        try? context.save()
        dismiss()
    }
}

/// Picks what to study, then opens the timer.
struct StudyTimerStart: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var subject: Subject?
    @State private var topic: SyllabusTopic?
    @State private var mode: TaskCategory = .study
    @State private var started = false

    var body: some View {
        if started || ActiveFocus.load() != nil {
            FocusView(title: title, category: mode, subject: subject?.name ?? "", linkedID: topic?.uid)
        } else {
            NavigationStack {
                Form {
                    Picker("Subject", selection: $subject) {
                        Text("Choose").tag(Subject?.none)
                        ForEach(subjects) { Text($0.name).tag(Subject?.some($0)) }
                    }
                    if let subject, !subject.topics.isEmpty {
                        Picker("Topic", selection: $topic) {
                            Text("None").tag(SyllabusTopic?.none)
                            ForEach(subject.nextTopics + subject.topics.filter { $0.isCompleted }) {
                                Text($0.title).tag(SyllabusTopic?.some($0))
                            }
                        }
                    }
                    Picker("Kind", selection: $mode) {
                        Text("Theory").tag(TaskCategory.study)
                        Text("Revision").tag(TaskCategory.revision)
                        Text("Past paper").tag(TaskCategory.pastPaper)
                    }
                    .pickerStyle(.segmented)
                }
                .themedForm()
                .navigationTitle("Study timer")
                .navigationBarTitleDisplayMode(.inline)
                .onChange(of: subject) { topic = nil }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Next") { started = true }.disabled(subject == nil)
                    }
                }
            }
        }
    }

    private var title: String {
        guard let subject else { return "Study" }
        return topic.map { "\(subject.name): \($0.title)" } ?? subject.name
    }
}

// MARK: - Assessment

struct SubjectAssessmentView: View {
    @Bindable var subject: Subject

    var body: some View {
        Form {
            Section {
                RatingPicker(title: "Understanding", value: $subject.understanding, low: "Weak", high: "Strong")
                RatingPicker(title: "Confidence", value: $subject.confidence, low: "Low", high: "High")
                Picker("Target grade", selection: $subject.targetGrade) {
                    ForEach(["A", "B", "C", "S"], id: \.self) { Text($0).tag($0) }
                }
            }
            Section {
                Toggle("I have a recent mark", isOn: Binding(
                    get: { subject.recentMark >= 0 },
                    set: { subject.recentMark = $0 ? max(subject.recentMark, 50) : -1 }))
                if subject.recentMark >= 0 {
                    Stepper("Recent exam mark: \(Int(subject.recentMark))%", value: $subject.recentMark, in: 0...100, step: 1)
                }
            } footer: {
                Text("Your latest school or tuition exam. For full results, add them as papers or mocks.")
            }
            Section("Notes") {
                TextField("Weak areas", text: $subject.weakAreas, axis: .vertical)
                TextField("Study resources (books, classes, videos)", text: $subject.resources, axis: .vertical)
                TextField("Past-paper experience", text: $subject.pastPaperExperience, axis: .vertical)
            }
            Section {
                Text("Set each topic to Not started, Learning, Completed, Needs revision or Strong understanding from the subject page. Your starting point is measured from what you mark here, so you don't start from zero.")
                    .secondaryText()
            }
        }
        .themedForm()
        .navigationTitle("\(subject.name) assessment")
        .navigationBarTitleDisplayMode(.inline)
    }
}
