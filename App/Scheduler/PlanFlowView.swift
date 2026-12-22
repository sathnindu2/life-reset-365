import LifeResetCore
import SwiftData
import SwiftUI

/// The evening questionnaire. It opens with everything the app already knows filled in,
/// then shows a timetable that is only saved once approved.
struct PlanFlowView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @Query private var commitments: [Commitment]
    @Query private var profiles: [UserProfile]
    var target: PlanTarget

    @State private var answers = PlanAnswers()
    @State private var fullAnswers: PlanAnswers?
    @State private var isLoaded = false
    @State private var concerns: [String] = []
    @State private var draft: DraftPlan?
    @State private var isAddingProject = false

    var body: some View {
        NavigationStack {
            Group {
                if let draft {
                    DraftView(draft: draft, onBack: target.replan ? nil : { self.draft = nil },
                              onRebuild: { self.draft = rebuild() }) { approved in
                        PlanBuilder.approve(approved, answers: target.replan ? nil : answers, in: context)
                        Feedback.play(.complete)
                        dismiss()
                    }
                    .id(draft.result.blocks.map { $0.id })
                } else {
                    questions
                }
            }
            .navigationTitle(target.replan ? "Refit today" : "Plan \(target.day.dayTitle.lowercasedFirst)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .interactiveDismissDisabled()
        .onAppear(perform: load)
        .sheet(isPresented: $isAddingProject, onDismiss: refreshProjects) { ProjectEditor() }
    }

    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        if target.replan {
            draft = PlanBuilder.replanToday(in: context)
        } else {
            answers = PlanBuilder.startingAnswers(for: target.day, in: context)
            concerns = Insights.recoveryConcerns(in: context)
        }
    }

    private func refreshProjects() {
        let known = Set(answers.projects.map { $0.id })
        answers.projects += PlanBuilder.projectChoices(for: target.day, in: context).filter { !known.contains($0.id) }
    }

    // MARK: Questions

    private var questions: some View {
        Form {
            energySection
            daySection
            studySection
            if !answers.revisions.isEmpty { revisionSection }
            projectSection
            QuickTaskSection(title: "Business tasks", placeholder: "E.g. reply to customers, film a reel",
                             category: .business, items: $answers.business)
            if !answers.goalSteps.isEmpty { goalSection }
            gymSection
            appointmentSection
            QuickTaskSection(title: "Anything else", placeholder: "E.g. buy stationery",
                             category: .personal, items: $answers.extras)
            Section("Looking after yourself") {
                DurationStepper(title: "Skincare, hair, grooming", minutes: $answers.selfCareMinutes, range: 0...90, step: 5)
                DurationStepper(title: "Reading or a new skill", minutes: $answers.readingMinutes, range: 0...120)
                DurationStepper(title: "Free time", minutes: $answers.freeTimeMinutes, range: 0...240)
            }
        }
        .themedForm()
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Build timetable", icon: "wand.and.stars") {
                draft = PlanBuilder.draft(for: target.day, answers: answers, in: context)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Theme.background)
        }
    }

    private var energySection: some View {
        Section {
            Toggle("Keep it light (recovery day)", isOn: Binding(
                get: { answers.isRecoveryDay },
                set: { isOn in
                    if isOn {
                        fullAnswers = answers
                        answers = PlanBuilder.reducedForRecovery(answers)
                    } else if let full = fullAnswers {
                        answers = full
                    } else {
                        answers.isRecoveryDay = false
                    }
                }))
            ForEach(concerns, id: \.self) { concern in
                Label(concern, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.amber)
            }
        } footer: {
            Text("One study block, whatever is due now, one business task and your basics. It doesn't cost you any XP.")
        }
    }

    private var daySection: some View {
        let fixed = commitments.filter { $0.happens(on: target.day) }.sorted { $0.start < $1.start }
        return Section("Your day") {
            TimeField(title: "Wake up", minutes: $answers.wake)
            TimeField(title: "Bedtime", minutes: $answers.bedtime)
            ForEach(fixed) { item in
                LabeledContent(item.title, value: "\(DayTime.text(item.start))–\(DayTime.text(item.end))")
            }
        }
    }

    private var studySection: some View {
        Section {
            ForEach($answers.study) { $choice in
                StudyChoiceRow(choice: $choice, subject: subjects.first { $0.name == choice.subject })
            }
        } header: {
            Text("Study")
        } footer: {
            let total = answers.study.reduce(0) { $0 + $1.minutes }
            Text("\(DayTime.duration(total)) in total. Only the active subject is offered: locked subjects open once the one before is finished.")
        }
    }

    private var revisionSection: some View {
        Section("Revision due, 20 minutes each") {
            ForEach($answers.revisions) { $revision in
                Toggle(isOn: $revision.include) {
                    VStack(alignment: .leading) {
                        Text(revision.title)
                        Text(revision.subject).secondaryText()
                    }
                }
            }
        }
    }

    private var projectSection: some View {
        Section {
            ForEach($answers.projects) { $choice in
                VStack(alignment: .leading, spacing: 4) {
                    DurationStepper(title: choice.title, minutes: $choice.minutes, range: 0...300)
                    Text(dueText(choice.daysLeft)).secondaryText()
                    if choice.shortfall > 0 {
                        Text("Even at 4 hours a day, \(DayTime.duration(choice.shortfall)) won't fit before the deadline. Cut the scope or ask for more time.")
                            .font(.footnote).foregroundStyle(Theme.amber)
                    }
                }
            }
            Button("Add an assignment, report or project", systemImage: "plus") { isAddingProject = true }
        } header: {
            Text("Deadlines")
        } footer: {
            Text("Anything new coming up? Add it and time for it goes into this plan.")
        }
    }

    private func dueText(_ days: Int) -> String {
        switch days {
        case ..<0: return "Overdue"
        case 0: return "Due on this day"
        case 1: return "Due the day after"
        default: return "Due \(days) days later"
        }
    }

    private func rebuild() -> DraftPlan {
        target.replan ? PlanBuilder.replanToday(in: context)
            : PlanBuilder.draft(for: target.day, answers: answers, in: context)
    }

    private var goalSection: some View {
        Section {
            ForEach($answers.goalSteps) { $step in
                Toggle(isOn: $step.include) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                        Text("\(step.goal) · \(step.due.dueText) · \(DayTime.duration(step.minutes))").secondaryText()
                    }
                }
            }
        } header: {
            Text("Goal steps due soon")
        } footer: {
            Text("Ticking a step off in the plan ticks it off in Goals.")
        }
    }

    private var gymWeekText: String {
        let profile = Records.profile(in: context)
        let done = Insights.workouts(inWeekOf: target.day, in: context)
        return "\(done) of \(profile.gymWeeklyTarget) sessions done this week."
    }

    private var gymSection: some View {
        Section {
            Toggle("Training on this day", isOn: $answers.gym)
            if answers.gym {
                TimeField(title: "Start around", minutes: $answers.gymStart)
                DurationStepper(title: "Length", minutes: $answers.gymMinutes, range: 15...150)
                TextField("Exercises or muscle groups", text: $answers.gymFocus, axis: .vertical)
            }
        } header: {
            Text("Workout")
        } footer: {
            Text(gymWeekText)
        }
    }

    private var appointmentSection: some View {
        Section("One-off appointments") {
            ForEach($answers.oneOffs) { $item in
                VStack {
                    TextField("What is it?", text: $item.title)
                    TimeField(title: "Starts", minutes: $item.start)
                    TimeField(title: "Ends", minutes: $item.end)
                    DurationStepper(title: "Travel each way", minutes: $item.travelMinutes, range: 0...180, step: 5)
                    if item.end <= item.start {
                        Text("The end has to be after the start.").font(.footnote).foregroundStyle(Theme.amber)
                    }
                }
            }
            .onDelete { answers.oneOffs.remove(atOffsets: $0) }
            Button("Add an appointment", systemImage: "plus") { answers.oneOffs.append(OneOff()) }
        }
    }
}

extension String {
    /// "Tomorrow" becomes "tomorrow". Weekday names keep their capital.
    var lowercasedFirst: String {
        ["Today", "Tomorrow", "Yesterday"].contains(self) ? lowercased() : self
    }
}

private struct StudyChoiceRow: View {
    @Binding var choice: StudyChoice
    var subject: Subject?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DurationStepper(title: choice.subject, minutes: $choice.minutes, range: 0...600, step: 10)
            if choice.minutes > 0 {
                if let subject, !subject.lessons.isEmpty {
                    Picker("Lesson", selection: Binding(
                        get: { choice.lessonID },
                        set: { id in
                            let lesson = subject.lessons.first { $0.uid == id }
                            choice.lessonID = id
                            choice.lessonTitle = lesson?.title ?? ""
                            let topic = lesson?.sortedTopics.first { !$0.isCompleted }
                            choice.topicID = topic?.uid
                            choice.topicTitle = topic?.title ?? ""
                        })) {
                        ForEach(subject.lessons.filter { !$0.isSatisfied }) { Text($0.title).tag($0.uid) }
                    }
                }
                let topics = subject?.lessons.first { $0.uid == choice.lessonID }?.sortedTopics ?? subject?.nextTopics ?? []
                if !topics.isEmpty {
                    Picker("Topic", selection: Binding(
                        get: { choice.topicID },
                        set: { id in
                            choice.topicID = id
                            choice.topicTitle = topics.first { $0.uid == id }?.title ?? ""
                        })) {
                        Text("Any topic").tag(UUID?.none)
                        ForEach(topics) { Text($0.title).tag(UUID?.some($0.uid)) }
                    }
                } else if subject?.lessons.isEmpty ?? true {
                    TextField("Topic", text: $choice.topicTitle)
                }
                Picker("How", selection: $choice.modeRaw) {
                    Text("Theory").tag(TaskCategory.study.rawValue)
                    Text("Revision").tag(TaskCategory.revision.rawValue)
                    Text("Past paper").tag(TaskCategory.pastPaper.rawValue)
                }
                .pickerStyle(.segmented)
                TextField("What do you want to have done?", text: $choice.goal)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct QuickTaskSection: View {
    var title: String
    var placeholder: String
    var category: TaskCategory
    @Binding var items: [QuickTask]

    var body: some View {
        Section(title) {
            ForEach($items) { $item in
                VStack(alignment: .leading, spacing: 8) {
                    TextField(placeholder, text: $item.title)
                    DurationStepper(title: "Length", minutes: $item.minutes, range: 5...240, step: 5)
                    PriorityPicker(raw: $item.priorityRaw)
                }
                .padding(.vertical, 4)
            }
            .onDelete { items.remove(atOffsets: $0) }
            Button("Add a task", systemImage: "plus") {
                var item = QuickTask()
                item.categoryRaw = category.rawValue
                items.append(item)
            }
        }
    }
}

// MARK: - Timetable review

private struct DraftView: View {
    @State var draft: DraftPlan
    var onBack: (() -> Void)?
    var onRebuild: () -> Void
    var onApprove: (DraftPlan) -> Void
    @State private var editing: ScheduledBlock?

    private var blocks: [ScheduledBlock] { draft.result.blocks }

    var body: some View {
        List {
            if !draft.notes.isEmpty {
                Section("Why it looks like this") {
                    ForEach(draft.notes, id: \.self) { note in
                        Label(note, systemImage: "lightbulb").font(.subheadline)
                    }
                }
                .listRowBackground(Theme.card)
            }
            if !draft.result.warnings.isEmpty || !draft.result.unscheduled.isEmpty {
                Section("Check this") {
                    ForEach(Array(draft.result.warnings.enumerated()), id: \.offset) { _, warning in
                        Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.amber)
                    }
                    ForEach(draft.result.unscheduled) { item in
                        VStack(alignment: .leading) {
                            Text("\(item.task.title): \(DayTime.duration(item.minutesLeft)) left out")
                            Text(item.reason.label).secondaryText()
                        }
                    }
                }
                .listRowBackground(Theme.card)
            }
            Section {
                ForEach(blocks) { block in
                    Button { editing = block } label: { BlockRow(block: block) }
                        .buttonStyle(.plain)
                }
                .onDelete { draft.result.blocks.remove(atOffsets: $0) }
                Button("Add something", systemImage: "plus") { editing = newBlock() }
                Button("Build it again from scratch", systemImage: "arrow.clockwise", action: onRebuild)
            } header: {
                Text("Timetable")
            } footer: {
                Text("Tap to move or rename, swipe left to remove. Bedtime \(DayTime.text(draft.result.bedtime)).")
            }
            .listRowBackground(Theme.card)
        }
        .themedForm()
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                if let onBack { Button("Back", action: onBack).frame(minWidth: 70, minHeight: 50) }
                PrimaryButton("Approve plan", icon: "checkmark") { onApprove(draft) }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Theme.background)
        }
        .sheet(item: $editing) { block in
            BlockEditor(block: block, others: blocks.filter { $0.id != block.id }, bedtime: draft.result.bedtime) { save($0) }
        }
    }

    private func newBlock() -> ScheduledBlock {
        let start = min(blocks.last?.end ?? 1080, draft.result.bedtime - 30)
        return ScheduledBlock(sourceID: nil, title: "", category: .personal, start: start, end: start + 30,
                              priority: .medium, isFixed: false, part: 1, parts: 1)
    }

    /// Breaks give way to the block being placed. Nothing else may overlap; the editor checks that.
    private func save(_ block: ScheduledBlock) {
        var updated = blocks.filter { $0.id != block.id }
        updated.removeAll { $0.category == .rest && $0.start < block.end && block.start < $0.end }
        updated.append(block)
        draft.result.blocks = updated.sorted { $0.start < $1.start }
    }
}

private struct BlockRow: View {
    var block: ScheduledBlock

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .trailing) {
                Text(DayTime.text(block.start)).font(.subheadline.weight(.semibold))
                Text(DayTime.text(block.end)).font(.caption).foregroundStyle(Theme.secondary)
            }
            .monospacedDigit()
            .frame(width: 48, alignment: .trailing)
            Image(systemName: Theme.icon(block.category))
                .foregroundStyle(Theme.color(block.category))
                .frame(width: 24)
            Text(block.parts > 1 ? "\(block.title) (\(block.part)/\(block.parts))" : block.title)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

private struct BlockEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var block: ScheduledBlock
    var others: [ScheduledBlock]
    var bedtime: Int
    var onSave: (ScheduledBlock) -> Void

    private var clash: ScheduledBlock? {
        others.first { $0.category != .rest && $0.start < block.end && block.start < $0.end }
    }

    private var problem: String? {
        if block.title.trimmingCharacters(in: .whitespaces).isEmpty { return "Give it a name." }
        if let clash {
            return "Clashes with \(clash.title), \(DayTime.text(clash.start))–\(DayTime.text(clash.end))."
        }
        if block.end > bedtime { return "Ends after bedtime at \(DayTime.text(bedtime))." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $block.title)
                    Picker("Type", selection: $block.category) {
                        ForEach(TaskCategory.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    TimeField(title: "Starts", minutes: Binding(
                        get: { block.start },
                        set: { start in
                            let length = block.minutes
                            block.start = start
                            block.end = start + length
                        }))
                    DurationStepper(title: "Length", minutes: Binding(
                        get: { block.minutes }, set: { block.end = block.start + $0 }), range: 5...480, step: 5)
                } footer: {
                    if let problem { Text(problem).foregroundStyle(Theme.amber) }
                }
            }
            .themedForm()
            .navigationTitle("Edit block")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(block)
                        dismiss()
                    }
                    .disabled(problem != nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
