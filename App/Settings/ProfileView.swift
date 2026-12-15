import LifeResetCore
import SwiftData
import SwiftUI

struct ProfileView: View {
    @Query private var profiles: [UserProfile]

    var body: some View {
        NavigationStack {
            List {
                if let profile = profiles.first {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(profile.name.isEmpty ? "Your profile" : profile.name).font(.title2.weight(.semibold))
                            Text("Day \(profile.dayNumber) of \(profile.challengeDays)").secondaryText()
                        }
                    }
                    .listRowBackground(Theme.card)

                    Section("Plan") {
                        NavigationLink { DayStep(profile: profile).navigationTitle("Day and study") } label: {
                            Label("Day and study", systemImage: "clock")
                        }
                        NavigationLink { CommitmentsForm().navigationTitle("Commitments") } label: {
                            Label("School, tuition and commitments", systemImage: "calendar")
                        }
                        NavigationLink { ProjectsView() } label: { Label("Projects", systemImage: "folder") }
                        NavigationLink { FitnessForm(profile: profile).navigationTitle("Fitness") } label: {
                            Label("Fitness", systemImage: "figure.run")
                        }
                        NavigationLink { WorkoutHistory() } label: { Label("Workout history", systemImage: "dumbbell") }
                        NavigationLink { BusinessForm().navigationTitle("Business") } label: {
                            Label("Business", systemImage: "briefcase")
                        }
                        NavigationLink { TargetsView(profile: profile) } label: {
                            Label("Targets and habits", systemImage: "target")
                        }
                    }
                    .listRowBackground(Theme.card)

                    Section("App") {
                        NavigationLink { ChallengeSettings(profile: profile) } label: {
                            Label("Challenge and reminders", systemImage: "bell")
                        }
                        NavigationLink { XPSettings() } label: { Label("XP rewards", systemImage: "bolt") }
                    }
                    .listRowBackground(Theme.card)

                    Section {
                        Label("Your data is stored only on this iPhone. Deleting the app deletes it.", systemImage: "lock")
                            .secondaryText()
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedForm()
            .navigationTitle("Profile")
        }
    }
}

private struct TargetsView: View {
    @Bindable var profile: UserProfile

    var body: some View {
        Form {
            DailyTargetsSections(profile: profile)
            HabitsSection()
        }
        .themedForm()
        .navigationTitle("Targets and habits")
    }
}

private struct ChallengeSettings: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile

    var body: some View {
        Form {
            Section("You") {
                TextField("Your name", text: $profile.name)
                Stepper("Age: \(profile.age)", value: $profile.age, in: 13...70)
            }
            Section("Challenge") {
                if let start = profile.startDate {
                    LabeledContent("Started", value: start.formatted(date: .abbreviated, time: .omitted))
                }
                Stepper("Length: \(profile.challengeDays) days", value: $profile.challengeDays, in: 30...730, step: 5)
                DatePicker("A/L exam", selection: Binding(
                    get: { profile.examDate ?? Date.now.adding(days: 365) },
                    set: { profile.examDate = $0 }), displayedComponents: .date)
                if profile.examDate == nil { Text("No exam date set yet.").secondaryText() }
            }
            Section("Reminders") { ReminderToggle(profile: profile) }
        }
        .themedForm()
        .navigationTitle("Challenge and reminders")
        .onDisappear {
            try? context.save()
            Reminders.rebuild(in: context)
        }
    }
}

private struct XPSettings: View {
    @State private var amounts: [XPReason: Int] = [:]

    var body: some View {
        Form {
            Section {
                ForEach(XPReason.allCases.filter { $0 != .weeklyReview }, id: \.self) { reason in
                    Stepper(value: Binding(
                        get: { amounts[reason] ?? XP.amount(for: reason) },
                        set: { value in
                            amounts[reason] = value
                            XP.setAmount(value, for: reason)
                        }), in: 0...500, step: 5) {
                        LabeledContent(reason.label, value: "\(amounts[reason] ?? XP.amount(for: reason)) XP")
                    }
                }
            } footer: {
                Text("Changes apply from now on. XP you already earned stays the same.")
            }
        }
        .themedForm()
        .navigationTitle("XP rewards")
    }
}

private struct WorkoutHistory: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Workout.date, order: .reverse) private var workouts: [Workout]
    @State private var isAdding = false

    var body: some View {
        List {
            if workouts.isEmpty {
                ContentUnavailableView("No workouts yet", systemImage: "dumbbell",
                                       description: Text("Tick off a planned workout or add one here."))
                    .listRowBackground(Color.clear)
            }
            ForEach(workouts) { workout in
                VStack(alignment: .leading, spacing: 4) {
                    Text(workout.title)
                    Text("\(workout.date.formatted(date: .abbreviated, time: .omitted)), \(DayTime.duration(workout.minutes))")
                        .secondaryText()
                    if !workout.exercises.isEmpty { Text(workout.exercises).secondaryText() }
                }
                .listRowBackground(Theme.card)
            }
            .onDelete { offsets in
                let removed = offsets.map { workouts[$0] }
                for workout in removed {
                    let day = workout.date.startOfDay
                    let others = workouts.filter { $0.date.startOfDay == day }.count - 1
                    if others <= 0 { XP.revoke("workout-\(day.dayKey)", in: context) }
                    context.delete(workout)
                }
                try? context.save()
            }
        }
        .themedForm()
        .navigationTitle("Workouts")
        .toolbar { Button("Add workout", systemImage: "plus") { isAdding = true } }
        .sheet(isPresented: $isAdding) { WorkoutEditor() }
    }
}

private struct WorkoutEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var date = Date.now
    @State private var minutes = 60
    @State private var exercises = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, e.g. Upper body", text: $title)
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                DurationStepper(title: "Length", minutes: $minutes, range: 5...240, step: 5)
                TextField("Exercises, sets and reps", text: $exercises, axis: .vertical).lineLimit(3...12)
            }
            .themedForm()
            .navigationTitle("New workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        context.insert(Workout(date: date, title: title, minutes: minutes, exercises: exercises))
                        XP.award(.workout, key: "workout-\(date.dayKey)", note: title, date: date, in: context)
                        try? context.save()
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
