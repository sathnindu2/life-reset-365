import LifeResetCore
import SwiftData
import SwiftUI

// MARK: - One day of a guide

/// A day from one of your three guides: what to do, how long, and the pass mark.
struct PlanDayView: View {
    @Environment(\.modelContext) private var context
    @Bindable var lesson: SyllabusUnit
    var plan: PlanDay
    @Query private var sessions: [FocusSession]
    @State private var isStudying = false

    private var subject: Subject? { lesson.subject }
    private var locked: Bool { subject.map { Program.isLocked($0, in: context) } ?? false }
    private var mine: [FocusSession] {
        guard let id = lesson.uid else { return [] }
        return sessions.filter { $0.lessonID == id }.sorted { $0.start > $1.start }
    }

    var body: some View {
        let studied = mine.reduce(0) { $0 + $1.minutes }
        let date = Program.date(of: lesson, in: context)
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(plan.subject) · Day \(plan.day) of 30").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.purple)
                        Spacer()
                        StatusPill(status: lesson.lessonStatus)
                    }
                    Text(plan.title).font(.title2.weight(.bold))
                    HStack(spacing: 14) {
                        if let date { Label(date.formatted(.dateTime.weekday(.wide).day().month(.wide)), systemImage: "calendar") }
                        Label(plan.hoursLabel, systemImage: "clock")
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    if !plan.goal.isEmpty {
                        Text("By tonight: \(plan.goal)").font(.callout).padding(.top, 2)
                    }
                }
                .padding(.vertical, 4)
                if locked, let subject {
                    Label(Program.opensText(subject, in: context), systemImage: "lock.fill")
                        .font(.footnote).foregroundStyle(Theme.amber)
                }
            }

            Section {
                ForEach(Array(plan.tasks.enumerated()), id: \.offset) { index, task in
                    Button {
                        var ticks = lesson.planTicks
                        if ticks.contains(index) { ticks.remove(index) } else { ticks.insert(index) }
                        lesson.planTicks = ticks
                        Feedback.play(ticks.contains(index) ? .complete : .tap)
                        Program.updatePlanStatus(lesson, in: context)
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: lesson.planTicks.contains(index) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(lesson.planTicks.contains(index) ? Theme.green : Theme.secondary)
                            Text(task)
                                .strikethrough(lesson.planTicks.contains(index), color: Theme.secondary)
                                .foregroundStyle(lesson.planTicks.contains(index) ? Theme.secondary : .primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(locked)
                }
            } header: {
                Text("Today's work, \(lesson.planTicks.count) of \(plan.tasks.count)")
            } footer: {
                Text("Notes means the study notes PDF. Questions means the practice questions PDF. Start with 20 minutes on yesterday's wrong questions.")
            }

            if !plan.shortDay.isEmpty {
                Section {
                    Text(plan.shortDay)
                    Toggle("I did the short day", isOn: $lesson.usedShortDay).disabled(locked)
                } header: {
                    Text("Short day version")
                } footer: {
                    Text("For days with less time: the notes, all of Paper I and these Paper II parts.")
                }
            }

            if !plan.scores.isEmpty { scoreSection }

            Section {
                Toggle("Wrong questions redone right next morning", isOn: $lesson.mistakesReviewed).disabled(locked)
            } footer: {
                Text("If you miss a pass mark, redo the lost questions next morning and carry on. Don't repeat the whole day. With the pass mark met, this makes the day Mastered.")
            }

            if !plan.notes.isEmpty {
                Section("Instructions") {
                    ForEach(plan.notes, id: \.self) { Text($0).font(.subheadline) }
                }
            }

            if !plan.watch.isEmpty {
                Section("Watch") {
                    Label(plan.watch, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.amber)
                }
            }

            Section("Time") {
                LabeledContent("Planned", value: lesson.usedShortDay ? "Short day, about \(DayTime.duration(Program.shortDayMinutes(plan)))" : plan.hoursLabel)
                LabeledContent("Studied", value: DayTime.duration(studied))
                Button("Study this day", systemImage: "timer") { isStudying = true }.disabled(locked)
            }

            Section("Notes") {
                TextField("What went wrong, what to fix", text: $lesson.lessonNotes, axis: .vertical).lineLimit(3...12)
            }

            if !mine.isEmpty {
                Section("Study sessions") {
                    ForEach(mine.prefix(20)) { session in
                        LabeledContent(session.start.formatted(date: .abbreviated, time: .shortened), value: DayTime.duration(session.minutes))
                    }
                }
            }
        }
        .themedForm()
        .navigationTitle("Day \(plan.day)")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $isStudying) {
            FocusView(title: "\(plan.subject): Day \(plan.day)", category: .study, subject: plan.subject, lessonID: lesson.uid)
        }
        .onChange(of: lesson.mistakesReviewed) { Program.updatePlanStatus(lesson, in: context) }
        .onChange(of: lesson.usedShortDay) { Program.updatePlanStatus(lesson, in: context) }
    }

    private var scoreSection: some View {
        let result = PlanProgress.passed(plan.scores, got: lesson.planScores)
        return Section {
            ForEach(Array(plan.scores.enumerated()), id: \.offset) { index, score in
                HStack {
                    Text(score.label)
                    Spacer()
                    TextField("–", value: Binding(
                        get: { lesson.planScores[safe: index] ?? nil },
                        set: { value in
                            var all = lesson.planScores
                            guard index < all.count else { return }
                            all[index] = value.map { min(max($0, 0), score.total) }
                            lesson.planScores = all
                            Program.updatePlanStatus(lesson, in: context)
                        }), format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 60)
                        .disabled(locked)
                    Text("of \(score.total)").foregroundStyle(Theme.secondary)
                }
                Text("Pass: \(score.need) of \(score.total)").font(.caption).foregroundStyle(Theme.secondary)
            }
            if let result {
                Label(result ? "Pass mark met" : "Below the pass mark. Redo the lost questions tomorrow morning, then carry on.",
                      systemImage: result ? "checkmark.seal.fill" : "arrow.uturn.backward.circle.fill")
                    .foregroundStyle(result ? Theme.green : Theme.amber)
            }
        } header: {
            Text("Your score")
        } footer: {
            Text("The guide's pass line: \(plan.pass). Mark with the Answers tabs and give marks only for what is on the paper.")
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

struct StatusPill: View {
    var status: LessonStatus

    var body: some View {
        Text(PlanText.status(status))
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(LessonStyle.color(status).opacity(0.18), in: Capsule())
            .foregroundStyle(LessonStyle.color(status))
    }
}

enum PlanText {
    /// Plan days use the guide's words: a missed pass mark means a redo, not a failed lesson.
    static func status(_ status: LessonStatus) -> String {
        switch status {
        case .notStarted: return "Not started"
        case .learning: return "In progress"
        case .practising: return "Nearly done"
        case .needsRevision: return "Redo needed"
        case .completed: return "Done"
        case .mastered: return "Mastered"
        }
    }
}

// MARK: - Today's plan

/// What the guides ask of you today. Used on Home, Academics and the plan dashboard.
struct PlanTodayCard: View {
    @Environment(\.modelContext) private var context
    @Query private var sessions: [FocusSession]
    @Query private var units: [SyllabusUnit]
    @State private var isStudying = false

    var body: some View {
        let today = Date.now.startOfDay
        let lesson = Program.planLesson(on: today, in: context)
        let overdue = Program.overdue(in: context)
        let target = Program.targetMinutes(on: today, in: context)
        let studied = sessions.filter { $0.category.isAcademic && $0.start >= today }.reduce(0) { $0 + $1.minutes }
        GlowCard {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Today's study").font(.subheadline).foregroundStyle(Theme.secondary)
                    if let lesson, let plan = lesson.plan {
                        Text("\(plan.subject) · Day \(plan.day)").font(.caption.weight(.semibold)).foregroundStyle(Theme.lilac)
                        Text(plan.title).font(.title3.weight(.bold)).lineLimit(2)
                        if !plan.goal.isEmpty {
                            Text("By tonight: \(plan.goal)").font(.footnote).foregroundStyle(Theme.secondary).lineLimit(3)
                        }
                    } else {
                        Text(headline(today)).font(.headline).lineLimit(3)
                    }
                }
                Spacer(minLength: 8)
                Button { isStudying = true } label: {
                    Image(systemName: "play.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(Theme.accent, in: Circle())
                        .shadow(color: Theme.purple.opacity(0.6), radius: 12)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start the study timer")
            }
            HStack(alignment: .firstTextBaseline) {
                Text(DayTime.duration(studied)).font(.title2.weight(.bold)).monospacedDigit()
                Text("/ \(DayTime.duration(target))").foregroundStyle(Theme.secondary)
                Spacer()
                if let lesson, let plan = lesson.plan {
                    Text("\(lesson.planTicks.count)/\(plan.tasks.count) tasks").font(.footnote).foregroundStyle(Theme.secondary)
                }
            }
            Bar(value: Double(studied) / Double(max(target, 1)), color: Theme.purple)
            if let lesson {
                NavigationLink { LessonView(lesson: lesson) } label: {
                    Label("Open today's plan", systemImage: "list.bullet.clipboard")
                        .font(.subheadline.weight(.semibold))
                }
            }
            if !overdue.isEmpty {
                NavigationLink { OverdueDaysView() } label: {
                    Label(overdue.count == 1 ? "1 earlier day still needs work" : "\(overdue.count) earlier days still need work",
                          systemImage: "arrow.uturn.backward.circle")
                        .font(.footnote)
                        .foregroundStyle(Theme.amber)
                }
            }
        }
        .fullScreenCover(isPresented: $isStudying) {
            if let lesson, let plan = lesson.plan {
                FocusView(title: "\(plan.subject): Day \(plan.day)", category: .study, subject: plan.subject, lessonID: lesson.uid)
            } else {
                StudyTimerStart()
            }
        }
    }

    private func headline(_ today: Date) -> String {
        let offset = Program.todayOffset(in: context, on: today)
        if offset < 0, let first = CommercePlan.days.first {
            let start = Program.date(ofOffset: first.offset, in: context)
            return "Your plan starts \(start.formatted(.dateTime.weekday(.wide).day().month(.wide))) with \(first.subject) Day 1: \(first.title) (\(first.hoursLabel))."
        }
        if offset >= CommercePlan.revisionOffset {
            return "The 30-day guides are done. This week: the upkeep papers below."
        }
        return "No guide day today. Catch up on anything missed, or rest."
    }
}

struct OverdueDaysView: View {
    @Environment(\.modelContext) private var context
    @Query private var units: [SyllabusUnit]

    var body: some View {
        let overdue = Program.overdue(in: context)
        List {
            Section {
                ForEach(overdue) { lesson in
                    NavigationLink { LessonView(lesson: lesson) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(lesson.subject?.name ?? "") · \(lesson.title)").font(.subheadline)
                            HStack {
                                if let date = Program.date(of: lesson, in: context) {
                                    Text(date.formatted(.dateTime.weekday().day().month())).font(.caption).foregroundStyle(Theme.secondary)
                                }
                                StatusPill(status: lesson.lessonStatus)
                            }
                        }
                    }
                }
            } footer: {
                Text("Missed one day: don't double up. Do today's work, plus the missed day's notes and short day or bold questions. Missed two days or more: move every date forward and keep the order.")
            }
            Section {
                NavigationLink { PlanDatesView() } label: { Label("Move the dates forward", systemImage: "calendar.badge.clock") }
            }
        }
        .themedForm()
        .navigationTitle("Days to catch up")
    }
}

// MARK: - Weekly upkeep

/// What each guide says to keep doing every week once its 30 days are over.
struct UpkeepCard: View {
    @Environment(\.modelContext) private var context
    @Query private var logs: [UpkeepLog]

    var body: some View {
        let items = Program.upkeep(in: context)
        if !items.isEmpty {
            Card("This week's upkeep") {
                ForEach(items) { item in
                    let done = logs.filter { $0.targetID == item.id && $0.date >= Date.now.startOfWeek }.count
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(item.subject): \(item.title)").font(.subheadline)
                            Text("\(item.target) · about \(DayTime.duration(item.minutes))").font(.caption).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Text("\(done)/\(item.perWeek)").font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(done >= item.perWeek ? Theme.green : .primary)
                        Button {
                            context.insert(UpkeepLog(targetID: item.id, date: .now))
                            try? context.save()
                            Feedback.play(.complete)
                        } label: {
                            Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Theme.purple)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Log one: \(item.subject) \(item.title)")
                    }
                    .contextMenu {
                        if let last = logs.filter({ $0.targetID == item.id }).max(by: { $0.date < $1.date }) {
                            Button("Remove the last one", role: .destructive) {
                                context.delete(last)
                                try? context.save()
                            }
                        }
                    }
                }
                ForEach(Array(Set(items.map { $0.subject })).sorted(), id: \.self) { subject in
                    if let note = CommercePlan.upkeepNotes[subject] {
                        Text(note).font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
                Text("From the guides' advice for after Day 30. Log study time with the timer as usual so it counts.")
                    .font(.caption2).foregroundStyle(Theme.secondary)
            }
        }
    }
}

// MARK: - Moving dates and resetting

struct PlanDatesView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [UserProfile]
    @State private var days = 1
    @State private var reason = ""
    @State private var confirmMove = false
    @State private var confirmReset = false

    var body: some View {
        let shift = profiles.first?.planShiftDays ?? 0
        Form {
            Section {
                LabeledContent("Plan starts", value: Program.studyStart(in: context).formatted(date: .long, time: .omitted))
                LabeledContent("Moved so far", value: shift == 0 ? "Not moved" : "\(shift) day\(abs(shift) == 1 ? "" : "s")")
                if let last = CommercePlan.days.last {
                    LabeledContent("Last guide day", value: Program.date(ofOffset: last.offset, in: context).formatted(date: .long, time: .omitted))
                }
            } footer: {
                Text("Change the start date in Profile › Study budget starts.")
            }
            Section {
                Stepper("Move by \(days) day\(abs(days) == 1 ? "" : "s")", value: $days, in: -14...30)
                TextField("Reason (required)", text: $reason)
                Button("Move every date", systemImage: "calendar.badge.clock") { confirmMove = true }
                    .disabled(days == 0 || reason.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("Missed two days or more")
            } footer: {
                Text("The guides say: move every date forward and keep the order. A negative number moves them back. Every move is kept in the change history.")
            }
            Section {
                Button("Reset plan progress", role: .destructive) { confirmReset = true }
            } footer: {
                Text("Clears every tick, score and status in the 90 days and the weekly upkeep, and puts the dates back. Your study sessions and hours stay.")
            }
        }
        .themedForm()
        .navigationTitle("Plan dates")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Move every remaining plan date by \(days) day\(abs(days) == 1 ? "" : "s")?", isPresented: $confirmMove,
                            titleVisibility: .visible) {
            Button("Move dates") {
                Program.shiftDates(by: days, reason: reason, in: context)
                reason = ""
                Feedback.play(.complete)
            }
        }
        .confirmationDialog("Reset all plan progress? This can't be undone.", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset plan progress", role: .destructive) { Program.resetPlanProgress(in: context) }
        }
    }
}
