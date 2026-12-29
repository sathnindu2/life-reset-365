import LifeResetCore
import SwiftData
import SwiftUI

/// Answers are written to the database as they are typed, so closing the app loses nothing
/// and the survey reopens on the same step.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile

    private let titles = ["Welcome", "Your day", "Fixed commitments", "Your A/L subjects",
                          "Fitness", "Business", "Personal development", "Ready"]

    private var step: Int { min(max(profile.onboardingStep, 0), titles.count - 1) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Bar(value: Double(step + 1) / Double(titles.count))
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                Group {
                    switch step {
                    case 0: WelcomeStep(profile: profile)
                    case 1: DayStep(profile: profile)
                    case 2: CommitmentsForm()
                    case 3: SubjectsStep(profile: profile)
                    case 4: FitnessForm(profile: profile)
                    case 5: BusinessForm()
                    case 6: FocusHabitsStep(profile: profile)
                    default: ReadyStep(profile: profile)
                    }
                }
                .frame(maxHeight: .infinity)

                HStack(spacing: 12) {
                    if step > 0 {
                        Button("Back") { go(to: step - 1) }
                            .frame(minWidth: 80, minHeight: 50)
                    }
                    PrimaryButton(step == titles.count - 1 ? "Start my 365 days" : "Continue") {
                        if step == titles.count - 1 { finish() } else { go(to: step + 1) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Theme.background)
            .navigationTitle(titles[step])
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func go(to next: Int) {
        profile.onboardingStep = next
        try? context.save()
    }

    private func finish() {
        // The starting point each subject's progress is measured from.
        for subject in Records.all(Subject.self, in: context) {
            subject.baseline = subject.completion ?? 0
        }
        profile.startDate = Date.now.startOfDay
        profile.onboardingDone = true
        Migration.createInitialRoadmap(in: context)
        try? context.save()
        Reminders.rebuild(in: context)
    }
}

// MARK: - Steps

private struct WelcomeStep: View {
    @Bindable var profile: UserProfile

    var body: some View {
        Form {
            Section {
                Text("A few questions first, so your plans fit your real life. You can stop at any point and carry on later.")
                    .secondaryText()
            }
            Section {
                Label("Your setup is filled in: Commerce stream (Accounting, Economics, Business Studies) with your 30-day guides from 1 January 2027, the exam on \(profile.examDate?.formatted(date: .long, time: .omitted) ?? "not set"), a \(profile.ambition), a \(profile.studyHourGoal.formatted())-hour study countdown, strength training on \(Weekdays.text(profile.gymWeekdays)), Fin & Min reminders at 5 AM and 7 PM, and the derma stamp every 2 weeks. Change anything here or later in Profile.",
                      systemImage: "checkmark.seal")
                    .font(.footnote)
            }
            Section("About you") {
                TextField("Your name", text: $profile.name)
                Stepper("Age: \(profile.age)", value: $profile.age, in: 13...70)
            }
            Section {
                Toggle("I know my exam date", isOn: Binding(
                    get: { profile.examDate != nil },
                    set: { profile.examDate = $0 ? Date.now.adding(days: 365) : nil }))
                if let date = profile.examDate {
                    DatePicker("A/L exam", selection: Binding(get: { date }, set: { profile.examDate = $0 }),
                               in: Date.now..., displayedComponents: .date)
                }
            } footer: {
                Text("Use the date on the official timetable from the Department of Examinations.")
            }
        }
        .themedForm()
    }
}

struct DayStep: View {
    @Bindable var profile: UserProfile

    private var sleepMinutes: Int { SleepGuidance.minutesAsleep(bedtime: profile.bedtime, wake: profile.wake) }

    var body: some View {
        let hours = SleepGuidance.recommendedHours(age: profile.age)
        Form {
            Section {
                TimeField(title: "Wake up", minutes: $profile.wake)
                TimeField(title: "Bedtime", minutes: $profile.bedtime)
                HStack {
                    Text("Sleep")
                    Spacer()
                    Text(DayTime.duration(max(0, sleepMinutes)))
                        .foregroundStyle(sleepMinutes < hours.lowerBound * 60 ? Theme.amber : Theme.green)
                }
            } header: {
                Text("Sleep")
            } footer: {
                Text("\(hours.lowerBound)–\(hours.upperBound) hours is recommended at \(profile.age). If a plan would leave you with less, bedtime moves earlier.")
            }
            Section("Study") {
                DurationStepper(title: "Study per day", minutes: $profile.studyMinutesTarget, range: 30...480)
                TimeField(title: "I focus best from", minutes: $profile.peakStart)
                TimeField(title: "until", minutes: $profile.peakEnd)
                TextField("How you learn best (notes, videos, past papers)", text: $profile.learningMethods, axis: .vertical)
            }
        }
        .themedForm()
    }
}

struct CommitmentsForm: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Commitment> { $0.date == nil }, sort: \Commitment.start) private var commitments: [Commitment]
    @State private var isAdding = false

    var body: some View {
        Form {
            Section {
                ForEach(commitments) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                        Text("\(Weekdays.text(item.weekdays)), \(DayTime.text(item.start))–\(DayTime.text(item.end))")
                            .secondaryText()
                        if item.travelMinutes > 0 {
                            Text("\(item.travelMinutes) min travel each way").secondaryText()
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(commitments[index]) }
                    try? context.save()
                }
                Button("Add school, tuition or another commitment", systemImage: "plus") { isAdding = true }
            } footer: {
                Text("Anything that happens every week at a set time. Nothing else is planned over it. Swipe left to remove one.")
            }
        }
        .themedForm()
        .sheet(isPresented: $isAdding) { CommitmentEditor() }
    }
}

private struct CommitmentEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var category: TaskCategory = .lesson
    @State private var weekdays = Weekdays.schoolDays
    @State private var start = 450
    @State private var end = 810
    @State private var travel = 0

    private var isValid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && weekdays != 0 && end > start
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. School or Economics tuition", text: $title)
                    Picker("Type", selection: $category) {
                        Text("School or tuition").tag(TaskCategory.lesson)
                        Text("Other appointment").tag(TaskCategory.appointment)
                    }
                }
                Section("Days") { WeekdayPicker(mask: $weekdays) }
                Section {
                    TimeField(title: "Starts", minutes: $start)
                    TimeField(title: "Ends", minutes: $end)
                    DurationStepper(title: "Travel each way", minutes: $travel, range: 0...180, step: 5)
                } footer: {
                    if end <= start { Text("The end has to be after the start.").foregroundStyle(Theme.amber) }
                }
            }
            .themedForm()
            .navigationTitle("New commitment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        context.insert(Commitment(title: title, category: category, weekdays: weekdays,
                                                  start: start, end: end, travelMinutes: travel))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}

private struct SubjectsStep: View {
    @Bindable var profile: UserProfile
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var importing: Subject?

    var body: some View {
        Form {
            Section {
                Text("Each subject has the 30 days from its guide: Accounting from 1 January, Economics from 1 February and Business Studies from 3 March 2027. Then weekly past papers until the exam.")
                    .secondaryText()
            }
            ForEach(subjects.filter { !$0.isFinalRevision }) { subject in
                SubjectSetupSection(subject: subject) { importing = subject }
            }
        }
        .themedForm()
        .sheet(item: $importing) { SyllabusImportView(subject: $0) }
    }
}

private struct SubjectSetupSection: View {
    @Bindable var subject: Subject
    var onImport: () -> Void

    var body: some View {
        Section(subject.name) {
            Picker("Target grade", selection: $subject.targetGrade) {
                ForEach(["A", "B", "C", "S"], id: \.self) { Text($0).tag($0) }
            }
            RatingPicker(title: "How confident are you?", value: $subject.confidence, low: "Lost", high: "Very")
            NavigationLink("Understanding, recent marks, weak areas") { SubjectAssessmentView(subject: subject) }
            Button(subject.topics.isEmpty ? "Paste syllabus" : "\(subject.topics.count) topics added. Paste more",
                   systemImage: "doc.on.clipboard", action: onImport)
        }
    }
}

struct FitnessForm: View {
    @Bindable var profile: UserProfile

    var body: some View {
        Form {
            Section {
                Stepper("Target: \(profile.gymWeeklyTarget) sessions a week", value: $profile.gymWeeklyTarget, in: 1...6)
            } footer: {
                Text("Four to six is plenty. Keep rest days for recovery.")
            }
            Section("Usual training days") {
                WeekdayPicker(mask: $profile.gymWeekdays)
                if Weekdays.count(profile.gymWeekdays) == 7 {
                    Text("Leave at least one day for recovery.").foregroundStyle(Theme.amber)
                }
            }
            if profile.gymWeekdays != 0 {
                Section("Session") {
                    TimeField(title: "Usual start", minutes: $profile.gymStart)
                    DurationStepper(title: "Length", minutes: $profile.gymMinutes, range: 15...150)
                    Picker("Where", selection: $profile.workoutPlace) {
                        ForEach(["Gym", "Home", "Outdoors"], id: \.self) { Text($0).tag($0) }
                    }
                }
            }
            Section("Experience") {
                TextField("Gym experience, e.g. 6 months", text: $profile.gymExperience)
                TextField("Current routine", text: $profile.currentRoutine, axis: .vertical)
                TextField("Equipment you can use", text: $profile.equipment, axis: .vertical)
                TextField("Exercises you like", text: $profile.exercisePreferences, axis: .vertical)
                TextField("Recovery needs or injuries", text: $profile.recoveryNeeds, axis: .vertical)
            }
            Section("Goal") {
                TextField("E.g. get stronger, build a routine", text: $profile.fitnessGoal, axis: .vertical)
            }
        }
        .themedForm()
    }
}

struct BusinessForm: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Business.name) private var businesses: [Business]

    var body: some View {
        Form {
            ForEach(businesses) { business in
                BusinessSection(business: business) {
                    context.delete(business)
                    try? context.save()
                }
            }
            Section {
                Button("Add a business", systemImage: "plus") {
                    context.insert(Business(name: ""))
                    try? context.save()
                }
            } footer: {
                Text("Skip this if you are not running one yet.")
            }
        }
        .themedForm()
    }
}

private struct BusinessSection: View {
    @Bindable var business: Business
    var onDelete: () -> Void

    var body: some View {
        Section(business.name.isEmpty ? "New business" : business.name) {
            TextField("Name", text: $business.name)
            TextField("What you sell", text: $business.offer)
            Picker("Stage", selection: $business.stage) {
                ForEach(["Idea", "Starting", "First customers", "Growing"], id: \.self) { Text($0).tag($0) }
            }
            TextField("Main goal", text: $business.objective, axis: .vertical)
            TextField("Target for this month (optional)", text: $business.monthlyTarget)
            Stepper("Time each week: \(business.weeklyHours) h", value: $business.weeklyHours, in: 0...40)
            Button("Remove", role: .destructive, action: onDelete)
        }
    }
}

private struct FocusHabitsStep: View {
    @Bindable var profile: UserProfile

    var body: some View {
        Form {
            DailyTargetsSections(profile: profile)
            Section("What you want to develop") {
                TextField("Skills to learn", text: $profile.skillsWanted, axis: .vertical)
                TextField("Habits to build", text: $profile.habitsWanted, axis: .vertical)
                TextField("Personal goals", text: $profile.personalGoals, axis: .vertical)
                TextField("Areas to improve", text: $profile.improveAreas, axis: .vertical)
                TextField("Self-care routine", text: $profile.selfCareRoutine, axis: .vertical)
            }
            Section("Free time") {
                DurationStepper(title: "Allowance a day", minutes: $profile.entertainmentMinutes, range: 0...300, step: 15)
                TextField("What you enjoy, e.g. games, films", text: $profile.entertainmentPreferences)
            }
            Section("What gets in the way?") {
                TextField("Main distractions, e.g. TikTok", text: $profile.distractions, axis: .vertical)
                TextField("What you find hardest", text: $profile.challenges, axis: .vertical)
            }
            HabitsSection()
        }
        .themedForm()
    }
}

struct DailyTargetsSections: View {
    @Bindable var profile: UserProfile

    var body: some View {
        Section {
            Stepper(value: $profile.waterTargetML, in: 1000...5000, step: 250) {
                HStack {
                    Text("Water")
                    Spacer()
                    Text(String(format: "%g L", Double(profile.waterTargetML) / 1000))
                        .foregroundStyle(Theme.secondary)
                }
            }
            DurationStepper(title: "Social media limit", minutes: $profile.screenTargetMinutes, range: 0...360)
        } header: {
            Text("Daily targets")
        } footer: {
            Text("How much water you need depends on your size, the heat and how active you are. Spread it over the day.")
        }
    }
}

struct HabitsSection: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Habit.order) private var habits: [Habit]
    @State private var newHabit = ""

    var body: some View {
        Section {
            ForEach(habits) { habit in
                Label(habit.title, systemImage: habit.icon)
            }
            .onDelete { offsets in
                for index in offsets { context.delete(habits[index]) }
                try? context.save()
            }
            HStack {
                TextField("Add a habit", text: $newHabit).onSubmit(add)
                Button("Add", action: add)
                    .disabled(newHabit.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Daily habits")
        } footer: {
            Text("Swipe left to remove one. Start with a few you can keep up.")
        }
    }

    private func add() {
        let title = newHabit.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        context.insert(Habit(title: title, icon: "checkmark", order: (habits.last?.order ?? 0) + 1))
        try? context.save()
        newHabit = ""
    }
}

private struct ReadyStep: View {
    @Bindable var profile: UserProfile

    var body: some View {
        Form {
            Section("Reminders") { ReminderToggle(profile: profile) }
            Section {
                Label("Day 1 is today. Plan the rest of it, or start with tomorrow.", systemImage: "flag.fill")
                Label("Each evening you check tomorrow's plan and approve it. Nothing is final until you do.",
                      systemImage: "checkmark.seal.fill")
                Label("Everything you enter stays on this iPhone.", systemImage: "lock.fill")
            }
        }
        .themedForm()
    }
}

struct ReminderToggle: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile
    @State private var wasDenied = false

    var body: some View {
        Toggle("Send me reminders", isOn: Binding(
            get: { profile.remindersOn },
            set: { isOn in
                if isOn {
                    Task {
                        let allowed = await Reminders.requestPermission()
                        profile.remindersOn = allowed
                        wasDenied = !allowed
                        Reminders.rebuild(in: context)
                    }
                } else {
                    profile.remindersOn = false
                    Reminders.rebuild(in: context)
                }
            }))
        if wasDenied {
            Text("Notifications are off for this app. Turn them on in Settings > Notifications.")
                .font(.footnote).foregroundStyle(Theme.amber)
        }
        if profile.remindersOn {
            TimeField(title: "Plan tomorrow at", minutes: $profile.planningReminder)
            Toggle("Water reminders", isOn: $profile.waterReminders)
        }
    }
}
