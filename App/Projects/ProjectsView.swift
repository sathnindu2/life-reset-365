import LifeResetCore
import SwiftData
import SwiftUI

struct ProjectsView: View {
    @Query(sort: \Project.deadline) private var projects: [Project]
    @State private var isAdding = false

    var body: some View {
        List {
            let open = projects.filter { !$0.isDone }
            let done = projects.filter { $0.isDone }
            if projects.isEmpty {
                ContentUnavailableView("No projects yet", systemImage: "folder",
                                       description: Text("Add an assignment, report or business project and its work gets planned before the deadline."))
                    .listRowBackground(Color.clear)
            }
            if !open.isEmpty {
                Section("Open") {
                    ForEach(open) { project in
                        NavigationLink { ProjectDetail(project: project) } label: { ProjectRow(project: project) }
                    }
                }
                .listRowBackground(Theme.card)
            }
            if !done.isEmpty {
                Section("Finished") {
                    ForEach(done) { project in
                        NavigationLink { ProjectDetail(project: project) } label: { ProjectRow(project: project) }
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .themedForm()
        .navigationTitle("Projects")
        .toolbar { Button("Add project", systemImage: "plus") { isAdding = true } }
        .sheet(isPresented: $isAdding) { ProjectEditor() }
    }
}

struct ProjectRow: View {
    var project: Project

    private var dueColor: Color {
        if project.isDone { return Theme.secondary }
        let left = project.deadline.days(since: .now)
        return left < 0 ? Theme.red : left <= 3 ? Theme.amber : Theme.secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(project.title).font(.headline)
                Spacer()
                Text(project.isDone ? "Done" : project.deadline.dueText).font(.footnote).foregroundStyle(dueColor)
            }
            Bar(value: project.progress, color: Theme.amber)
            if !project.isDone {
                Text("\(DayTime.duration(project.remainingMinutes)) left of \(DayTime.duration(project.estimatedMinutes))")
                    .secondaryText()
            }
        }
        .padding(.vertical, 4)
    }
}

struct ProjectDetail: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var project: Project
    @Query(sort: \Project.deadline) private var projects: [Project]
    @State private var isFocusing = false
    @State private var isConfirmingDelete = false

    var body: some View {
        Form {
            Section { ProjectRow(project: project) }
            Section {
                Toggle("Finished", isOn: Binding(
                    get: { project.isDone },
                    set: { TaskActions.setDone(project, $0, in: context) }))
                if !project.isDone {
                    Button("Start a focus session", systemImage: "timer") { isFocusing = true }
                }
            }
            Section {
                ForEach(project.sortedMilestones) { milestone in
                    Button {
                        milestone.isDone.toggle()
                        try? context.save()
                    } label: {
                        HStack {
                            Image(systemName: milestone.isDone ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(milestone.isDone ? Theme.green : Theme.secondary)
                            VStack(alignment: .leading) {
                                Text(milestone.title).foregroundStyle(.primary)
                                Text("\(DayTime.duration(milestone.minutes)), by \(milestone.due.formatted(.dateTime.weekday().day().month()))")
                                    .secondaryText()
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    let items = project.sortedMilestones
                    for index in offsets { context.delete(items[index]) }
                    try? context.save()
                }
            } header: {
                Text("Steps")
            }
            Section("Details") {
                TextField("Name", text: $project.title)
                TextField("Description", text: $project.details, axis: .vertical)
                DatePicker("Deadline", selection: $project.deadline, displayedComponents: .date)
                PriorityPicker(raw: $project.priorityRaw)
                DurationStepper(title: "Total work", minutes: $project.estimatedMinutes, range: 30...12000, step: 30)
                Picker("Needs this first", selection: $project.dependsOn) {
                    Text("Nothing").tag(UUID?.none)
                    ForEach(projects.filter { $0.uid != project.uid && $0.dependsOn != project.uid }) {
                        Text($0.title).tag(UUID?.some($0.uid))
                    }
                }
            }
            Section {
                Button("Delete project", role: .destructive) { isConfirmingDelete = true }
            }
        }
        .themedForm()
        .navigationTitle(project.title)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $isFocusing) {
            FocusView(title: project.title, category: .project, linkedID: project.uid)
        }
        .confirmationDialog("Delete this project and its steps?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(project)
                try? context.save()
                Reminders.rebuild(in: context)
                dismiss()
            }
        }
    }
}

struct ProjectEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Project> { !$0.isDone }, sort: \Project.deadline) private var projects: [Project]
    @State private var title = ""
    @State private var details = ""
    @State private var deadline = Date.now.startOfDay.adding(days: 7)
    @State private var kind: ProjectKind = .assignment
    @State private var priority = PriorityLevel.high.rawValue
    @State private var estimated = 180
    @State private var alreadyDone = 0
    @State private var addsSteps = true
    @State private var dependsOn: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. Business presentation", text: $title)
                    TextField("Description (optional)", text: $details, axis: .vertical)
                    Picker("Type", selection: $kind) {
                        ForEach(ProjectKind.allCases) { Text($0.label).tag($0) }
                    }
                    DatePicker("Deadline", selection: $deadline, in: Date.now.startOfDay..., displayedComponents: .date)
                    PriorityPicker(raw: $priority)
                }
                Section {
                    DurationStepper(title: "Total work", minutes: $estimated, range: 30...12000, step: 30)
                    DurationStepper(title: "Already done", minutes: $alreadyDone, range: 0...estimated)
                    Toggle("Suggest steps", isOn: $addsSteps)
                    if !projects.isEmpty {
                        Picker("Needs this first", selection: $dependsOn) {
                            Text("Nothing").tag(UUID?.none)
                            ForEach(projects) { Text($0.title).tag(UUID?.some($0.uid)) }
                        }
                    }
                } footer: {
                    Text("The work is spread over the days before the deadline. You get alerts 7, 3 and 1 days before, and on the day.")
                }
            }
            .themedForm()
            .navigationTitle("New project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: save).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let project = Project(title: title, deadline: deadline.startOfDay, estimatedMinutes: estimated)
        project.details = details
        project.kindRaw = kind.rawValue
        project.priorityRaw = priority
        project.priorMinutes = min(alreadyDone, estimated)
        project.workedMinutes = project.priorMinutes
        project.dependsOn = dependsOn
        context.insert(project)
        if addsSteps {
            let today = Date.now.startOfDay
            let steps = ProjectPlanner.suggestMilestones(totalMinutes: project.remainingMinutes,
                                                         daysUntilDeadline: deadline.days(since: today))
            for (index, step) in steps.enumerated() {
                let milestone = ProjectMilestone(title: step.title, minutes: step.minutes,
                                                 due: today.adding(days: step.dayOffset), order: index)
                context.insert(milestone)
                milestone.project = project
            }
        }
        try? context.save()
        Reminders.rebuild(in: context)
        dismiss()
    }
}
