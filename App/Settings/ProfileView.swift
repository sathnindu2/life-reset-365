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
                        NavigationLink { ProgressTab() } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(profile.name.isEmpty ? "Your profile" : profile.name).font(.title2.weight(.semibold))
                                Text("Day \(profile.dayNumber) of \(profile.challengeDays) · Character, XP and Life Score").secondaryText()
                            }
                        }
                    }
                    .listRowBackground(Theme.card)

                    Section("Your setup") {
                        NavigationLink { ChallengeSettings(profile: profile) } label: {
                            Label("Challenge, exam and ambitions", systemImage: "flag.checkered")
                        }
                        NavigationLink { DayStep(profile: profile).navigationTitle("Day and study") } label: {
                            Label("Day and study", systemImage: "clock")
                        }
                        NavigationLink { CommitmentsForm().navigationTitle("Commitments") } label: {
                            Label("School, tuition and commitments", systemImage: "calendar")
                        }
                        NavigationLink { TargetsView(profile: profile) } label: {
                            Label("Water, social media and free-time targets", systemImage: "target")
                        }
                        NavigationLink { ProjectsView() } label: { Label("Projects", systemImage: "folder") }
                    }
                    .listRowBackground(Theme.card)

                    Section("Progress") {
                        NavigationLink { AchievementsView() } label: { Label("Achievements", systemImage: "trophy") }
                        NavigationLink { RewardsView() } label: { Label("Reward shop", systemImage: "gift") }
                        NavigationLink { ReviewsView() } label: { Label("Weekly and monthly reviews", systemImage: "calendar.badge.checkmark") }
                        NavigationLink { AssistantView() } label: { Label("Assistant", systemImage: "sparkles") }
                        NavigationLink { SearchView() } label: { Label("Search", systemImage: "magnifyingglass") }
                    }
                    .listRowBackground(Theme.card)

                    Section("App") {
                        NavigationLink { ReminderSettings(profile: profile) } label: { Label("Reminders", systemImage: "bell") }
                        NavigationLink { XPSettings() } label: { Label("XP rewards", systemImage: "bolt") }
                        NavigationLink { SoundSettingsView() } label: { Label("Sound and haptics", systemImage: "speaker.wave.2") }
                        NavigationLink { AppearanceSettings() } label: { Label("Appearance", systemImage: "paintpalette") }
                        NavigationLink { CalendarSettings() } label: { Label("Apple Calendar", systemImage: "calendar.badge.plus") }
                        NavigationLink { DataManagementView() } label: {
                            Label("Backup, export and reset", systemImage: "externaldrive")
                        }
                        NavigationLink { AboutView() } label: { Label("What works and what doesn't", systemImage: "info.circle") }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedForm()
            .navigationTitle("Profile")
        }
    }
}

private struct ReminderSettings: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile
    @State private var alerts = ProjectAlerts.enabled

    var body: some View {
        Form {
            Section { ReminderToggle(profile: profile) }
            if profile.remindersOn {
                Section("Project deadlines") {
                    ForEach(ProjectAlerts.all, id: \.self) { offset in
                        Toggle(ProjectAlerts.label(offset), isOn: Binding(
                            get: { alerts.contains(offset) },
                            set: { isOn in
                                ProjectAlerts.set(offset, on: isOn)
                                alerts = ProjectAlerts.enabled
                            }))
                    }
                }
                Section {
                    Toggle("Weekly and monthly review", isOn: $profile.reviewReminders)
                } footer: {
                    Text("Habit reminders are set on each habit in Lifestyle > Manage habits.")
                }
            }
        }
        .themedForm()
        .navigationTitle("Reminders")
        .onDisappear {
            try? context.save()
            Reminders.rebuild(in: context)
        }
    }
}

private struct AboutView: View {
    var body: some View {
        List {
            Section("Works on this iPhone") {
                Text("Planning, study tracking, timers, goals, business, fitness, habits, reviews, XP, backup and reminders. All data stays on the phone.")
            }
            Section("Not available, and why") {
                Label("Automatic Screen Time tracking needs Apple's Family Controls permission, which only App Store apps get. Logging is manual.", systemImage: "iphone.slash")
                Label("The online AI assistant needs a small server to keep an API key secret. The built-in assistant answers offline from your data.", systemImage: "network.slash")
                Label("Apple Health isn't connected yet. Apple Calendar is optional: turn it on in Profile > Apple Calendar.", systemImage: "heart.text.square")
                Label("District Rank readiness is a trend from your own results. District cut-offs aren't in the app, and no score guarantees a rank.", systemImage: "chart.line.uptrend.xyaxis")
            }
            Section("Syllabus") {
                Text("The app has no built-in syllabus content. Paste it from the official document, so what you track is what you'll be examined on.")
            }
        }
        .themedForm()
        .navigationTitle("About")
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
            Section {
                TextField("Academic ambition", text: $profile.ambition)
                DatePicker("Plan and hour count start", selection: Binding(
                    get: { profile.studyStartDate ?? Program.defaultStart },
                    set: { profile.studyStartDate = $0.startOfDay }), displayedComponents: .date)
                NavigationLink("Hour budget: \(Int(Program.budgetHours(in: context)).formatted()) h") { BudgetEditor() }
                NavigationLink("Move plan dates or reset plan progress") { PlanDatesView() }
                Stepper("Strength training: \(profile.gymWeeklyTarget) a week", value: $profile.gymWeeklyTarget, in: 1...6)
                WeekdayPicker(mask: $profile.gymWeekdays)
                DurationStepper(title: "Free time a day", minutes: $profile.entertainmentMinutes, range: 0...300, step: 15)
            } header: {
                Text("Ambitions")
            } footer: {
                Text("The syllabus is planned to finish six months before the exam, leaving time for papers and mocks.")
            }
        }
        .themedForm()
        .navigationTitle("Challenge and ambitions")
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
                ForEach(XPReason.allCases.filter { $0 != .dailyHabits }, id: \.self) { reason in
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
