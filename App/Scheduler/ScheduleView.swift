import LifeResetCore
import SwiftData
import SwiftUI

struct PlanTarget: Identifiable {
    var day: Date
    var replan = false
    var id: String { "\(day.dayKey)-\(replan)" }
}

struct ScheduleView: View {
    @State private var day = Date.now.startOfDay
    @State private var planning: PlanTarget?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                dayPicker
                DayTimeline(day: day) { planning = $0 }
                    .id(day)
            }
            .background(Theme.background)
            .navigationTitle("Planner")
            .toolbar {
                NavigationLink { ProjectsView() } label: { Label("Projects", systemImage: "folder") }
            }
            .sheet(item: $planning) { PlanFlowView(target: $0) }
        }
    }

    private var dayPicker: some View {
        HStack {
            Button { day = day.adding(days: -1) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Previous day")
            Spacer()
            VStack(spacing: 2) {
                Text(day.dayTitle).font(.headline)
                if day != Date.now.startOfDay {
                    Button("Back to today") { day = Date.now.startOfDay }.font(.footnote)
                }
            }
            Spacer()
            Button { day = day.adding(days: 1) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Next day")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}

private struct DayTimeline: View {
    @Environment(\.modelContext) private var context
    @Query private var tasks: [PlanTask]
    @Query private var arriving: [PlanTask]
    @State private var selected: PlanTask?
    @State private var focusing: PlanTask?
    @State private var isAddingToCalendar = false
    @State private var calendarMessage: String?
    var day: Date
    var onPlan: (PlanTarget) -> Void

    init(day: Date, onPlan: @escaping (PlanTarget) -> Void) {
        self.day = day
        self.onPlan = onPlan
        let target = day.startOfDay
        let movedHere: Date? = target
        _tasks = Query(filter: #Predicate<PlanTask> { $0.day == target }, sort: \PlanTask.start)
        _arriving = Query(filter: #Predicate<PlanTask> { $0.movedTo == movedHere }, sort: \PlanTask.start)
    }

    private var isToday: Bool { day == Date.now.startOfDay }
    private var visible: [PlanTask] { tasks.filter { $0.status != .moved && $0.status != .cancelled } }
    private var missed: [PlanTask] {
        guard isToday else { return [] }
        let now = Date.now.minutesIntoDay
        return visible.filter { $0.status == .planned && $0.isTrackable && $0.end <= now }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if visible.isEmpty {
                    empty
                } else {
                    if !missed.isEmpty { missedCard }
                    if !arriving.isEmpty, day >= Date.now.startOfDay { arrivingCard }
                    ForEach(visible) { task in
                        TaskRow(task: task) { selected = task }
                    }
                    if day >= Date.now.startOfDay {
                        Button(isToday ? "Change today's plan" : "Change this plan", systemImage: "slider.horizontal.3") {
                            onPlan(PlanTarget(day: day))
                        }
                        .padding(.top, 8)
                        if CalendarService.hasAccess {
                            Button("Add this day to Apple Calendar", systemImage: "calendar.badge.plus") { isAddingToCalendar = true }
                                .font(.footnote)
                        }
                    }
                }
            }
            .padding(16)
        }
        .confirmationDialog("Add the planned blocks of this day to your default calendar? Your existing events aren't changed.",
                            isPresented: $isAddingToCalendar, titleVisibility: .visible) {
            Button("Add to Calendar") {
                do {
                    let count = try CalendarService.add(visible)
                    calendarMessage = "Added \(count) events."
                } catch {
                    calendarMessage = "The calendar couldn't be updated."
                }
            }
        }
        .alert(calendarMessage ?? "", isPresented: Binding(get: { calendarMessage != nil }, set: { if !$0 { calendarMessage = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $selected) { task in
            TaskSheet(task: task) { focusing = task }
        }
        .fullScreenCover(item: $focusing) { task in
            FocusView(title: task.title, category: task.category, subject: task.subjectName,
                      linkedID: task.linkedID, taskID: task.uid, suggestedMinutes: task.minutes)
        }
    }

    private var empty: some View {
        Card {
            if day >= Date.now.startOfDay {
                Text(isToday ? "No plan for today yet" : "No plan for this day yet").font(.headline)
                Text("Your classes, subjects and deadlines are filled in already. Check them, then approve the timetable.")
                    .secondaryText()
                PrimaryButton(isToday ? "Plan the rest of today" : "Plan this day", icon: "wand.and.stars") {
                    onPlan(PlanTarget(day: day))
                }
            } else {
                Text("Nothing was planned on this day.").secondaryText()
            }
        }
    }

    private var arrivingCard: some View {
        Card(arriving.count == 1 ? "1 task was moved here" : "\(arriving.count) tasks were moved here") {
            Text(arriving.map { $0.title }.joined(separator: ", ")).secondaryText()
            Button("Add to this plan") { onPlan(PlanTarget(day: day)) }.buttonStyle(.bordered)
        }
    }

    private var missedCard: some View {
        Card(missed.count == 1 ? "1 task isn't ticked off" : "\(missed.count) tasks aren't ticked off") {
            Text("Tick what you did. The rest can be fitted into what's left of today.").secondaryText()
            HStack {
                Button("Refit today") { onPlan(PlanTarget(day: day, replan: true)) }
                Button("Move to tomorrow") {
                    for task in missed { TaskActions.move(task, to: day.adding(days: 1), in: context) }
                }
            }
            .buttonStyle(.bordered)
        }
    }
}

struct TaskRow: View {
    @Environment(\.modelContext) private var context
    var task: PlanTask
    var onSelect: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(DayTime.text(task.start)).font(.subheadline.weight(.semibold))
                Text(DayTime.text(task.end)).font(.caption).foregroundStyle(Theme.secondary)
            }
            .monospacedDigit()
            .frame(width: 48, alignment: .trailing)

            if task.isTrackable {
                Button(action: onSelect) { details }.buttonStyle(.plain)
                Button {
                    if task.status == .done {
                        TaskActions.reopen(task, in: context)
                    } else {
                        TaskActions.complete(task, in: context)
                    }
                } label: {
                    Image(systemName: task.status == .done ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(task.status == .done ? Theme.green : Theme.secondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(task.status == .done ? "Mark \(task.title) as not done" : "Mark \(task.title) as done")
            } else {
                Label(task.title, systemImage: Theme.icon(task.category))
                    .secondaryText()
                    .padding(.leading, 12)
                Spacer()
            }
        }
        .padding(.vertical, task.isTrackable ? 8 : 2)
        .padding(.horizontal, 10)
        .background(task.isTrackable ? Theme.card : .clear, in: RoundedRectangle(cornerRadius: 14))
        .opacity(task.status == .skipped ? 0.5 : 1)
    }

    private var details: some View {
        HStack(spacing: 10) {
            Image(systemName: Theme.icon(task.category))
                .foregroundStyle(Theme.color(task.category))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .strikethrough(task.status == .skipped)
                    .multilineTextAlignment(.leading)
                Text(caption).font(.caption).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var caption: String {
        var parts = [DayTime.duration(task.minutes)]
        if task.parts > 1 { parts.append("part \(task.part) of \(task.parts)") }
        if task.status == .skipped { parts.append("skipped") }
        return parts.joined(separator: ", ")
    }
}

/// Everything you can do with one block.
private struct TaskSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var task: PlanTask
    var onFocus: () -> Void
    @State private var reason = ""

    private var xp: Int {
        XP.amount(for: .scheduledTask) + (task.category == .business ? XP.amount(for: .businessTask) : 0)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Time", value: "\(DayTime.text(task.start))–\(DayTime.text(task.end))")
                    LabeledContent("Type", value: task.category.label)
                    LabeledContent("Priority", value: task.priority.label)
                    LabeledContent("XP", value: "\(xp)")
                    if !task.notes.isEmpty { LabeledContent("Notes", value: task.notes) }
                }
                if task.status == .done {
                    Section { action("Mark as not done", "arrow.uturn.backward") { TaskActions.reopen(task, in: context) } }
                } else {
                    Section {
                        action("Mark as done", "checkmark.circle") { TaskActions.complete(task, in: context) }
                        if task.category.isDemanding {
                            action("Start a focus session", "timer") {
                                // Let this sheet close before the timer opens.
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(450))
                                    onFocus()
                                }
                            }
                        }
                    }
                    if !task.isFixed {
                        Section {
                            TextField("Why? (optional, helps future plans)", text: $reason)
                            action("Move to tomorrow", "arrow.right.circle") {
                                TaskActions.move(task, to: max(task.day, Date.now.startOfDay).adding(days: 1),
                                                 reason: reason, in: context)
                            }
                            if task.minutes >= 20 {
                                action("Do half now and half tomorrow", "square.split.2x1") {
                                    task.missReason = reason
                                    TaskActions.splitAcrossDays(task, in: context)
                                }
                            }
                            action("Skip it today", "forward.end") { TaskActions.skip(task, reason: reason, in: context) }
                            action("Cancel it, it's not needed", "xmark.circle") {
                                TaskActions.cancel(task, reason: reason, in: context)
                            }
                        } header: {
                            Text("Can't do it now?")
                        } footer: {
                            Text("Nothing is lost for a missed task. If it has a deadline, it comes back in the next plan.")
                        }
                    }
                }
            }
            .themedForm()
            .navigationTitle(task.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }

    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button {
            run()
            dismiss()
        } label: {
            Label(title, systemImage: icon)
        }
    }
}
