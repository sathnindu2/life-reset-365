import LifeResetCore
import SwiftData
import SwiftUI

/// Water, habits and sleep for today.
struct TrackingCards: View {
    @Environment(\.modelContext) private var context
    var profile: UserProfile
    @Query private var water: [HydrationEntry]
    @Query(sort: \Habit.order) private var habits: [Habit]
    @Query(sort: \SleepRecord.day) private var sleep: [SleepRecord]
    @Query(sort: \ScreenTimeRecord.day) private var screenTime: [ScreenTimeRecord]
    @State private var isLoggingSleep = false
    @State private var isLoggingScreen = false
    @State private var isAddingWater = false
    @State private var customWater = 300

    private var today: Date { Date.now.startOfDay }

    var body: some View {
        waterCard
        sleepCard
        habitsCard
        screenCard
    }

    private var waterCard: some View {
        let entries = water.filter { $0.date >= today }.sorted { $0.date < $1.date }
        let total = entries.reduce(0) { $0 + $1.ml }
        return Card("Water") {
            Bar(value: Double(total) / Double(max(profile.waterTargetML, 1)), color: Theme.blue)
            Text("\(litres(total)) of \(litres(profile.waterTargetML))\(total < profile.waterTargetML ? ", \(litres(profile.waterTargetML - total)) to go" : "")")
                .secondaryText()
            HStack {
                ForEach([200, 250, 500], id: \.self) { amount in
                    Button("+\(amount) ml") {
                        context.insert(HydrationEntry(ml: amount))
                        try? context.save()
                    }
                }
                Button("Other") { isAddingWater = true }
                Spacer()
                if let last = entries.last {
                    Button("Undo", systemImage: "arrow.uturn.backward") {
                        context.delete(last)
                        try? context.save()
                    }
                    .labelStyle(.iconOnly)
                }
            }
            .buttonStyle(.bordered)
        }
        .alert("Add water", isPresented: $isAddingWater) {
            TextField("Millilitres", value: $customWater, format: .number).keyboardType(.numberPad)
            Button("Add") {
                guard customWater > 0, customWater <= 2000 else { return }
                context.insert(HydrationEntry(ml: customWater))
                try? context.save()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Between 1 and 2,000 ml.")
        }
    }

    private var sleepCard: some View {
        let lastNight = sleep.last { $0.day == today }
        let goal = SleepGuidance.recommendedHours(age: profile.age)
        return Card("Sleep") {
            HStack {
                if let lastNight {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(DayTime.duration(lastNight.minutes)).font(.headline)
                        Text("\(DayTime.text(lastNight.bedtime)) to \(DayTime.text(lastNight.wake))").secondaryText()
                    }
                } else {
                    Text("Last night isn't logged. Aim for \(goal.lowerBound)–\(goal.upperBound) hours.").secondaryText()
                }
                Spacer()
                Button(lastNight == nil ? "Log" : "Edit") { isLoggingSleep = true }.buttonStyle(.bordered)
            }
        }
        .sheet(isPresented: $isLoggingSleep) {
            SleepEditor(bedtime: lastNight?.bedtime ?? profile.bedtime, wake: lastNight?.wake ?? profile.wake)
        }
    }

    @ViewBuilder private var habitsCard: some View {
        if !habits.isEmpty {
            Card("Habits") {
                ForEach(habits.filter { $0.isDue(on: today) || $0.isDone(on: today) }) { habit in
                    let isDone = habit.isDone(on: today)
                    Button {
                        TaskActions.toggle(habit, on: today, in: context)
                    } label: {
                        HStack {
                            Label(habit.title, systemImage: habit.icon)
                            Spacer()
                            if habit.frequency == .weekly {
                                Text("\(habit.count(inWeekOf: today))/\(habit.weeklyTarget) this week").secondaryText()
                            } else if habit.reminder >= 0 && habit.frequency == .daily && !isDone {
                                Text(DayTime.text(habit.reminder)).secondaryText()
                            } else if habit.streak > 1 {
                                Text("\(habit.streak) days").secondaryText()
                            }
                            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isDone ? Theme.green : Theme.secondary)
                        }
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isDone ? .isSelected : [])
                }
                ForEach(habits.filter { !$0.isDue(on: today) && !$0.isDone(on: today) }) { habit in
                    Label("\(habit.title) · \(habit.scheduleText)", systemImage: habit.icon)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
    }

    private var screenCard: some View {
        let record = screenTime.last { $0.day == today }
        return Card("Social media") {
            HStack {
                if let record {
                    Text("\(DayTime.duration(record.minutes)) of \(DayTime.duration(profile.screenTargetMinutes)) limit")
                        .foregroundStyle(record.minutes > profile.screenTargetMinutes ? Theme.amber : .primary)
                } else {
                    Text("Check Settings > Screen Time and log today's total.").secondaryText()
                }
                Spacer()
                Button(record == nil ? "Log" : "Edit") { isLoggingScreen = true }.buttonStyle(.bordered)
            }
        }
        .sheet(isPresented: $isLoggingScreen) { ScreenTimeEditor(minutes: record?.minutes ?? 60) }
    }

    private func litres(_ ml: Int) -> String { String(format: "%g L", Double(ml) / 1000) }
}

private struct SleepEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State var bedtime: Int
    @State var wake: Int

    var body: some View {
        let minutes = max(0, SleepGuidance.minutesAsleep(bedtime: bedtime, wake: wake))
        NavigationStack {
            Form {
                TimeField(title: "Fell asleep", minutes: $bedtime)
                TimeField(title: "Woke up", minutes: $wake)
                LabeledContent("Sleep", value: DayTime.duration(minutes))
            }
            .themedForm()
            .navigationTitle("Last night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        TaskActions.logSleep(day: .now, bedtime: bedtime, wake: wake, in: context)
                        dismiss()
                    }
                    .disabled(minutes == 0 || minutes > 960)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct ScreenTimeEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State var minutes: Int

    var body: some View {
        NavigationStack {
            Form {
                DurationStepper(title: "Social media today", minutes: $minutes, range: 0...960, step: 5)
            }
            .themedForm()
            .navigationTitle("Social media")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        let today = Date.now.startOfDay
        if let record = Records.all(ScreenTimeRecord.self, in: context).first(where: { $0.day == today }) {
            record.minutes = minutes
        } else {
            context.insert(ScreenTimeRecord(day: today, minutes: minutes))
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - Evening review

struct ReviewView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var transactions: [XPTransaction]
    @State private var rating = 3
    @State private var wins = ""
    @State private var blockers = ""
    @State private var improve = ""

    private var today: Date { Date.now.startOfDay }

    var body: some View {
        NavigationStack {
            Form {
                report
                Section {
                    RatingPicker(title: "How was today?", value: $rating, low: "Rough", high: "Great")
                    TextField("What did you get done that you're glad about?", text: $wins, axis: .vertical)
                    TextField("What got in the way?", text: $blockers, axis: .vertical)
                    TextField("One thing to do differently tomorrow", text: $improve, axis: .vertical)
                }
            }
            .themedForm()
            .navigationTitle("Evening review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .onAppear(perform: load)
        }
    }

    /// Read from the database, so you are only asked what the app cannot know.
    private var report: some View {
        let tasks = Records.tasks(on: today, in: context).filter { $0.isTrackable && $0.status != .moved }
        let done = tasks.filter { $0.status == .done }.count
        let sessions = Records.sessions(on: today, in: context)
        let study = sessions.filter { $0.category.isAcademic }.reduce(0) { $0 + $1.minutes }
        let work = sessions.filter { !$0.category.isAcademic }.reduce(0) { $0 + $1.minutes }
        let water = Records.all(HydrationEntry.self, in: context).filter { $0.date >= today }.reduce(0) { $0 + $1.ml }
        let workouts = Records.all(Workout.self, in: context).filter { $0.date >= today }.count
        let earned = XP.total(transactions, since: today)
        let fun = Records.all(EntertainmentSession.self, in: context).filter { $0.start >= today }.reduce(0) { $0 + $1.minutes }
        let social = Records.all(ScreenTimeRecord.self, in: context).first { $0.day == today }?.minutes
        let slept = Records.all(SleepRecord.self, in: context).first { $0.day == today }?.minutes
        let open = tasks.filter { $0.status == .planned }
        let subjects = Dictionary(grouping: sessions.filter { $0.category.isAcademic && !$0.subjectName.isEmpty }) { $0.subjectName }
        return Section("What's logged today") {
            LabeledContent("Tasks done", value: tasks.isEmpty ? "No plan" : "\(done) of \(tasks.count)")
            if !open.isEmpty {
                Text("Not done: " + open.map { $0.title }.joined(separator: ", ")).secondaryText()
            }
            LabeledContent("Study", value: DayTime.duration(study))
            ForEach(subjects.keys.sorted(), id: \.self) { name in
                LabeledContent("  \(name)", value: DayTime.duration(subjects[name]?.reduce(0) { $0 + $1.minutes } ?? 0))
            }
            LabeledContent("Free time", value: DayTime.duration(fun))
            LabeledContent("Social media", value: social.map { DayTime.duration($0) } ?? "Not logged")
            LabeledContent("Sleep last night", value: slept.map { DayTime.duration($0) } ?? "Not logged")
            LabeledContent("Business and projects", value: DayTime.duration(work))
            LabeledContent("Workouts", value: "\(workouts)")
            LabeledContent("Water", value: String(format: "%g L", Double(water) / 1000))
            LabeledContent("XP", value: "\(earned)")
        }
    }

    private func load() {
        guard let review = Records.all(DailyReview.self, in: context).first(where: { $0.day == today }) else { return }
        rating = review.rating
        wins = review.wins
        blockers = review.blockers
        improve = review.improve
    }

    private func save() {
        let review: DailyReview
        if let existing = Records.all(DailyReview.self, in: context).first(where: { $0.day == today }) {
            review = existing
        } else {
            review = DailyReview(day: today)
            context.insert(review)
        }
        review.rating = rating
        review.wins = wins
        review.blockers = blockers
        review.improve = improve
        XP.award(.dailyReview, key: "review-\(today.dayKey)", in: context)
        try? context.save()
        dismiss()
    }
}
