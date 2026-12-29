import Charts
import LifeResetCore
import SwiftData
import SwiftUI

struct StudyView: View {
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @Query private var profiles: [UserProfile]
    @Query private var sessions: [FocusSession]

    var body: some View {
        NavigationStack {
            Page {
                ProgramSummaryCard()
                PlanTodayCard()
                UpkeepCard()
                AcademicTools()
                revisions
                ForEach(subjects) { subject in
                    NavigationLink(value: subject) { SubjectCard(subject: subject, profile: profiles.first) }
                        .buttonStyle(.plain)
                }
                summary
                StudyHoursChart(sessions: sessions.filter { $0.category.isAcademic })
            }
            .navigationTitle("Academics")
            .navigationDestination(for: Subject.self) { SubjectView(subject: $0) }
            .navigationDestination(for: SyllabusTopic.self) { TopicView(topic: $0) }
        }
    }

    @ViewBuilder private var summary: some View {
        let days = subjects.flatMap { $0.lessons }.filter { $0.planDay > 0 }
        if !days.isEmpty {
            let done = days.filter { $0.isSatisfied }.count
            let share = Double(done) / Double(days.count)
            Card {
                HStack(spacing: 16) {
                    Ring(value: share, label: Insights.percent(share))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("The three guides").font(.headline)
                        Text("\(done) of \(days.count) days done, \(days.filter { $0.lessonStatus == .mastered }.count) mastered").secondaryText()
                        Text("\(DayTime.duration(minutes(days: 7))) this week, \(DayTime.duration(minutes(days: 30))) in 30 days")
                            .secondaryText()
                    }
                }
            }
        } else {
            topicSummary
        }
    }

    private var topicSummary: some View {
        let completion = Insights.syllabusCompletion(subjects)
        let remaining = subjects.reduce(0) { $0 + $1.remainingTopics.count }
        return Card {
            HStack(spacing: 16) {
                Ring(value: completion, label: completion.map(Insights.percent) ?? "–")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Whole syllabus").font(.headline)
                    if completion == nil {
                        Text("Open a subject and paste its syllabus to start tracking.").secondaryText()
                    } else {
                        Text("\(remaining) topics left").secondaryText()
                        Text("\(DayTime.duration(minutes(days: 7))) this week, \(DayTime.duration(minutes(days: 30))) in 30 days")
                            .secondaryText()
                    }
                }
            }
        }
    }

    @ViewBuilder private var revisions: some View {
        let due = subjects.flatMap { $0.dueRevisions }
        if !due.isEmpty {
            Card("Revise today") {
                ForEach(due.prefix(6)) { topic in RevisionRow(topic: topic) }
                if due.count > 6 { Text("\(due.count - 6) more are waiting").secondaryText() }
            }
        }
    }

    private func minutes(days: Int) -> Int {
        let from = Date.now.startOfDay.adding(days: 1 - days)
        return sessions.filter { $0.category.isAcademic && $0.start >= from }.reduce(0) { $0 + $1.minutes }
    }
}

private struct RevisionRow: View {
    @Environment(\.modelContext) private var context
    var topic: SyllabusTopic

    var body: some View {
        HStack {
            NavigationLink(value: topic) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(topic.title).multilineTextAlignment(.leading)
                    Text(topic.unit?.subject?.name ?? "").secondaryText()
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button("Done") { TaskActions.markRevised(topic, in: context) }
                .buttonStyle(.bordered)
        }
    }
}

private struct SubjectCard: View {
    @Environment(\.modelContext) private var context
    var subject: Subject
    var profile: UserProfile?

    var body: some View {
        let pace = profile.flatMap { Insights.pace(for: subject, profile: $0) }
        let state = Program.state(of: subject, in: context)
        Card {
            HStack {
                if let state {
                    Image(systemName: state == .completed ? "checkmark.circle.fill" : state == .active ? "play.circle.fill" : "lock.fill")
                        .foregroundStyle(state == .completed ? Theme.green : state == .active ? Theme.purple : Theme.secondary)
                }
                Text(subject.name).font(.headline)
                Spacer()
                if let pace {
                    Text(pace.status.label)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.color(pace.status))
                }
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.secondary)
            }
            if let pace {
                Bar(value: pace.actual, marker: pace.expected)
                Text("\(Insights.percent(pace.actual)) done, \(Insights.percent(pace.expected)) expected. "
                     + "\(subject.remainingTopics.count) topics left, about \(String(format: "%.1f", pace.topicsPerWeekNeeded)) a week.")
                    .secondaryText()
                if let next = subject.nextTopics.first {
                    Label("Next: \(next.title)", systemImage: "arrow.right.circle").font(.subheadline)
                }
            }
            if state != nil {
                let lessons = subject.lessons
                Text("\(lessons.filter { $0.isSatisfied }.count) of \(lessons.count) \(subject.isFinalRevision ? "parts" : "days") done · \(String(format: "%.0f", subject.budgetHours)) h budget")
                    .secondaryText()
                if state == .locked {
                    Text(Program.opensText(subject, in: context))
                        .font(.caption).foregroundStyle(Theme.amber)
                } else if state == .active, let lesson = Program.suggestedLesson(subject, in: context) {
                    Label(lesson.plan != nil && Program.planLesson(on: .now, in: context) == lesson ? "Today: \(lesson.title)" : "Next: \(lesson.title)",
                          systemImage: "arrow.right.circle").font(.subheadline)
                }
            } else if pace == nil {
                Text(subject.topics.isEmpty ? "No topics yet" : "\(subject.remainingTopics.count) topics left").secondaryText()
            }
        }
    }
}

struct StudyHoursChart: View {
    var sessions: [FocusSession]

    private struct Point: Identifiable {
        let id = UUID()
        let day: Date
        let subject: String
        let hours: Double
    }

    private var points: [Point] {
        let from = Date.now.startOfDay.adding(days: -13)
        let recent = sessions.filter { $0.start >= from }
        let groups = Dictionary(grouping: recent) { "\($0.start.dayKey)|\($0.subjectName)" }
        return groups.values.compactMap { items in
            guard let first = items.first else { return nil }
            let minutes = items.reduce(0) { $0 + $1.minutes }
            return Point(day: first.start.startOfDay,
                         subject: first.subjectName.isEmpty ? "Other" : first.subjectName,
                         hours: Double(minutes) / 60)
        }
        .sorted { $0.day < $1.day }
    }

    var body: some View {
        let points = self.points
        if !points.isEmpty {
            Card("Study hours, last 14 days") {
                Chart(points) { point in
                    BarMark(x: .value("Day", point.day, unit: .day), y: .value("Hours", point.hours))
                        .foregroundStyle(by: .value("Subject", point.subject))
                }
                .chartForegroundStyleScale(range: [Theme.purple, Theme.blue, Theme.green, Theme.amber])
                .frame(height: 180)
            }
        }
    }
}

// MARK: - Subject

struct SubjectView: View {
    @Environment(\.modelContext) private var context
    @Bindable var subject: Subject
    @Query private var profiles: [UserProfile]
    @State private var isImporting = false
    @State private var isAddingPaper = false
    @State private var isAddingUnit = false
    @State private var newUnit = ""
    @State private var unitForTopic: SyllabusUnit?
    @State private var newTopic = ""

    var body: some View {
        List {
            if let profile = profiles.first, let pace = Insights.pace(for: subject, profile: profile) {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(pace.status.label).font(.headline).foregroundStyle(Theme.color(pace.status))
                        Bar(value: pace.actual, marker: pace.expected)
                        Text("The white line is where you should be on day \(profile.dayNumber).").secondaryText()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Theme.card)
            } else if !subject.isFinalRevision && subject.topics.isEmpty {
                Section {
                    Text("Paste the topic list from the official syllabus. Nothing is filled in for you, so what you track is what you will be examined on.")
                        .secondaryText()
                    Button("Paste syllabus", systemImage: "doc.on.clipboard") { isImporting = true }
                }
                .listRowBackground(Theme.card)
            }

            Section {
                NavigationLink { SubjectAssessmentView(subject: subject) } label: {
                    Label("Assessment: understanding, marks, weak areas", systemImage: "list.clipboard")
                }
                let counts = Dictionary(grouping: subject.topics) { $0.status }.mapValues { $0.count }
                if !subject.topics.isEmpty {
                    Text(TopicStatus.allCases.compactMap { status in
                        counts[status].map { "\($0) \(status.label.lowercased())" }
                    }.joined(separator: ", "))
                    .secondaryText()
                }
            }
            .listRowBackground(Theme.card)

            if subject.stageIndex >= 0 { lessonsSection }

            ForEach(subject.sortedUnits.filter { !$0.isProgramLesson }) { unit in
                Section(unit.title) {
                    ForEach(unit.sortedTopics) { topic in TopicRow(topic: topic) }
                        .onDelete { offsets in
                            let topics = unit.sortedTopics
                            for index in offsets { context.delete(topics[index]) }
                            try? context.save()
                        }
                    Button("Add topic", systemImage: "plus") { unitForTopic = unit }
                }
                .listRowBackground(Theme.card)
            }

            papers
        }
        .themedForm()
        .navigationTitle(subject.name)
        .toolbar {
            Menu("Add", systemImage: "plus") {
                Button("Paste syllabus", systemImage: "doc.on.clipboard") { isImporting = true }
                Button("New unit", systemImage: "folder.badge.plus") { isAddingUnit = true }
                Button("Past paper result", systemImage: "doc.text") { isAddingPaper = true }
            }
        }
        .sheet(isPresented: $isImporting) { SyllabusImportView(subject: subject) }
        .sheet(isPresented: $isAddingPaper) { PastPaperEditor(subject: subject) }
        .alert("New unit", isPresented: $isAddingUnit) {
            TextField("Unit name", text: $newUnit)
            Button("Add", action: addUnit)
            Button("Cancel", role: .cancel) { newUnit = "" }
        }
        .alert("New topic", isPresented: Binding(get: { unitForTopic != nil },
                                                 set: { if !$0 { unitForTopic = nil } }),
               presenting: unitForTopic) { unit in
            TextField("Topic name", text: $newTopic)
            Button("Add") { addTopic(to: unit) }
            Button("Cancel", role: .cancel) { newTopic = "" }
        }
    }

    @ViewBuilder private var lessonsSection: some View {
        let state = Program.state(of: subject, in: context)
        let counted = Program.countedSessions(in: context)
        let budget = Program.budget(subject: subject, counted)
        Section {
            if state == .locked {
                Label("\(Program.opensText(subject, in: context)). Hours alone never open it.",
                      systemImage: "lock.fill")
                    .foregroundStyle(Theme.amber)
            }
            LabeledContent("Hours", value: "\(String(format: "%.1f", budget.spent)) of \(String(format: "%.0f", budget.allocated)) · \(String(format: "%.0f", budget.remaining)) left")
            if let target = Program.targetDate(subject, in: context), state != .completed {
                LabeledContent("Day 30", value: target.formatted(date: .abbreviated, time: .omitted))
            }
            ForEach(subject.lessons) { lesson in
                NavigationLink { LessonView(lesson: lesson) } label: {
                    LessonRow(lesson: lesson, spentHours: Program.budget(lesson: lesson, counted).spent, date: Program.date(of: lesson, in: context))
                }
            }
        } header: {
            Text(subject.isFinalRevision ? "Until the exam" : "30 days from your guide")
        } footer: {
            Text(subject.isFinalRevision ? "Weekly past papers from the guides' after-Day-30 advice, until the exam."
                 : "A day is done when its tasks are ticked and its pass mark is met, or the lost questions were redone next morning.")
        }
        .listRowBackground(Theme.card)
    }

    private var papers: some View {
        Section("Papers and mocks") {
            let sorted = subject.papers.sorted { $0.date > $1.date }
            if sorted.count >= 2 {
                Chart(sorted) { paper in
                    LineMark(x: .value("Date", paper.date), y: .value("Percent", paper.percent))
                    PointMark(x: .value("Date", paper.date), y: .value("Percent", paper.percent))
                }
                .chartYScale(domain: 0...100)
                .frame(height: 140)
            }
            ForEach(sorted) { paper in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(paper.kind == .pastPaper ? paper.title : "\(paper.kind.label): \(paper.title)")
                        Spacer()
                        Text("\(Int(paper.percent.rounded()))%").font(.headline).monospacedDigit()
                    }
                    Text("\(paper.date.formatted(date: .abbreviated, time: .omitted)), \(DayTime.duration(paper.minutes))")
                        .secondaryText()
                    if !paper.weakAreas.isEmpty { Text("Weak: \(paper.weakAreas)").secondaryText() }
                }
            }
            .onDelete { offsets in
                for index in offsets {
                    XP.revoke("paper-\(sorted[index].uid)", in: context)
                    context.delete(sorted[index])
                }
                try? context.save()
            }
            Button("Add a result", systemImage: "plus") { isAddingPaper = true }
        }
        .listRowBackground(Theme.card)
    }

    private func addUnit() {
        let title = newUnit.trimmingCharacters(in: .whitespaces)
        newUnit = ""
        guard !title.isEmpty else { return }
        let unit = SyllabusUnit(title: title, order: (subject.units.map { $0.order }.max() ?? -1) + 1)
        context.insert(unit)
        unit.subject = subject
        try? context.save()
    }

    private func addTopic(to unit: SyllabusUnit) {
        let title = newTopic.trimmingCharacters(in: .whitespaces)
        newTopic = ""
        guard !title.isEmpty else { return }
        let topic = SyllabusTopic(title: title, order: (unit.topics.map { $0.order }.max() ?? -1) + 1)
        context.insert(topic)
        topic.unit = unit
        try? context.save()
    }
}

struct TopicRow: View {
    @Environment(\.modelContext) private var context
    var topic: SyllabusTopic

    var body: some View {
        HStack(spacing: 12) {
            Menu {
                ForEach(TopicStatus.allCases) { status in
                    Button(status.label, systemImage: status.icon) {
                        TaskActions.setStatus(topic, status, in: context)
                    }
                }
            } label: {
                Image(systemName: topic.status.icon)
                    .font(.title3)
                    .foregroundStyle(TopicStatusStyle.color(topic.status))
                    .frame(width: 32, height: 36)
            }
            .accessibilityLabel("\(topic.title), \(topic.status.label). Change status")

            NavigationLink(value: topic) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(topic.title)
                    HStack(spacing: 6) {
                        Text(topic.status.label)
                        if let next = topic.nextRevision, topic.isCompleted {
                            Text("· revision \(next.dueText)")
                        }
                        if !topic.isImported { Text("· added by you") }
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                }
            }
        }
    }
}

// MARK: - Topic

struct TopicView: View {
    @Environment(\.modelContext) private var context
    @Bindable var topic: SyllabusTopic
    @State private var newSubtopic = ""
    @State private var isFocusing = false

    var body: some View {
        Form {
            Section {
                Picker("Status", selection: Binding(
                    get: { topic.status },
                    set: { TaskActions.setStatus(topic, $0, in: context) })) {
                    ForEach(TopicStatus.allCases) { Text($0.label).tag($0) }
                }
                Button("Start a focus session", systemImage: "timer") { isFocusing = true }
            } footer: {
                Text(topic.isImported ? "From the syllabus you pasted." : "Added by you, not from a pasted syllabus.")
            }
            Section("How it's going") {
                RatingPicker(title: "Understanding", value: $topic.understanding, low: "Lost", high: "Could teach it")
                RatingPicker(title: "Difficulty", value: $topic.difficulty, low: "Easy", high: "Hard")
                PriorityPicker(raw: $topic.priorityRaw)
            }
            Section("Revision") {
                LabeledContent("Last studied", value: dateText(topic.lastStudied))
                LabeledContent("Times revised", value: "\(topic.timesRevised)")
                if topic.isCompleted {
                    LabeledContent("Next revision", value: dateText(topic.nextRevision))
                    if topic.accuracy >= 0 {
                        LabeledContent("Last revision score", value: "\(Int(topic.accuracy))%")
                    }
                    RevisionScoreRow(topic: topic)
                } else {
                    Text("Revision dates start once the topic is completed.").secondaryText()
                }
            }
            Section("Subtopics") {
                ForEach(topic.sortedSubtopics) { item in
                    Button {
                        item.isDone.toggle()
                        try? context.save()
                    } label: {
                        Label(item.title, systemImage: item.isDone ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(item.isDone ? Theme.green : .primary)
                    }
                }
                .onDelete { offsets in
                    let items = topic.sortedSubtopics
                    for index in offsets { context.delete(items[index]) }
                    try? context.save()
                }
                TextField("Add a subtopic", text: $newSubtopic).onSubmit(addSubtopic)
            }
            Section("Notes") {
                TextField("Anything to remember", text: $topic.notes, axis: .vertical).lineLimit(3...10)
            }
        }
        .themedForm()
        .navigationTitle(topic.title)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: topic.understanding) { updateRevision() }
        .onChange(of: topic.difficulty) { updateRevision() }
        .fullScreenCover(isPresented: $isFocusing) {
            FocusView(title: topic.title, category: topic.isCompleted ? .revision : .study,
                      subject: topic.unit?.subject?.name ?? "", linkedID: topic.uid)
        }
    }

    private func updateRevision() {
        guard topic.isCompleted else { return }
        topic.scheduleRevision(from: topic.lastRevised ?? topic.completedAt ?? .now,
                               daysToExam: Records.profile(in: context).daysToExam)
        try? context.save()
    }

    private func dateText(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .omitted) ?? "Not yet"
    }

    private func addSubtopic() {
        let title = newSubtopic.trimmingCharacters(in: .whitespaces)
        newSubtopic = ""
        guard !title.isEmpty else { return }
        let item = Subtopic(title: title, order: (topic.subtopics.map { $0.order }.max() ?? -1) + 1)
        context.insert(item)
        item.topic = topic
        try? context.save()
    }
}

enum TopicStatusStyle {
    static func color(_ status: TopicStatus) -> Color {
        switch status {
        case .notStarted: return Theme.secondary
        case .learning: return Theme.blue
        case .completed: return Theme.green
        case .needsRevision: return Theme.amber
        case .strong: return Theme.purple
        }
    }
}

/// Marks a revision done, with an optional self-marked score.
private struct RevisionScoreRow: View {
    @Environment(\.modelContext) private var context
    var topic: SyllabusTopic
    @State private var score: Double = 70
    @State private var addsScore = false

    var body: some View {
        Toggle("Record how well it went", isOn: $addsScore)
        if addsScore {
            VStack(alignment: .leading) {
                Text("Score: \(Int(score))%")
                Slider(value: $score, in: 0...100, step: 5)
            }
        }
        Button("I revised this today") {
            TaskActions.markRevised(topic, score: addsScore ? score : nil, in: context)
        }
    }
}

/// Shortcuts at the top of Academics.
struct AcademicTools: View {
    @State private var isTiming = false
    @State private var isLogging = false

    var body: some View {
        Card {
            HStack(spacing: 10) {
                Button { isTiming = true } label: {
                    Label("Study timer", systemImage: "timer").frame(maxWidth: .infinity, minHeight: 40)
                }
                Button { isLogging = true } label: {
                    Label("Log time", systemImage: "square.and.pencil").frame(maxWidth: .infinity, minHeight: 40)
                }
            }
            .buttonStyle(.bordered)
            NavigationLink { StudyHoursView() } label: { Label("Hours by subject and week", systemImage: "chart.bar") }
            NavigationLink { ExamsView() } label: { Label("Past papers and mock exams", systemImage: "doc.text.fill") }
            NavigationLink { ReadinessView() } label: { Label("District Rank readiness", systemImage: "chart.line.uptrend.xyaxis") }
            NavigationLink { ProgramDashboardView() } label: { Label("Study plan and hour countdown", systemImage: "hourglass.bottomhalf.filled") }
            NavigationLink { LecturesView() } label: { Label("Lectures", systemImage: "person.wave.2") }
            NavigationLink { StudySessionsView() } label: { Label("Sessions and corrections", systemImage: "clock.arrow.circlepath") }
        }
        .fullScreenCover(isPresented: $isTiming) { StudyTimerStart() }
        .sheet(isPresented: $isLogging) { ManualStudyEditor() }
    }
}
