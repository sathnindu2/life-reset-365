import Charts
import LifeResetCore
import SwiftData
import SwiftUI

/// A saved list of exercises to start a workout from.
struct Routine: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var items: [RoutineItem]

    struct RoutineItem: Codable, Equatable, Hashable {
        var exercise: String
        var sets: Int
        var reps: Int
    }

    private static let key = "fitness.routines"

    static func load() -> [Routine] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Routine].self, from: $0) } ?? []
    }

    static func save(_ routines: [Routine]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(routines), forKey: key)
    }
}

struct FitnessView: View {
    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]
    @Query(sort: \Workout.date, order: .reverse) private var workouts: [Workout]
    @State private var isAdding = false

    var body: some View {
        List {
            if let profile = profiles.first {
                Section { GymWeekCard(profile: profile) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                Section {
                    TargetStepper(profile: profile)
                    NavigationLink { FitnessForm(profile: profile).navigationTitle("Training days") } label: {
                        Label("Usual training days and time", systemImage: "calendar")
                    }
                    NavigationLink { RoutinesView() } label: { Label("Routines", systemImage: "list.bullet.rectangle") }
                    NavigationLink { ExerciseLibrary() } label: { Label("Exercise library", systemImage: "books.vertical") }
                } footer: {
                    Text("Four to six sessions is plenty. Muscles grow on rest days, so keep at least one or two.")
                }
                .listRowBackground(Theme.card)
            }
            weeklyChart
            Section("Workout history") {
                if workouts.isEmpty { Text("Tick off a planned workout or add one here.").secondaryText() }
                ForEach(workouts) { workout in
                    NavigationLink { WorkoutDetail(workout: workout) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(workout.title.isEmpty ? "Workout" : workout.title)
                            Text("\(workout.date.formatted(date: .abbreviated, time: .omitted)), \(DayTime.duration(workout.minutes))\(workout.sets.isEmpty ? "" : ", \(workout.sets.count) exercises")")
                                .secondaryText()
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { delete(workouts[index]) }
                }
            }
            .listRowBackground(Theme.card)
        }
        .themedForm()
        .navigationTitle("Fitness")
        .toolbar { Button("Add workout", systemImage: "plus") { isAdding = true } }
        .sheet(isPresented: $isAdding) { WorkoutEditor() }
    }

    private struct WeekCount: Identifiable {
        var week: Date
        var count: Int
        var id: Date { week }
    }

    private var weeklyChart: some View {
        let thisWeek = Date.now.startOfWeek
        let weeks = (0..<8).reversed().map { thisWeek.adding(days: -7 * $0) }
        let points = weeks.map { start in
            WeekCount(week: start, count: Set(workouts.filter { $0.date >= start && $0.date < start.adding(days: 7) }
                .map { $0.date.startOfDay }).count)
        }
        let target = profiles.first?.gymWeeklyTarget ?? 4
        return Section("Sessions per week") {
            Chart {
                ForEach(points) { BarMark(x: .value("Week", $0.week, unit: .weekOfYear), y: .value("Sessions", $0.count)).foregroundStyle(Theme.green) }
                RuleMark(y: .value("Target", target)).foregroundStyle(.white.opacity(0.5))
            }
            .frame(height: 150)
            let hit = points.dropLast().filter { $0.count >= target }.count
            Text("Target met in \(hit) of the last 7 full weeks.").secondaryText()
        }
        .listRowBackground(Theme.card)
    }

    private func delete(_ workout: Workout) {
        let day = workout.date.startOfDay
        let others = workouts.filter { $0.date.startOfDay == day }.count - 1
        if others <= 0 { XP.revoke("workout-\(day.dayKey)", in: context) }
        context.delete(workout)
        try? context.save()
    }
}

private struct TargetStepper: View {
    @Bindable var profile: UserProfile

    var body: some View {
        Stepper("Weekly target: \(profile.gymWeeklyTarget) sessions", value: $profile.gymWeeklyTarget, in: 1...6)
        VStack(alignment: .leading, spacing: 8) {
            Text("Strength training days").font(.subheadline)
            WeekdayPicker(mask: $profile.gymWeekdays)
        }
        .padding(.vertical, 4)
    }
}

struct WorkoutDetail: View {
    @Bindable var workout: Workout

    var body: some View {
        Form {
            Section {
                LabeledContent("Date", value: workout.date.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Length", value: DayTime.duration(workout.minutes))
            }
            if !workout.sets.isEmpty {
                Section("Exercises") {
                    ForEach(workout.sortedSets) { item in
                        LabeledContent(item.exercise,
                                       value: "\(item.sets) × \(item.reps)\(item.weightKg > 0 ? " at \(item.weightKg.formatted()) kg" : "")")
                    }
                }
            }
            if !workout.exercises.isEmpty { Section("Planned") { Text(workout.exercises) } }
            Section("Training notes") { TextField("How it felt, what to change", text: $workout.notes, axis: .vertical) }
        }
        .themedForm()
        .navigationTitle(workout.title.isEmpty ? "Workout" : workout.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct WorkoutEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var library: [Exercise]
    @State private var title = ""
    @State private var date = Date.now
    @State private var minutes = 60
    @State private var items: [Row] = []
    @State private var notes = ""
    @State private var routines = Routine.load()

    struct Row: Identifiable {
        var id = UUID()
        var exercise = ""
        var sets = 3
        var reps = 10
        var weight = 0.0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. Upper body", text: $title)
                    DatePicker("Date", selection: $date, in: ...Date.now)
                    DurationStepper(title: "Length", minutes: $minutes, range: 5...240, step: 5)
                    if !routines.isEmpty {
                        Menu("Start from a routine") {
                            ForEach(routines) { routine in
                                Button(routine.name) {
                                    title = routine.name
                                    items = routine.items.map { Row(exercise: $0.exercise, sets: $0.sets, reps: $0.reps) }
                                }
                            }
                        }
                    }
                }
                Section("Exercises done") {
                    ForEach($items) { $row in
                        VStack(alignment: .leading, spacing: 6) {
                            Picker("Exercise", selection: $row.exercise) {
                                Text("Choose").tag("")
                                ForEach(library) { Text($0.name).tag($0.name) }
                            }
                            Stepper("\(row.sets) sets", value: $row.sets, in: 1...10)
                            Stepper("\(row.reps) reps", value: $row.reps, in: 1...100)
                            Stepper(row.weight == 0 ? "No weight" : "\(row.weight.formatted()) kg", value: $row.weight, in: 0...300, step: 2.5)
                        }
                    }
                    .onDelete { items.remove(atOffsets: $0) }
                    Button("Add an exercise", systemImage: "plus") { items.append(Row()) }
                }
                Section("Notes") { TextField("Training notes", text: $notes, axis: .vertical) }
            }
            .themedForm()
            .navigationTitle("Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespaces).isEmpty ? "Workout" : title
        let workout = Workout(date: date, title: name, minutes: minutes, exercises: "")
        workout.notes = notes
        context.insert(workout)
        for (index, row) in items.enumerated() where !row.exercise.isEmpty {
            let item = ExerciseSet(exercise: row.exercise, sets: row.sets, reps: row.reps, weightKg: row.weight, order: index)
            context.insert(item)
            item.workout = workout
        }
        XP.award(.workout, key: "workout-\(date.dayKey)", note: name, date: date, in: context)
        try? context.save()
        dismiss()
    }
}

struct ExerciseLibrary: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var name = ""
    @State private var group = "Other"

    var body: some View {
        List {
            Section("Add your own") {
                TextField("Exercise name", text: $name)
                Picker("Muscle group", selection: $group) {
                    ForEach(["Legs", "Chest", "Back", "Shoulders", "Arms", "Core", "Cardio", "Mobility", "Other"], id: \.self) { Text($0).tag($0) }
                }
                Button("Add") {
                    context.insert(Exercise(name: name.trimmingCharacters(in: .whitespaces), group: group, isCustom: true))
                    try? context.save()
                    name = ""
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .listRowBackground(Theme.card)
            let groups = Dictionary(grouping: exercises) { $0.group }
            ForEach(groups.keys.sorted(), id: \.self) { key in
                Section(key) {
                    ForEach(groups[key] ?? []) { exercise in
                        Text(exercise.name + (exercise.isCustom ? "  · yours" : ""))
                    }
                    .onDelete { offsets in
                        let items = groups[key] ?? []
                        for index in offsets { context.delete(items[index]) }
                        try? context.save()
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .themedForm()
        .navigationTitle("Exercises")
    }
}

struct RoutinesView: View {
    @State private var routines = Routine.load()
    @State private var editing: Routine?

    var body: some View {
        List {
            if routines.isEmpty {
                Text("Save a list of exercises you do often, like Push day or Legs.").secondaryText()
            }
            ForEach(routines) { routine in
                Button { editing = routine } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(routine.name).foregroundStyle(.primary)
                        Text(routine.items.map { $0.exercise }.joined(separator: ", ")).secondaryText().lineLimit(2)
                    }
                }
            }
            .onDelete { offsets in
                routines.remove(atOffsets: offsets)
                Routine.save(routines)
            }
        }
        .themedForm()
        .navigationTitle("Routines")
        .toolbar {
            Button("New routine", systemImage: "plus") { editing = Routine(name: "", items: []) }
        }
        .sheet(item: $editing) { routine in
            RoutineEditor(routine: routine) { saved in
                if let index = routines.firstIndex(where: { $0.id == saved.id }) {
                    routines[index] = saved
                } else {
                    routines.append(saved)
                }
                Routine.save(routines)
            }
        }
    }
}

private struct RoutineEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var library: [Exercise]
    @State var routine: Routine
    var onSave: (Routine) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Routine name", text: $routine.name)
                Section("Exercises") {
                    ForEach(routine.items.indices, id: \.self) { index in
                        VStack(alignment: .leading) {
                            Picker("Exercise", selection: $routine.items[index].exercise) {
                                Text("Choose").tag("")
                                ForEach(library) { Text($0.name).tag($0.name) }
                            }
                            Stepper("\(routine.items[index].sets) × \(routine.items[index].reps)",
                                    value: $routine.items[index].reps, in: 1...100)
                            Stepper("Sets: \(routine.items[index].sets)", value: $routine.items[index].sets, in: 1...10)
                        }
                    }
                    .onDelete { routine.items.remove(atOffsets: $0) }
                    Button("Add an exercise", systemImage: "plus") {
                        routine.items.append(.init(exercise: "", sets: 3, reps: 10))
                    }
                }
            }
            .themedForm()
            .navigationTitle("Routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        routine.items.removeAll { $0.exercise.isEmpty }
                        onSave(routine)
                        dismiss()
                    }
                    .disabled(routine.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
