import LifeResetCore
import SwiftData
import SwiftUI

// MARK: - Habits

struct HabitsManager: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Habit.order) private var habits: [Habit]
    @State private var editing: Habit?
    @State private var isAdding = false

    var body: some View {
        List {
            ForEach(habits) { habit in
                Button { editing = habit } label: {
                    HStack {
                        Label(habit.title, systemImage: habit.icon).foregroundStyle(.primary)
                        Spacer()
                        Text(habit.frequency == .weekly ? "\(habit.weeklyTarget)× a week, \(habit.weeklyStreak)-week streak"
                             : "\(habit.scheduleText)\(habit.secondReminder >= 0 || habit.reminder >= 0 ? " · " + [habit.reminder, habit.secondReminder].filter { $0 >= 0 }.map(DayTime.text).joined(separator: ", ") : "")")
                            .secondaryText()
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .onDelete { offsets in
                for index in offsets { context.delete(habits[index]) }
                try? context.save()
                Reminders.rebuild(in: context)
            }
            .listRowBackground(Theme.card)
        }
        .themedForm()
        .navigationTitle("Habits")
        .toolbar { Button("Add habit", systemImage: "plus") { isAdding = true } }
        .sheet(item: $editing) { HabitEditor(habit: $0) }
        .sheet(isPresented: $isAdding) { HabitEditor(habit: nil) }
    }
}

private struct HabitEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var habit: Habit?
    @State private var title = ""
    @State private var icon = "checkmark"
    @State private var frequency: HabitFrequency = .daily
    @State private var weeklyTarget = 3
    @State private var customXP = false
    @State private var xp = 30
    @State private var hasReminder = false
    @State private var reminder = 1260
    @State private var hasSecond = false
    @State private var second = 1140
    @State private var daysMask = 0
    @State private var anchor = Date.now.startOfDay

    private let icons = ["checkmark", "sparkles", "mouth", "book", "drop.fill", "bed.double", "pencil", "brain.head.profile",
                         "figure.walk", "sun.max.fill", "leaf.fill", "scissors", "iphone.slash", "hammer.fill"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Habit, e.g. Skincare", text: $title)
                    Picker("Icon", selection: $icon) {
                        ForEach(icons, id: \.self) { Image(systemName: $0).tag($0) }
                    }
                    Picker("How often", selection: $frequency) {
                        ForEach(HabitFrequency.allCases) { Text($0.label).tag($0) }
                    }
                    if frequency == .weekly {
                        Stepper("\(weeklyTarget) days a week", value: $weeklyTarget, in: 1...7)
                    }
                    if frequency == .days {
                        WeekdayPicker(mask: $daysMask)
                    }
                    if frequency == .fortnightly {
                        DatePicker("A day it's due", selection: $anchor, displayedComponents: .date)
                    }
                }
                Section {
                    Toggle("Reminder", isOn: $hasReminder)
                    if hasReminder {
                        TimeField(title: "At", minutes: $reminder)
                        Toggle("Second reminder", isOn: $hasSecond)
                        if hasSecond { TimeField(title: "Also at", minutes: $second) }
                    }
                    Toggle("Custom XP", isOn: $customXP)
                    if customXP { Stepper("\(xp) XP each time", value: $xp, in: 0...200, step: 5) }
                } footer: {
                    Text("Without custom XP, each completion earns the amount set in Profile > XP rewards.")
                }
            }
            .themedForm()
            .navigationTitle(habit == nil ? "New habit" : "Edit habit")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: load)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty
                                                          || (frequency == .days && daysMask == 0))
                }
            }
        }
    }

    private func load() {
        guard let habit else { return }
        title = habit.title
        icon = habit.icon
        frequency = habit.frequency
        weeklyTarget = habit.weeklyTarget
        customXP = habit.xp >= 0
        xp = habit.xp >= 0 ? habit.xp : XP.amount(for: .habitDone)
        hasReminder = habit.reminder >= 0
        if habit.reminder >= 0 { reminder = habit.reminder }
        hasSecond = habit.secondReminder >= 0
        if habit.secondReminder >= 0 { second = habit.secondReminder }
        daysMask = habit.daysMask
        anchor = habit.anchorDate ?? Date.now.startOfDay
    }

    private func save() {
        let item: Habit
        if let habit {
            item = habit
        } else {
            let count = Records.all(Habit.self, in: context).count
            item = Habit(title: title, icon: icon, order: count)
            item.uid = UUID()
            context.insert(item)
        }
        item.title = title
        item.icon = icon
        item.frequencyRaw = frequency.rawValue
        item.weeklyTarget = weeklyTarget
        item.xp = customXP ? xp : -1
        item.reminder = hasReminder ? reminder : -1
        item.secondReminder = hasReminder && hasSecond ? second : -1
        item.daysMask = daysMask
        item.anchorDate = frequency == .fortnightly ? anchor.startOfDay : item.anchorDate
        try? context.save()
        Reminders.rebuild(in: context)
        dismiss()
    }
}

// MARK: - Skills

struct SkillsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Skill.createdAt) private var skills: [Skill]
    @State private var isAdding = false
    @State private var newName = ""

    var body: some View {
        List {
            if skills.isEmpty {
                ContentUnavailableView("No skills yet", systemImage: "hammer",
                                       description: Text("Add something you want to learn, like video editing or Python."))
                    .listRowBackground(Color.clear)
            }
            ForEach(skills) { skill in
                NavigationLink { SkillDetail(skill: skill) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(skill.name).font(.headline)
                        Bar(value: skill.progress, color: Theme.color(.personal))
                        Text("\(skill.lessonsDone) of \(skill.lessonsTotal) lessons, \(DayTime.duration(Insights.skillMinutes(skill, in: context))) practised")
                            .secondaryText()
                    }
                    .padding(.vertical, 4)
                }
            }
            .onDelete { offsets in
                for index in offsets { context.delete(skills[index]) }
                try? context.save()
            }
            .listRowBackground(Theme.card)
        }
        .themedForm()
        .navigationTitle("Skills")
        .toolbar { Button("Add skill", systemImage: "plus") { isAdding = true } }
        .alert("New skill", isPresented: $isAdding) {
            TextField("Skill name", text: $newName)
            Button("Add") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                newName = ""
                guard !name.isEmpty else { return }
                context.insert(Skill(name: name))
                try? context.save()
            }
            Button("Cancel", role: .cancel) { newName = "" }
        }
    }
}

private struct SkillDetail: View {
    @Environment(\.modelContext) private var context
    @Bindable var skill: Skill
    @State private var isFocusing = false

    var body: some View {
        Form {
            Section {
                Bar(value: skill.progress, color: Theme.color(.personal))
                Stepper("Lessons done: \(skill.lessonsDone)", value: $skill.lessonsDone, in: 0...max(skill.lessonsTotal, 1))
                Stepper("Lessons in the plan: \(skill.lessonsTotal)", value: $skill.lessonsTotal, in: 1...500)
                LabeledContent("Time practised", value: DayTime.duration(Insights.skillMinutes(skill, in: context)))
                Button("Start a practice session", systemImage: "timer") { isFocusing = true }
            }
            Section("Plan") {
                TextField("Learning resources (courses, books, videos)", text: $skill.resources, axis: .vertical)
                TextField("Projects to build", text: $skill.projects, axis: .vertical)
                Toggle("Target date", isOn: Binding(
                    get: { skill.targetDate != nil },
                    set: { skill.targetDate = $0 ? Date.now.adding(days: 90) : nil }))
                if let date = skill.targetDate {
                    DatePicker("Finish by", selection: Binding(get: { date }, set: { skill.targetDate = $0 }),
                               displayedComponents: .date)
                }
            }
            Section("Notes") { TextField("Notes", text: $skill.notes, axis: .vertical) }
        }
        .themedForm()
        .navigationTitle(skill.name)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $isFocusing) {
            FocusView(title: skill.name, category: .personal, linkedID: skill.uid)
        }
    }
}

extension Insights {
    static func skillMinutes(_ skill: Skill, in context: ModelContext) -> Int {
        let id = skill.uid
        return Records.all(FocusSession.self, in: context).filter { $0.linkedID == id }.reduce(0) { $0 + $1.minutes }
    }
}

// MARK: - Journal

struct JournalView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \JournalEntry.date, order: .reverse) private var entries: [JournalEntry]
    @State private var search = ""

    private var shown: [JournalEntry] {
        guard !search.isEmpty else { return entries }
        return entries.filter {
            $0.title.localizedCaseInsensitiveContains(search) || $0.content.localizedCaseInsensitiveContains(search)
                || $0.tags.localizedCaseInsensitiveContains(search) || $0.category.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        List {
            if entries.isEmpty {
                ContentUnavailableView("No entries yet", systemImage: "book.closed",
                                       description: Text("Write about your day, an idea, or something you noticed."))
                    .listRowBackground(Color.clear)
            }
            ForEach(shown) { entry in
                NavigationLink { JournalEditor(entry: entry) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title.isEmpty ? "Untitled" : entry.title).font(.headline)
                        Text("\(entry.date.formatted(date: .abbreviated, time: .omitted)) · \(entry.category)")
                            .font(.caption).foregroundStyle(Theme.secondary)
                        if !entry.content.isEmpty { Text(entry.content).secondaryText().lineLimit(2) }
                    }
                }
            }
            .onDelete { offsets in
                let items = shown
                for index in offsets { context.delete(items[index]) }
                try? context.save()
            }
            .listRowBackground(Theme.card)
        }
        .themedForm()
        .searchable(text: $search)
        .navigationTitle("Journal")
        .toolbar {
            Button("New entry", systemImage: "square.and.pencil") {
                let entry = JournalEntry(date: .now)
                context.insert(entry)
                try? context.save()
            }
        }
    }
}

struct JournalEditor: View {
    @Bindable var entry: JournalEntry

    var body: some View {
        Form {
            TextField("Title", text: $entry.title)
            DatePicker("Date", selection: $entry.date, displayedComponents: .date)
            Picker("Category", selection: $entry.category) {
                ForEach(["Reflection", "Study", "Business", "Fitness", "Ideas", "Gratitude", "Other"], id: \.self) { Text($0).tag($0) }
            }
            TextField("Tags, separated by commas", text: $entry.tags)
            Section {
                TextField("Write here", text: $entry.content, axis: .vertical).lineLimit(8...40)
            }
        }
        .themedForm()
        .navigationTitle(entry.title.isEmpty ? "Entry" : entry.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
