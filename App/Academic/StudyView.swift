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
                summary
                revisions
                ForEach(subjects) { subject in
                    NavigationLink(value: subject) { SubjectCard(subject: subject, profile: profiles.first) }
                        .buttonStyle(.plain)
                }
                StudyHoursChart(sessions: sessions.filter { $0.category.isAcademic })
            }
            .navigationTitle("Study")
            .navigationDestination(for: Subject.self) { SubjectView(subject: $0) }
            .navigationDestination(for: SyllabusTopic.self) { TopicView(topic: $0) }
        }
    }

    private var summary: some View {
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
    var subject: Subject
    var profile: UserProfile?

    var body: some View {
        let pace = profile.flatMap { Insights.pace(for: subject, profile: $0) }
        Card {
            HStack {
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
            } else {
                Text("No topics yet").secondaryText()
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
            } else {
                Section {
                    Text("Paste the topic list from the official syllabus. Nothing is filled in for you, so what you track is what you will be examined on.")
                        .secondaryText()
                    Button("Paste syllabus", systemImage: "doc.on.clipboard") { isImporting = true }
                }
                .listRowBackground(Theme.card)
            }

            ForEach(subject.sortedUnits) { unit in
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

    private var papers: some View {
        Section("Past papers") {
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
                        Text(paper.title)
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

private struct TopicRow: View {
    @Environment(\.modelContext) private var context
    var topic: SyllabusTopic

    var body: some View {
        HStack(spacing: 12) {
            Button {
                TaskActions.setCompleted(topic, !topic.isCompleted, in: context)
            } label: {
                Image(systemName: topic.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(topic.isCompleted ? Theme.green : Theme.secondary)
                    .frame(width: 32, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(topic.isCompleted ? "Mark \(topic.title) as not done" : "Mark \(topic.title) as done")

            NavigationLink(value: topic) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(topic.title)
                    if let next = topic.nextRevision {
                        Text("Revision \(next.dueText)").secondaryText()
                    }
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
                Toggle("Completed", isOn: Binding(
                    get: { topic.isCompleted },
                    set: { TaskActions.setCompleted(topic, $0, in: context) }))
                Button("Start a focus session", systemImage: "timer") { isFocusing = true }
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
                    Button("I revised this today") { TaskActions.markRevised(topic, in: context) }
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
