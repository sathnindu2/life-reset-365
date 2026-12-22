import LifeResetCore
import SwiftData
import SwiftUI

struct SyllabusImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var subject: Subject
    @State private var text = ""

    private var units: [ParsedUnit] { SyllabusParser.parse(text) }

    var body: some View {
        let units = self.units
        let count = units.reduce(0) { $0 + $1.topics.count }
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .font(.callout.monospaced())
                        .frame(minHeight: 200)
                    PasteButton(payloadType: String.self) { strings in
                        Task { @MainActor in text += strings.joined(separator: "\n") }
                    }
                } footer: {
                    Text("Start each unit with # and each topic with -\nIndent a - line to make it a subtopic. Rows like \"Unit, Topic\" work too.")
                }
                Section(count == 0 ? "Preview" : "\(units.count) units, \(count) topics") {
                    if count == 0 {
                        Text("# Unit name\n- First topic\n  - A subtopic\n- Second topic")
                            .font(.callout.monospaced())
                            .foregroundStyle(Theme.secondary)
                    }
                    ForEach(Array(units.enumerated()), id: \.offset) { _, unit in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(unit.title).font(.headline)
                            ForEach(Array(unit.topics.enumerated()), id: \.offset) { _, topic in
                                Text(topic.subtopics.isEmpty ? topic.title
                                     : "\(topic.title) (\(topic.subtopics.count) subtopics)").secondaryText()
                            }
                        }
                    }
                }
            }
            .themedForm()
            .navigationTitle(subject.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add topics") { save(units) }.disabled(count == 0)
                }
            }
        }
    }

    /// Adds to what is there. A topic whose name already exists in the unit is left alone.
    private func save(_ parsed: [ParsedUnit]) {
        var nextUnit = (subject.units.map { $0.order }.max() ?? -1) + 1
        for item in parsed {
            let unit: SyllabusUnit
            if let existing = subject.units.first(where: { $0.title.lowercased() == item.title.lowercased() }) {
                unit = existing
            } else {
                unit = SyllabusUnit(title: item.title, order: nextUnit)
                nextUnit += 1
                context.insert(unit)
                unit.subject = subject
            }
            var names = Set(unit.topics.map { $0.title.lowercased() })
            var nextTopic = (unit.topics.map { $0.order }.max() ?? -1) + 1
            for entry in item.topics where !names.contains(entry.title.lowercased()) {
                let topic = SyllabusTopic(title: entry.title, order: nextTopic)
                topic.isImported = true
                nextTopic += 1
                names.insert(entry.title.lowercased())
                context.insert(topic)
                topic.unit = unit
                for (index, name) in entry.subtopics.enumerated() {
                    let sub = Subtopic(title: name, order: index)
                    context.insert(sub)
                    sub.topic = topic
                }
            }
        }
        try? context.save()
        dismiss()
    }
}

struct PastPaperEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var subject: Subject?
    @State private var kind: PaperKind
    @State private var title = ""
    @State private var year = Calendar.current.component(.year, from: .now) - 1
    @State private var paperType = "Paper I"
    @State private var date = Date.now
    @State private var marks: Double?
    @State private var outOf: Double? = 100
    @State private var minutes = 180
    @State private var questionsDone = 0
    @State private var questionsTotal = 0
    @State private var weakAreas = ""
    @State private var mistakes = ""
    @State private var ranOutOfTime = false
    @State private var weakTopics: Set<UUID> = []

    init(subject: Subject? = nil, kind: PaperKind = .pastPaper) {
        _subject = State(initialValue: subject)
        _kind = State(initialValue: kind)
    }

    private var isValid: Bool {
        guard let marks, let outOf, subject != nil else { return false }
        return outOf > 0 && marks >= 0 && marks <= outOf
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Subject", selection: $subject) {
                        Text("Choose").tag(Subject?.none)
                        ForEach(subjects.filter { !$0.isFinalRevision }) { Text($0.name).tag(Subject?.some($0)) }
                    }
                    Picker("Type", selection: $kind) {
                        ForEach(PaperKind.allCases) { Text($0.label).tag($0) }
                    }
                    if kind == .pastPaper {
                        Stepper("Exam year: \(String(year))", value: $year, in: 1990...2030)
                    } else {
                        TextField("Name, e.g. Term 2 mock", text: $title)
                    }
                    Picker("Paper", selection: $paperType) {
                        ForEach(["Paper I", "Paper II", "MCQ", "Structured", "Essay", "Full paper"], id: \.self) { Text($0).tag($0) }
                    }
                    DatePicker("Date sat", selection: $date, in: ...Date.now, displayedComponents: .date)
                }
                Section("Result") {
                    HStack {
                        TextField("Marks", value: $marks, format: .number).keyboardType(.decimalPad)
                        Text("out of")
                        TextField("Total", value: $outOf, format: .number).keyboardType(.decimalPad)
                    }
                    DurationStepper(title: "Time taken", minutes: $minutes, range: 5...300, step: 5)
                    Stepper("Questions done: \(questionsDone)", value: $questionsDone, in: 0...200)
                    Stepper("Questions in paper: \(questionsTotal)", value: $questionsTotal, in: 0...200)
                    Toggle("Ran out of time", isOn: $ranOutOfTime)
                }
                Section("What went wrong") {
                    TextField("Mistakes you made", text: $mistakes, axis: .vertical)
                    TextField("Weak areas", text: $weakAreas, axis: .vertical)
                }
                if let subject, !subject.topics.isEmpty {
                    Section {
                        ForEach(subject.topics) { topic in
                            Button {
                                if weakTopics.contains(topic.uid) {
                                    weakTopics.remove(topic.uid)
                                } else {
                                    weakTopics.insert(topic.uid)
                                }
                            } label: {
                                Label(topic.title, systemImage: weakTopics.contains(topic.uid) ? "checkmark.square.fill" : "square")
                            }
                            .foregroundStyle(.primary)
                        }
                    } header: {
                        Text("Weak topics")
                    } footer: {
                        Text("These come back for revision sooner and are offered in your next plans.")
                    }
                }
            }
            .themedForm()
            .navigationTitle(kind.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!isValid) }
            }
        }
    }

    private func save() {
        guard let marks, let outOf, let subject else { return }
        let name = kind == .pastPaper ? "\(year) \(paperType)" : (title.isEmpty ? "\(kind.label) \(paperType)" : title)
        let paper = PastPaper(title: name, date: date, marks: marks, outOf: outOf, minutes: minutes, weakAreas: weakAreas)
        paper.kindRaw = kind.rawValue
        paper.year = kind == .pastPaper ? year : 0
        paper.paperType = paperType
        paper.questionsDone = questionsDone
        paper.questionsTotal = questionsTotal
        paper.mistakes = mistakes
        paper.ranOutOfTime = ranOutOfTime
        paper.weakTopicIDs = Array(weakTopics)
        context.insert(paper)
        paper.subject = subject
        let exam = Records.profile(in: context).daysToExam
        for topic in subject.topics where weakTopics.contains(topic.uid) {
            topic.hadMistakes = true
            topic.mistakesSince = date
            if topic.isCompleted {
                topic.statusRaw = TopicStatus.needsRevision.rawValue
                topic.scheduleRevision(from: topic.lastRevised ?? topic.completedAt ?? .now, daysToExam: exam)
            }
        }
        XP.award(.pastPaper, key: "paper-\(paper.uid)", note: "\(subject.name): \(name)", date: date, in: context)
        try? context.save()
        dismiss()
    }
}
