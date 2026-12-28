import Charts
import LifeResetCore
import SwiftData
import SwiftUI

// MARK: - Choosing what a session was for

struct StudySelection {
    var subject: Subject?
    var lesson: SyllabusUnit?
    var topic: SyllabusTopic?
    var type: StudyType = .theory
    var notes = ""

    /// Subject always; a lesson when the subject has lessons; a topic when the lesson has topics.
    var problem: String? {
        guard let subject else { return "Choose a subject." }
        if !subject.lessons.isEmpty && lesson == nil { return "Choose a lesson." }
        if let lesson, !lesson.topics.isEmpty, topic == nil { return "Choose a topic." }
        return nil
    }

    var title: String {
        guard let subject else { return "Study" }
        if let topic { return "\(subject.name): \(topic.title)" }
        if let lesson { return "\(subject.name): \(lesson.title)" }
        return subject.name
    }
}

struct StudySelectionFields: View {
    @Binding var selection: StudySelection
    var subjects: [Subject]

    var body: some View {
        Section {
            Picker("Subject", selection: Binding(
                get: { selection.subject },
                set: { selection.subject = $0; selection.lesson = nil; selection.topic = nil })) {
                Text("Choose").tag(Subject?.none)
                ForEach(subjects) { Text($0.name).tag(Subject?.some($0)) }
            }
            if let subject = selection.subject, !subject.lessons.isEmpty {
                Picker("Lesson", selection: Binding(
                    get: { selection.lesson },
                    set: { selection.lesson = $0; selection.topic = nil })) {
                    Text("Choose").tag(SyllabusUnit?.none)
                    ForEach(subject.lessons) { lesson in
                        Text(lesson.title).tag(SyllabusUnit?.some(lesson))
                    }
                }
            }
            if let lesson = selection.lesson, !lesson.topics.isEmpty {
                Picker("Topic", selection: $selection.topic) {
                    Text("Choose").tag(SyllabusTopic?.none)
                    ForEach(lesson.sortedTopics) { Text($0.title).tag(SyllabusTopic?.some($0)) }
                }
            }
            Picker("Study type", selection: $selection.type) {
                ForEach(StudyType.allCases) { Text($0.label).tag($0) }
            }
        } header: {
            Text("What you studied")
        } footer: {
            if let problem = selection.problem { Text(problem).foregroundStyle(Theme.amber) }
        }
        Section("Notes (optional)") {
            TextField("What you covered, what to fix next time", text: $selection.notes, axis: .vertical)
        }
    }
}

@MainActor
extension Program {
    /// Saves one study session. A timer session with the same start time is never saved twice.
    @discardableResult
    static func saveSession(start: Date, minutes: Int, planned: Int, selection: StudySelection, fromTimer: Bool,
                            taskID: UUID?, distractions: Int, in context: ModelContext) -> FocusSession? {
        guard minutes > 0, let subject = selection.subject else { return nil }
        if fromTimer, Records.all(FocusSession.self, in: context).contains(where: { $0.fromTimer && $0.start == start }) {
            return nil
        }
        let session = FocusSession(start: start, plannedMinutes: planned, minutes: minutes,
                                   category: selection.type.category, title: selection.title)
        session.uid = UUID()
        session.fromTimer = fromTimer
        session.subjectName = subject.name
        session.lessonID = selection.lesson?.uid
        session.linkedID = selection.topic?.uid
        session.studyTypeRaw = selection.type.rawValue
        session.notes = selection.notes
        session.taskID = taskID
        session.distractions = distractions
        context.insert(session)
        selection.topic?.lastStudied = .now
        if selection.type == .revision, let topic = selection.topic, topic.isCompleted {
            TaskActions.markRevised(topic, in: context)
        }
        try? context.save()
        noteStudy(lessonID: session.lessonID, in: context)
        XP.syncFocus(on: start, in: context)
        try? context.save()
        return session
    }

    static func selection(subjectName: String, lessonID: UUID?, topicID: UUID?, category: TaskCategory,
                          in context: ModelContext) -> StudySelection {
        var result = StudySelection()
        result.subject = Records.all(Subject.self, in: context).first { $0.name == subjectName }
        result.lesson = lesson(lessonID, in: context)
        result.topic = TaskActions.topic(topicID, in: context)
        if result.lesson == nil, let topic = result.topic { result.lesson = topic.unit }
        if result.lesson == nil, let subject = result.subject { result.lesson = suggestedLesson(subject, in: context) }
        result.type = category == .revision ? .revision : category == .pastPaper ? .pastPaper : .theory
        return result
    }
}

/// Shown when the timer stops on a study session. Nothing counts until it is saved.
struct SessionSaveForm: View {
    @Environment(\.modelContext) private var context
    var draft: SessionDraft
    var onDone: (Int) -> Void
    @State private var selection = StudySelection()
    @State private var minutes = 0
    @State private var loaded = false
    @State private var isDiscarding = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Timed", value: DayTime.duration(draft.measuredMinutes))
                Stepper(value: $minutes, in: 1...max(1, draft.measuredMinutes)) {
                    LabeledContent("Actual focused time", value: DayTime.duration(minutes))
                }
            } footer: {
                Text("Paused time was already left out. Take off any time you weren't really studying. It can't be more than the timer measured.")
            }
            StudySelectionFields(selection: $selection, subjects: Program.studySubjects(in: context))
            Section {
                Button("Save session", action: save).disabled(selection.problem != nil)
                Button("Discard", role: .destructive) { isDiscarding = true }
            }
        }
        .themedForm()
        .navigationTitle("Save study session")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .confirmationDialog("Discard \(DayTime.duration(draft.measuredMinutes)) of study? It won't count.",
                            isPresented: $isDiscarding, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                SessionDraft.store(nil)
                ActiveFocus.store(nil)
                onDone(0)
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        minutes = draft.measuredMinutes
        selection = Program.selection(subjectName: draft.focus.subject, lessonID: draft.focus.lessonID,
                                      topicID: draft.focus.linkedID,
                                      category: TaskCategory(rawValue: draft.focus.categoryRaw) ?? .study, in: context)
    }

    private func save() {
        let focus = draft.focus
        let saved = Program.saveSession(start: focus.startedAt, minutes: minutes, planned: focus.plannedMinutes,
                                        selection: selection, fromTimer: true, taskID: focus.taskID,
                                        distractions: focus.distractions, in: context)
        if saved != nil, minutes >= 25 {
            XP.award(.timedFocus, key: "timer-\(Int(focus.startedAt.timeIntervalSince1970))", note: selection.title, in: context)
        }
        SessionDraft.store(nil)
        try? context.save()
        onDone(saved == nil ? 0 : minutes)
    }
}

// MARK: - Programme summary and dashboard

struct ProgramSummaryCard: View {
    @Environment(\.modelContext) private var context
    @Query private var sessions: [FocusSession]
    @Query(sort: \Subject.order) private var subjects: [Subject]

    var body: some View {
        let report = Insights.hourReport(in: context)
        let active = Program.activeSubject(in: context)
        NavigationLink { ProgramDashboardView() } label: {
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Int(report.remainingHours.rounded()).formatted()) h").font(.largeTitle.weight(.bold)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text("left of \(report.goalHours.formatted())").secondaryText()
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.secondary)
                }
                Bar(value: report.progress, color: Theme.purple)
                if let active {
                    let lesson = Program.suggestedLesson(active, in: context)
                    Label("\(active.name)\(lesson.map { ": \($0.title)" } ?? "")", systemImage: "play.circle.fill")
                        .font(.subheadline)
                        .lineLimit(2)
                }
                HStack {
                    if let perDay = report.requiredPerDay {
                        Text("\(String(format: "%.1f", perDay)) h a day needed")
                    }
                    Spacer()
                    Text("\(report.daysLeft) days to the exam")
                }
                .font(.caption)
                .foregroundStyle(Theme.secondary)
            }
        }
        .buttonStyle(.plain)
    }
}

struct ProgramDashboardView: View {
    @Environment(\.modelContext) private var context
    @Query private var sessions: [FocusSession]
    @Query private var lectures: [LectureRecord]
    @Query(sort: \PlanTask.day) private var tasks: [PlanTask]
    @Query(sort: \LessonAssessment.date, order: .reverse) private var assessments: [LessonAssessment]
    @Query private var profiles: [UserProfile]

    var body: some View {
        let counted = Program.countedSessions(in: context)
        let report = Insights.hourReport(in: context)
        let states = Program.states(in: context)
        Page {
            countdown(report, counted)
            PlanTodayCard()
            UpkeepCard()
            stagePath(states, counted)
            if let active = Program.activeSubject(in: context) { activeCard(active, counted) }
            weekCard(report, counted)
            plannedVsActual(counted)
            assessmentCard
            Card("Lectures") {
                let hours = Double(lectures.reduce(0) { $0 + $1.minutes }) / 60
                Text(String(format: "%.1f hours of lectures recorded. They never reduce the countdown.", hours)).secondaryText()
                NavigationLink("Open lecture tracker") { LecturesView() }
            }
            Card {
                NavigationLink { PlanDatesView() } label: { Label("Move dates or reset plan progress", systemImage: "calendar.badge.clock") }
                NavigationLink { BudgetEditor() } label: { Label("Change the hour budget", systemImage: "slider.horizontal.3") }
                NavigationLink { StudySessionsView() } label: { Label("Sessions and corrections", systemImage: "clock.arrow.circlepath") }
                NavigationLink { AuditLogView() } label: { Label("Change history", systemImage: "list.bullet.rectangle") }
                NavigationLink { ExamsView() } label: { Label("Past papers and mocks", systemImage: "doc.text") }
            }
        }
        .navigationTitle("Study plan")
        .navigationDestination(for: SyllabusTopic.self) { TopicView(topic: $0) }
    }

    private func countdown(_ report: HourTargetReport, _ counted: [FocusSession]) -> some View {
        let start = Program.studyStart(in: context)
        return Card {
            HStack(spacing: 18) {
                Ring(value: report.progress, label: Insights.percent(report.progress), size: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(String(format: "%.1f", report.remainingHours)) h left").font(.title2.weight(.bold)).monospacedDigit()
                    Text("\(String(format: "%.1f", report.doneHours)) of \(report.goalHours.formatted()) h done").secondaryText()
                    Text("\(report.daysLeft) days to the exam").secondaryText()
                }
            }
            if Date.now < start {
                Label("Counting starts on \(start.formatted(date: .long, time: .omitted)). Study before then is kept but doesn't reduce the countdown.",
                      systemImage: "calendar")
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            if let perDay = report.requiredPerDay {
                Label("\(String(format: "%.1f", perDay)) hours a day from \(Date.now < start ? start.formatted(.dateTime.day().month(.wide)) : "today") reaches \(report.goalHours.formatted()) hours: \(report.level.label.lowercased())",
                      systemImage: report.level == .comfortable || report.level == .demanding ? "checkmark.circle" : "exclamationmark.triangle")
                    .font(.subheadline)
                    .foregroundStyle(report.level == .unrealistic ? Theme.red : report.level == .veryHigh ? Theme.amber : Theme.green)
            }
            Text("Only independent study counts. Lectures, paused or break time, gym, free time and business never reduce it.")
                .font(.caption).foregroundStyle(Theme.secondary)
        }
    }

    private func stagePath(_ states: [(subject: Subject, state: StageState)], _ counted: [FocusSession]) -> some View {
        Card("Subjects, in date order") {
            ForEach(Array(states.enumerated()), id: \.offset) { index, item in
                let budget = Program.budget(subject: item.subject, counted)
                NavigationLink { SubjectView(subject: item.subject) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: item.state == .completed ? "checkmark.circle.fill" : item.state == .active ? "play.circle.fill" : "lock.fill")
                            .font(.title3)
                            .foregroundStyle(item.state == .completed ? Theme.green : item.state == .active ? Theme.purple : Theme.secondary)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(index + 1). \(item.subject.name)").font(.subheadline.weight(.semibold))
                            Text(stageDates(item.subject)).font(.caption).foregroundStyle(Theme.secondary)
                            Bar(value: budget.progress, color: item.state == .locked ? Theme.raised : Theme.purple)
                            Text("\(String(format: "%.0f", budget.spent)) of \(String(format: "%.0f", budget.allocated)) h · \(String(format: "%.0f", budget.remaining)) h left\(item.subject.isFinalRevision ? "" : " · \(Insights.percent(Program.masteryShare(item.subject) ?? 0)) of days done")")
                                .font(.caption).foregroundStyle(Theme.secondary)
                            if item.state == .locked {
                                Text(Program.opensText(item.subject, in: context)).font(.caption).foregroundStyle(Theme.amber)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func stageDates(_ subject: Subject) -> String {
        let first = Program.date(ofOffset: Program.firstOffset(of: subject), in: context)
        if subject.isFinalRevision {
            return "From \(first.formatted(.dateTime.day().month(.wide))) until the exam"
        }
        let last = Program.targetDate(subject, in: context) ?? first
        return "\(first.formatted(.dateTime.day().month(.abbreviated))) to \(last.formatted(.dateTime.day().month(.abbreviated).year()))"
    }

    private func activeCard(_ subject: Subject, _ counted: [FocusSession]) -> some View {
        let current = Program.suggestedLesson(subject, in: context)
        let next = current.flatMap { now in subject.lessons.first { $0.order > now.order && !$0.isSatisfied } }
        let topics = subject.topics
        return Card("Now: \(subject.name)") {
            if let current {
                NavigationLink { LessonView(lesson: current) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(current.plan != nil ? "Day to work on" : "Current lesson").font(.caption).foregroundStyle(Theme.secondary)
                        Text(current.title).font(.headline)
                        let budget = Program.budget(lesson: current, counted)
                        Text("\(PlanText.status(current.lessonStatus)) · \(String(format: "%.1f", budget.spent)) of \(String(format: "%.1f", budget.allocated)) h")
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            if let next {
                Text("Next: \(next.title)").secondaryText()
            }
            if !topics.isEmpty {
                LabeledContent("Syllabus topics done", value: "\(topics.filter { $0.isCompleted }.count) of \(topics.count)")
            }
            LabeledContent(subject.isFinalRevision ? "Done" : "Days done", value: Insights.percent(Program.masteryShare(subject) ?? 0))
        }
    }

    private func weekCard(_ report: HourTargetReport, _ counted: [FocusSession]) -> some View {
        let weekStart = Date.now.startOfWeek
        let today = Date.now.startOfDay
        let week = Double(counted.filter { $0.start >= weekStart }.reduce(0) { $0 + $1.minutes }) / 60
        let todayHours = Double(counted.filter { $0.start >= today }.reduce(0) { $0 + $1.minutes }) / 60
        let daily = Double(Program.targetMinutes(on: today, in: context)) / 60
        let weekTarget = (0..<7).reduce(0.0) { $0 + Double(Program.targetMinutes(on: weekStart.adding(days: $1), in: context)) / 60 }
        return Card("This week") {
            HStack {
                VStack(alignment: .leading) {
                    Text(String(format: "%.1f h", todayHours)).font(.title3.weight(.semibold))
                    Text(String(format: "today, target %.1f h", daily)).font(.caption).foregroundStyle(Theme.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(String(format: "%.1f h", week)).font(.title3.weight(.semibold))
                    Text(String(format: "this week, target %.0f h", weekTarget)).font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            Bar(value: week / max(weekTarget, 1), color: Theme.blue)
        }
    }

    private struct DayPair: Identifiable {
        var day: Date
        var kind: String
        var hours: Double
        var id: String { "\(day.dayKey)-\(kind)" }
    }

    private func plannedVsActual(_ counted: [FocusSession]) -> some View {
        let today = Date.now.startOfDay
        let days = (0..<14).reversed().map { today.adding(days: -$0) }
        let points = days.flatMap { day -> [DayPair] in
            let next = day.adding(days: 1)
            let planned = tasks.filter { $0.day == day && $0.category.isAcademic && $0.status != .cancelled && $0.status != .moved }
                .reduce(0) { $0 + $1.minutes }
            let actual = counted.filter { $0.start >= day && $0.start < next }.reduce(0) { $0 + $1.minutes }
            return [DayPair(day: day, kind: "Planned", hours: Double(planned) / 60),
                    DayPair(day: day, kind: "Studied", hours: Double(actual) / 60)]
        }
        return Card("Planned and studied, last 14 days") {
            Chart(points) { point in
                BarMark(x: .value("Day", point.day, unit: .day), y: .value("Hours", point.hours))
                    .foregroundStyle(by: .value("Kind", point.kind))
                    .position(by: .value("Kind", point.kind))
            }
            .chartForegroundStyleScale(["Planned": Theme.raised, "Studied": Theme.purple])
            .frame(height: 170)
        }
    }

    @ViewBuilder private var assessmentCard: some View {
        if !assessments.isEmpty {
            let weak = Program.subjects(in: context).flatMap { $0.lessons }.filter { $0.lessonStatus == .needsRevision }
            Card("Assessments") {
                ForEach(assessments.prefix(6)) { item in
                    LabeledContent("\(item.unit?.title ?? "Lesson")\(item.isFollowUp ? " (follow-up)" : "")",
                                   value: "\(Int(item.percent.rounded()))%")
                        .foregroundStyle(item.percent < Mastery.passMark ? Theme.amber : .primary)
                }
                if !weak.isEmpty {
                    Text("Needs revision: " + weak.map { $0.title }.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.amber)
                }
            }
        }
    }
}

// MARK: - Lessons

struct LessonRow: View {
    var lesson: SyllabusUnit
    var spentHours: Double
    var date: Date?

    var body: some View {
        if let plan = lesson.plan {
            HStack(spacing: 12) {
                VStack(spacing: 0) {
                    Text(date.map { $0.formatted(.dateTime.day()) } ?? "\(plan.day)").font(.headline).monospacedDigit()
                    Text(date.map { $0.formatted(.dateTime.month(.abbreviated)) } ?? "").font(.caption2).foregroundStyle(Theme.secondary)
                }
                .frame(width: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text(lesson.title).font(.subheadline).lineLimit(2)
                    HStack(spacing: 8) {
                        Text(plan.hoursLabel)
                        if spentHours > 0 { Text("· \(String(format: "%.1f", spentHours)) h studied") }
                        if let ok = PlanProgress.passed(plan.scores, got: lesson.planScores) { Text(ok ? "· passed" : "· below pass") }
                    }
                    .font(.caption).foregroundStyle(Theme.secondary)
                }
                Spacer()
                StatusPill(status: lesson.lessonStatus)
            }
            .padding(.vertical, 3)
        } else {
            classicRow
        }
    }

    private var classicRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(lesson.title).font(.subheadline)
                Spacer()
                Text(lesson.lessonStatus.label).font(.caption).foregroundStyle(LessonStyle.color(lesson.lessonStatus))
            }
            Bar(value: lesson.completion, color: LessonStyle.color(lesson.lessonStatus))
            Text("\(String(format: "%.1f", spentHours)) of \(String(format: "%.0f", lesson.allocatedHours)) h\(lesson.isPractice ? " · practice" : "")\(lesson.topics.isEmpty ? "" : " · \(lesson.topics.filter { $0.isCompleted }.count)/\(lesson.topics.count) topics")")
                .font(.caption)
                .foregroundStyle(spentHours > lesson.allocatedHours && lesson.allocatedHours > 0 ? Theme.amber : Theme.secondary)
        }
        .padding(.vertical, 3)
    }
}

enum LessonStyle {
    static func color(_ status: LessonStatus) -> Color {
        switch status {
        case .notStarted: return Theme.secondary
        case .learning: return Theme.blue
        case .practising: return Theme.purple
        case .needsRevision: return Theme.amber
        case .completed: return Theme.green
        case .mastered: return Color(red: 1.0, green: 0.84, blue: 0.3)
        }
    }
}

struct LessonView: View {
    @Environment(\.modelContext) private var context
    @Bindable var lesson: SyllabusUnit
    @Query private var sessions: [FocusSession]
    @State private var isAssessing = false
    @State private var isStudying = false
    @State private var refused = false

    private var subject: Subject? { lesson.subject }
    private var locked: Bool { subject.map { Program.isLocked($0, in: context) } ?? false }
    private var mine: [FocusSession] {
        guard let id = lesson.uid else { return [] }
        return sessions.filter { $0.lessonID == id }.sorted { $0.start > $1.start }
    }

    var body: some View {
        if let plan = lesson.plan {
            PlanDayView(lesson: lesson, plan: plan)
        } else {
            classic
        }
    }

    @ViewBuilder private var classic: some View {
        let counted = Program.countedSessions(in: context)
        let budget = Program.budget(lesson: lesson, counted)
        Form {
            if locked, let subject {
                Section {
                    Label("\(Program.opensText(subject, in: context)). You can look, but not log study yet.",
                          systemImage: "lock.fill")
                        .foregroundStyle(Theme.amber)
                }
            }
            Section("Hours") {
                LabeledContent("Allocated", value: String(format: "%.0f h", budget.allocated))
                LabeledContent("Studied", value: String(format: "%.1f h", budget.spent))
                LabeledContent("Remaining", value: String(format: "%.1f h", budget.remaining))
                    .foregroundStyle(budget.remaining < 0 ? Theme.amber : .primary)
                LabeledContent("Completion", value: Insights.percent(lesson.completion))
                Button("Study this lesson", systemImage: "timer") { isStudying = true }.disabled(locked)
            }
            Section {
                Picker("Status", selection: Binding(
                    get: { lesson.lessonStatus },
                    set: { status in
                        if !Program.setStatus(lesson, status, in: context) { refused = true }
                    })) {
                    ForEach(LessonStatus.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .disabled(locked)
            } footer: {
                Text(lesson.isPractice ? "This practice lesson counts once it's Completed."
                     : "Running out of allocated time doesn't complete a lesson. Mastered needs every check below.")
            }
            if !lesson.isPractice { masterySection }
            Section("Practice questions") {
                Stepper("Done: \(lesson.questionsDone)", value: $lesson.questionsDone, in: 0...5000)
                Stepper("Target: \(lesson.questionsTarget == 0 ? "not set" : "\(lesson.questionsTarget)")", value: $lesson.questionsTarget, in: 0...5000, step: 10)
            }
            assessmentsSection
            if !lesson.topics.isEmpty {
                Section {
                    ForEach(lesson.sortedTopics) { TopicRow(topic: $0) }
                } header: {
                    Text("Syllabus topics")
                } footer: {
                    Text("Topics you added to this lesson.")
                }
            }
            Section("Notes") {
                TextField("Lesson notes", text: $lesson.lessonNotes, axis: .vertical).lineLimit(3...12)
            }
            historySection
        }
        .themedForm()
        .navigationTitle(lesson.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isAssessing) { AssessmentEditor(lesson: lesson) }
        .fullScreenCover(isPresented: $isStudying) {
            FocusView(title: "\(subject?.name ?? ""): \(lesson.title)", category: .study, subject: subject?.name ?? "",
                      lessonID: lesson.uid)
        }
        .alert("Not mastered yet", isPresented: $refused) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Mastered needs every check: theory, exercises, an assessment of 80% or more, mistakes reviewed, and a follow-up assessment at least 7 days later.")
        }
        .onChange(of: lesson.theoryDone) { Program.refresh(in: context) }
        .onChange(of: lesson.exercisesDone) { Program.refresh(in: context) }
    }

    private var masterySection: some View {
        let check = lesson.masteryCheck
        return Section {
            Toggle("Theory completed", isOn: $lesson.theoryDone)
            Toggle("Exercises completed", isOn: $lesson.exercisesDone)
            Toggle("Mistakes reviewed and corrected", isOn: $lesson.mistakesReviewed)
            ForEach(check.items.filter { $0.label.contains("assessment") }, id: \.label) { item in
                Label(item.label, systemImage: item.done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.done ? Theme.green : Theme.secondary)
            }
            if check.isMastered && lesson.lessonStatus != .mastered {
                Button("Mark as mastered", systemImage: "star.circle.fill") { Program.setStatus(lesson, .mastered, in: context) }
            }
        } header: {
            Text("Mastery checks")
        } footer: {
            Text(check.isMastered ? "All checks met." : "\(check.items.filter { !$0.done }.count) of \(check.items.count) checks still to do.")
        }
    }

    private var assessmentsSection: some View {
        Section {
            ForEach(lesson.assessments.sorted { $0.date > $1.date }) { item in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("\(Int(item.percent.rounded()))%").font(.headline).monospacedDigit()
                            .foregroundStyle(item.percent < Mastery.passMark ? Theme.amber : Theme.green)
                        Text(item.isFollowUp ? "Follow-up" : "Assessment").secondaryText()
                        Spacer()
                        Text(item.date.formatted(date: .abbreviated, time: .omitted)).secondaryText()
                    }
                    if !item.notes.isEmpty { Text(item.notes).font(.caption).foregroundStyle(Theme.secondary) }
                }
            }
            Button("Record an assessment", systemImage: "plus") { isAssessing = true }.disabled(locked)
        } header: {
            Text("Assessments")
        } footer: {
            Text("Retakes are fine. A score under \(Int(Mastery.passMark))% moves the lesson to Needs revision.")
        }
    }

    @ViewBuilder private var historySection: some View {
        if !mine.isEmpty {
            Section("Study and revision history") {
                ForEach(mine.prefix(30)) { session in
                    LabeledContent("\(StudyType(rawValue: session.studyTypeRaw)?.label ?? session.category.label) · \(session.start.formatted(date: .abbreviated, time: .shortened))",
                                   value: DayTime.duration(session.minutes))
                }
            }
        }
    }
}

private struct AssessmentEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var lesson: SyllabusUnit
    @State private var score: Double?
    @State private var outOf: Double? = 100
    @State private var followUp = false
    @State private var date = Date.now
    @State private var notes = ""

    private var isValid: Bool {
        guard let score, let outOf else { return false }
        return outOf > 0 && score >= 0 && score <= outOf
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Score", value: $score, format: .number).keyboardType(.decimalPad)
                        Text("out of")
                        TextField("Total", value: $outOf, format: .number).keyboardType(.decimalPad)
                    }
                    DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                    Toggle("Follow-up to check retention", isOn: $followUp)
                } footer: {
                    Text("Do the follow-up at least \(Mastery.retentionDays) days after passing, without revising just before.")
                }
                Section("Notes") { TextField("What went wrong, what to fix", text: $notes, axis: .vertical) }
            }
            .themedForm()
            .navigationTitle("Assessment")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { followUp = lesson.assessments.contains { !$0.isFollowUp && $0.percent >= Mastery.passMark } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let score, let outOf else { return }
                        Program.addAssessment(to: lesson, score: score, outOf: outOf, followUp: followUp, date: date,
                                              notes: notes, in: context)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Budget changes

struct BudgetEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var hours: [PersistentIdentifier: Double] = [:]
    @State private var reason = ""
    @State private var isConfirming = false

    var body: some View {
        let subjects = Program.subjects(in: context)
        let lessons = subjects.flatMap { $0.lessons }
        let oldTotal = lessons.reduce(0) { $0 + $1.allocatedHours }
        let newTotal = lessons.reduce(0) { $0 + (hours[$1.persistentModelID] ?? $1.allocatedHours) }
        Form {
            Section {
                LabeledContent("Total now", value: String(format: "%.0f h", oldTotal))
                LabeledContent("Total after changes", value: String(format: "%.0f h", newTotal))
                    .foregroundStyle(newTotal != oldTotal ? Theme.amber : .primary)
            } footer: {
                Text("Hours are never moved between lessons automatically. Changes only happen when you confirm, and each one is recorded.")
            }
            ForEach(subjects) { subject in
                Section(subject.name) {
                    ForEach(subject.lessons) { lesson in
                        Stepper(value: Binding(
                            get: { hours[lesson.persistentModelID] ?? lesson.allocatedHours },
                            set: { hours[lesson.persistentModelID] = $0 }), in: 0...2000, step: 5) {
                            LabeledContent(lesson.title, value: String(format: "%.0f h", hours[lesson.persistentModelID] ?? lesson.allocatedHours))
                        }
                    }
                }
            }
            Section {
                TextField("Reason for the change", text: $reason)
                Button("Apply changes") { isConfirming = true }
                    .disabled(hours.isEmpty || reason.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .themedForm()
        .navigationTitle("Hour budget")
        .confirmationDialog("Change the budget from \(String(format: "%.0f", oldTotal)) to \(String(format: "%.0f", newTotal)) hours?",
                            isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Change budget") {
                for lesson in lessons {
                    guard let value = hours[lesson.persistentModelID], value != lesson.allocatedHours else { continue }
                    Program.audit("Budget", "\(lesson.subject?.name ?? ""): \(lesson.title) \(String(format: "%.0f", lesson.allocatedHours)) → \(String(format: "%.0f", value)) h",
                                  reason: reason, in: context)
                    lesson.allocatedHours = value
                }
                try? context.save()
                dismiss()
            }
        }
    }
}

// MARK: - Corrections and history

struct SessionEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var session: FocusSession
    @State private var selection = StudySelection()
    @State private var minutes = 0
    @State private var reason = ""
    @State private var isDeleting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Started", value: session.start.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Source", value: session.fromTimer ? "Timer" : (session.taskID == nil ? "Logged by hand" : "Ticked off in plan"))
                    DurationStepper(title: "Focused time", minutes: $minutes, range: 1...600, step: 5)
                }
                StudySelectionFields(selection: $selection, subjects: Records.all(Subject.self, in: context).sorted { $0.order < $1.order })
                Section {
                    TextField("Reason for the correction (required)", text: $reason)
                } footer: {
                    Text("Every correction is kept in the change history.")
                }
                Section {
                    Button("Delete session", role: .destructive) { isDeleting = true }
                        .disabled(reason.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .themedForm()
            .navigationTitle("Correct session")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: load)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(reason.trimmingCharacters(in: .whitespaces).isEmpty || selection.subject == nil)
                }
            }
            .confirmationDialog("Delete this session? Its time is removed from your totals.", isPresented: $isDeleting,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: delete)
            }
        }
    }

    private func load() {
        minutes = session.minutes
        var value = Program.selection(subjectName: session.subjectName, lessonID: session.lessonID, topicID: session.linkedID,
                                      category: session.category, in: context)
        value.type = StudyType(rawValue: session.studyTypeRaw) ?? value.type
        value.notes = session.notes
        if session.lessonID == nil { value.lesson = nil }
        selection = value
    }

    private func save() {
        let before = "\(session.subjectName), \(session.title), \(DayTime.duration(session.minutes))"
        session.minutes = minutes
        session.subjectName = selection.subject?.name ?? session.subjectName
        session.lessonID = selection.lesson?.uid
        session.linkedID = selection.topic?.uid
        session.title = selection.title
        session.studyTypeRaw = selection.type.rawValue
        session.categoryRaw = selection.type.category.rawValue
        session.notes = selection.notes
        Program.audit("Session corrected", "\(session.start.formatted(date: .abbreviated, time: .shortened)): \(before) → \(session.subjectName), \(session.title), \(DayTime.duration(minutes))",
                      reason: reason, in: context)
        try? context.save()
        XP.syncFocus(on: session.start, in: context)
        try? context.save()
        dismiss()
    }

    private func delete() {
        let day = session.start
        Program.audit("Session deleted", "\(session.start.formatted(date: .abbreviated, time: .shortened)): \(session.subjectName), \(session.title), \(DayTime.duration(session.minutes))",
                      reason: reason, in: context)
        context.delete(session)
        try? context.save()
        XP.syncFocus(on: day, in: context)
        try? context.save()
        dismiss()
    }
}

struct AuditLogView: View {
    @Query(sort: \AuditEntry.date, order: .reverse) private var entries: [AuditEntry]

    var body: some View {
        List {
            if entries.isEmpty {
                Text("No corrections or budget changes yet.").secondaryText().listRowBackground(Color.clear)
            }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(entry.kind) · \(entry.date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(Theme.secondary)
                    Text(entry.detail)
                    if !entry.reason.isEmpty { Text("Reason: \(entry.reason)").secondaryText() }
                }
                .listRowBackground(Theme.card)
            }
        }
        .themedForm()
        .navigationTitle("Change history")
    }
}

// MARK: - Lectures

struct LecturesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \LectureRecord.date, order: .reverse) private var lectures: [LectureRecord]
    @State private var isAdding = false

    var body: some View {
        let total = lectures.reduce(0) { $0 + $1.minutes }
        let bySubject = Dictionary(grouping: lectures) { $0.subjectName }
        List {
            Section {
                LabeledContent("Total lecture time", value: DayTime.duration(total))
                ForEach(bySubject.keys.sorted(), id: \.self) { name in
                    LabeledContent("  \(name)", value: DayTime.duration(bySubject[name]?.reduce(0) { $0 + $1.minutes } ?? 0))
                }
            } footer: {
                Text("Lectures are tracked apart from independent study and never reduce the 5,000-hour countdown.")
            }
            .listRowBackground(Theme.card)
            Section("Lectures") {
                ForEach(lectures) { lecture in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(lecture.topic.isEmpty ? lecture.subjectName : lecture.topic)
                            Spacer()
                            Text(DayTime.duration(lecture.minutes)).monospacedDigit()
                        }
                        Text("\(lecture.subjectName) · \(lecture.date.formatted(date: .abbreviated, time: .omitted))").secondaryText()
                        if !lecture.notes.isEmpty { Text(lecture.notes).font(.caption).foregroundStyle(Theme.secondary) }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(lectures[index]) }
                    try? context.save()
                }
            }
            .listRowBackground(Theme.card)
        }
        .themedForm()
        .navigationTitle("Lectures")
        .toolbar { Button("Add lecture", systemImage: "plus") { isAdding = true } }
        .sheet(isPresented: $isAdding) { LectureEditor() }
    }
}

private struct LectureEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    @State private var subject = "Accounting"
    @State private var minutes = 120
    @State private var topic = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                Picker("Subject", selection: $subject) {
                    ForEach(CommercePlan.subjects + ["Other"], id: \.self) { Text($0).tag($0) }
                }
                DurationStepper(title: "Length", minutes: $minutes, range: 15...600, step: 15)
                TextField("Lecture topic", text: $topic)
                TextField("Notes", text: $notes, axis: .vertical)
            }
            .themedForm()
            .navigationTitle("New lecture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        context.insert(LectureRecord(date: date, subjectName: subject, minutes: minutes, topic: topic, notes: notes))
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
    }
}
