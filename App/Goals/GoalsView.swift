import LifeResetCore
import SwiftData
import SwiftUI

struct GoalsView: View {
    @Query(sort: \LongTermGoal.targetDate) private var goals: [LongTermGoal]
    @State private var status: GoalStatus = .active
    @State private var isAdding = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Status", selection: $status) {
                        ForEach(GoalStatus.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color.clear)

                let shown = goals.filter { $0.status == status }
                if shown.isEmpty {
                    ContentUnavailableView(status == .active ? "No active goals" : "Nothing here", systemImage: "flag",
                                           description: Text(status == .active ? "Add a long-term goal and break it into milestones. Its steps show up in your evening plan." : ""))
                        .listRowBackground(Color.clear)
                }
                ForEach(shown) { goal in
                    NavigationLink { GoalDetail(goal: goal) } label: { GoalRow(goal: goal) }
                        .listRowBackground(Theme.card)
                }
            }
            .themedForm()
            .navigationTitle("Goals")
            .toolbar { Button("Add goal", systemImage: "plus") { isAdding = true } }
            .sheet(isPresented: $isAdding) { GoalEditor(goal: nil) }
        }
    }
}

struct GoalRow: View {
    var goal: LongTermGoal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(goal.title, systemImage: goal.category.icon).font(.headline)
                Spacer()
                Text(Insights.percent(goal.progress)).monospacedDigit().secondaryText()
            }
            Bar(value: goal.progress, color: Theme.blue, marker: goal.expectedProgress)
            HStack {
                Text("By \(goal.targetDate.formatted(date: .abbreviated, time: .omitted))")
                if goal.isBehind { Text("· behind schedule").foregroundStyle(Theme.amber) }
                if let next = goal.sortedMilestones.first(where: { !$0.isDone }) {
                    Text("· next: \(next.title)").lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct GoalDetail: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var goal: LongTermGoal
    @State private var isEditing = false
    @State private var isAddingMilestone = false
    @State private var isBreakingDown = false
    @State private var isCheckingIn = false
    @State private var isConfirmingDelete = false
    @State private var proposedDate: Date?

    var body: some View {
        List {
            Section {
                GoalRow(goal: goal)
                if !goal.details.isEmpty { Text(goal.details).secondaryText() }
                LabeledContent("Priority", value: goal.priority.label)
                LabeledContent("Time", value: timeText)
            }
            .listRowBackground(Theme.card)

            if goal.isBehind { behindSection }

            ForEach(MilestoneLevel.allCases) { level in
                let items = goal.sortedMilestones.filter { $0.level == level }
                if !items.isEmpty {
                    Section(level.label + "s") {
                        ForEach(items) { milestone in MilestoneRow(milestone: milestone) }
                            .onDelete { offsets in
                                for index in offsets {
                                    XP.revoke("milestone-\(items[index].uid)", in: context)
                                    context.delete(items[index])
                                }
                                try? context.save()
                            }
                    }
                    .listRowBackground(Theme.card)
                }
            }

            Section {
                Button("Add a milestone or task", systemImage: "plus") { isAddingMilestone = true }
                Button("Break into milestones", systemImage: "square.grid.3x3") { isBreakingDown = true }
                if goal.milestones.isEmpty {
                    Button("Update progress", systemImage: "chart.bar") { isCheckingIn = true }
                } else {
                    Button("Add a progress note", systemImage: "note.text") { isCheckingIn = true }
                }
            } footer: {
                Text("Milestones due within a week are offered in your evening plan. Ticking one off there ticks it here too.")
            }
            .listRowBackground(Theme.card)

            if !goal.checkIns.isEmpty {
                Section("Progress history") {
                    ForEach(goal.checkIns.sorted { $0.date > $1.date }) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(Insights.percent(item.progress)) · \(item.date.formatted(date: .abbreviated, time: .omitted))")
                            if !item.note.isEmpty { Text(item.note).secondaryText() }
                        }
                    }
                }
                .listRowBackground(Theme.card)
            }
            if !goal.notes.isEmpty {
                Section("Notes") { Text(goal.notes) }.listRowBackground(Theme.card)
            }

            Section { statusButtons }.listRowBackground(Theme.card)
        }
        .themedForm()
        .navigationTitle(goal.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { isEditing = true } }
        .sheet(isPresented: $isEditing) { GoalEditor(goal: goal) }
        .sheet(isPresented: $isAddingMilestone) { MilestoneEditor(goal: goal) }
        .sheet(isPresented: $isBreakingDown) { BreakdownSheet(goal: goal) }
        .sheet(isPresented: $isCheckingIn) { CheckInSheet(goal: goal) }
        .confirmationDialog("Delete this goal and its milestones?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                XP.revoke("goal-\(goal.uid)", in: context)
                context.delete(goal)
                try? context.save()
                dismiss()
            }
        }
        .alert("Move the target date?", isPresented: Binding(get: { proposedDate != nil }, set: { if !$0 { proposedDate = nil } }),
               presenting: proposedDate) { date in
            Button("Move to \(date.formatted(date: .abbreviated, time: .omitted))") {
                goal.targetDate = date
                try? context.save()
            }
            Button("Keep the date", role: .cancel) {}
        } message: { _ in
            Text("Nothing changes unless you confirm.")
        }
    }

    private var timeText: String {
        let actual = Insights.goalMinutes(goal, in: context)
        let estimate = goal.estimatedHours > 0 ? " of about \(goal.estimatedHours) h" : ""
        return "\(DayTime.duration(actual)) worked\(estimate)"
    }

    /// Suggestions only. The goal changes only if you tap one.
    private var behindSection: some View {
        Section {
            Text("You're at \(Insights.percent(goal.progress)) with \(Insights.percent(goal.expectedProgress)) of the time used.")
            let elapsed = Date.now.timeIntervalSince(goal.startDate)
            if goal.progress > 0.05, elapsed > 0 {
                let total = elapsed / goal.progress
                let newDate = goal.startDate.addingTimeInterval(total).startOfDay
                if newDate > goal.targetDate {
                    Button("At your current pace you'd finish by \(newDate.formatted(date: .abbreviated, time: .omitted)). Move the date?") {
                        proposedDate = newDate
                    }
                }
            }
            Button("Add weekly milestones so the work is in smaller steps") { isBreakingDown = true }
        } header: {
            Text("Behind schedule")
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var statusButtons: some View {
        switch goal.status {
        case .active:
            Button("Mark as achieved", systemImage: "checkmark.seal") { TaskActions.setGoal(goal, status: .completed, in: context) }
            Button("Pause", systemImage: "pause") { TaskActions.setGoal(goal, status: .paused, in: context) }
        case .paused:
            Button("Resume", systemImage: "play") { TaskActions.setGoal(goal, status: .active, in: context) }
        case .completed, .archived:
            Button("Make active again", systemImage: "arrow.uturn.backward") { TaskActions.setGoal(goal, status: .active, in: context) }
        }
        if goal.status != .archived {
            Button("Archive", systemImage: "archivebox") { TaskActions.setGoal(goal, status: .archived, in: context) }
        }
        Button("Delete goal", role: .destructive) { isConfirmingDelete = true }
    }
}

private struct MilestoneRow: View {
    @Environment(\.modelContext) private var context
    var milestone: GoalMilestone

    var body: some View {
        Button {
            TaskActions.setMilestone(milestone, done: !milestone.isDone, in: context)
        } label: {
            HStack {
                Image(systemName: milestone.isDone ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(milestone.isDone ? Theme.green : Theme.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(milestone.title).foregroundStyle(.primary)
                    Text("\(milestone.due.dueText)\(milestone.minutes > 0 ? ", \(DayTime.duration(milestone.minutes))" : "")")
                        .font(.caption)
                        .foregroundStyle(!milestone.isDone && milestone.due < Date.now.startOfDay ? Theme.amber : Theme.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Editors

struct GoalEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var goal: LongTermGoal?
    @State private var title = ""
    @State private var details = ""
    @State private var category: GoalCategory = .academic
    @State private var start = Date.now.startOfDay
    @State private var target = Date.now.startOfDay.adding(days: 90)
    @State private var priority = PriorityLevel.high.rawValue
    @State private var hours = 0
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Goal, e.g. Learn video editing", text: $title)
                    TextField("Why it matters (optional)", text: $details, axis: .vertical)
                    Picker("Category", selection: $category) {
                        ForEach(GoalCategory.allCases) { Label($0.label, systemImage: $0.icon).tag($0) }
                    }
                    PriorityPicker(raw: $priority)
                }
                Section {
                    DatePicker("Start", selection: $start, displayedComponents: .date)
                    DatePicker("Target date", selection: $target, in: start..., displayedComponents: .date)
                    Stepper("Estimated time: \(hours == 0 ? "not set" : "\(hours) h")", value: $hours, in: 0...5000, step: 5)
                }
                Section("Notes") { TextField("Anything else", text: $notes, axis: .vertical) }
            }
            .themedForm()
            .navigationTitle(goal == nil ? "New goal" : "Edit goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let goal else { return }
        title = goal.title
        details = goal.details
        category = goal.category
        start = goal.startDate
        target = goal.targetDate
        priority = goal.priorityRaw
        hours = goal.estimatedHours
        notes = goal.notes
    }

    private func save() {
        let item = goal ?? LongTermGoal(title: title, category: category, targetDate: target)
        item.title = title
        item.details = details
        item.categoryRaw = category.rawValue
        item.startDate = start
        item.targetDate = target
        item.priorityRaw = priority
        item.estimatedHours = hours
        item.notes = notes
        if goal == nil { context.insert(item) }
        try? context.save()
        dismiss()
    }
}

private struct MilestoneEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var goal: LongTermGoal
    @State private var title = ""
    @State private var level: MilestoneLevel = .week
    @State private var due = Date.now.startOfDay.adding(days: 7)
    @State private var minutes = 60

    var body: some View {
        NavigationStack {
            Form {
                TextField("What needs doing", text: $title)
                Picker("Level", selection: $level) {
                    ForEach(MilestoneLevel.allCases) { Text($0.label).tag($0) }
                }
                DatePicker("Due", selection: $due, displayedComponents: .date)
                DurationStepper(title: "Time to plan for it", minutes: $minutes, range: 0...480, step: 15)
            }
            .themedForm()
            .navigationTitle("New milestone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let milestone = GoalMilestone(title: title, level: level, due: due.startOfDay, minutes: minutes,
                                                      order: (goal.milestones.map { $0.order }.max() ?? 0) + 1)
                        context.insert(milestone)
                        milestone.goal = goal
                        try? context.save()
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Splits the time left into evenly spaced milestones that you can rename afterwards.
private struct BreakdownSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var goal: LongTermGoal
    @State private var level: MilestoneLevel = .month
    @State private var minutes = 60

    private var dates: [Date] {
        let start = max(Date.now.startOfDay, goal.startDate.startOfDay)
        let days = goal.targetDate.days(since: start)
        let step: Int
        switch level {
        case .year: step = 365
        case .quarter: step = 91
        case .month: step = 30
        case .week: step = 7
        case .day: step = 1
        }
        guard days > 0 else { return [] }
        let count = min(60, max(1, days / step))
        return (1...count).map { start.adding(days: days * $0 / count) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Split into", selection: $level) {
                        ForEach(MilestoneLevel.allCases.filter { $0 != .day }) { Text($0.label + "s").tag($0) }
                    }
                    DurationStepper(title: "Time for each", minutes: $minutes, range: 0...480, step: 15)
                } footer: {
                    Text(dates.isEmpty ? "The target date has passed." : "Adds \(dates.count) milestones up to \(goal.targetDate.formatted(date: .abbreviated, time: .omitted)). Rename them to say what each step is.")
                }
            }
            .themedForm()
            .navigationTitle("Break down")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let base = (goal.milestones.map { $0.order }.max() ?? 0) + 1
                        let name = level.label.replacingOccurrences(of: " milestone", with: "").replacingOccurrences(of: " objective", with: "")
                        for (index, date) in dates.enumerated() {
                            let milestone = GoalMilestone(title: "\(name) \(index + 1) of \(dates.count)", level: level,
                                                          due: date, minutes: minutes, order: base + index)
                            context.insert(milestone)
                            milestone.goal = goal
                        }
                        try? context.save()
                        dismiss()
                    }
                    .disabled(dates.isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct CheckInSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var goal: LongTermGoal
    @State private var progress = 0.0
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                if goal.milestones.isEmpty {
                    Section("Progress") {
                        Text(Insights.percent(progress)).font(.title2.weight(.bold))
                        Slider(value: $progress, in: 0...1, step: 0.05)
                    }
                }
                Section("Note") { TextField("What changed?", text: $note, axis: .vertical) }
            }
            .themedForm()
            .navigationTitle("Progress update")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { progress = goal.progress }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if goal.milestones.isEmpty { goal.manualProgress = progress }
                        let item = GoalCheckIn(progress: goal.milestones.isEmpty ? progress : goal.progress, note: note)
                        context.insert(item)
                        item.goal = goal
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

extension Insights {
    /// Focus time logged against the goal's milestones, plus ticked-off planned blocks that had no timer.
    static func goalMinutes(_ goal: LongTermGoal, in context: ModelContext) -> Int {
        let ids = Set(goal.milestones.map { $0.uid })
        guard !ids.isEmpty else { return 0 }
        let sessions = Records.all(FocusSession.self, in: context).filter { session in
            guard let id = session.linkedID else { return false }
            return ids.contains(id)
        }
        let sessionTasks = Set(sessions.compactMap { $0.taskID })
        let tasks = Records.all(PlanTask.self, in: context).filter { task in
            guard task.status == .done, let id = task.linkedID else { return false }
            return ids.contains(id) && !sessionTasks.contains(task.uid)
        }
        return sessions.reduce(0) { $0 + $1.minutes } + tasks.reduce(0) { $0 + $1.minutes }
    }
}
