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
    var subject: Subject
    @State private var title = ""
    @State private var date = Date.now
    @State private var marks: Double?
    @State private var outOf: Double? = 100
    @State private var minutes = 120
    @State private var weakAreas = ""
    @State private var weakTopics: Set<UUID> = []

    private var isValid: Bool {
        guard let marks, let outOf else { return false }
        return !title.isEmpty && outOf > 0 && marks >= 0 && marks <= outOf
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Paper, e.g. 2023 Paper I", text: $title)
                    DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                    HStack {
                        TextField("Marks", value: $marks, format: .number).keyboardType(.decimalPad)
                        Text("out of")
                        TextField("Total", value: $outOf, format: .number).keyboardType(.decimalPad)
                    }
                    DurationStepper(title: "Time taken", minutes: $minutes, range: 5...300, step: 5)
                }
                Section("Weak areas") {
                    TextField("What lost you marks?", text: $weakAreas, axis: .vertical)
                }
                if !subject.topics.isEmpty {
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
                        Text("Topics with mistakes")
                    } footer: {
                        Text("These come back for revision sooner.")
                    }
                }
            }
            .themedForm()
            .navigationTitle("Past paper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!isValid) }
            }
        }
    }

    private func save() {
        guard let marks, let outOf else { return }
        let paper = PastPaper(title: title, date: date, marks: marks, outOf: outOf, minutes: minutes, weakAreas: weakAreas)
        context.insert(paper)
        paper.subject = subject
        let exam = Records.profile(in: context).daysToExam
        for topic in subject.topics where weakTopics.contains(topic.uid) {
            topic.hadMistakes = true
            if topic.isCompleted {
                topic.scheduleRevision(from: topic.lastRevised ?? topic.completedAt ?? .now, daysToExam: exam)
            }
        }
        XP.award(.pastPaper, key: "paper-\(paper.uid)", note: "\(subject.name): \(title)", date: date, in: context)
        try? context.save()
        dismiss()
    }
}
