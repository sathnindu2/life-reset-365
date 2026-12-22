import LifeResetCore
import SwiftData
import SwiftUI

enum DashboardCard: String, CaseIterable, Identifiable {
    case academic, hours, readiness, goals, business, fitness, personal, habits, deadlines
    var id: String { rawValue }

    var label: String {
        switch self {
        case .academic: return "Academic progress"
        case .hours: return "5,000-hour countdown"
        case .readiness: return "District Rank readiness"
        case .goals: return "Long-term goals"
        case .business: return "Business"
        case .fitness: return "Fitness"
        case .personal: return "Personal development"
        case .habits: return "Daily habits"
        case .deadlines: return "Deadlines"
        }
    }

    static let orderKey = "dashboard.order"
    static let hiddenKey = "dashboard.hidden"

    static func ordered(_ stored: String) -> [DashboardCard] {
        var list = stored.split(separator: ",").compactMap { DashboardCard(rawValue: String($0)) }
        for card in allCases where !list.contains(card) { list.append(card) }
        return list
    }
}

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Binding var tab: AppTab
    @Query private var profiles: [UserProfile]
    @Query(sort: \PlanTask.start) private var allTasks: [PlanTask]
    @Query private var transactions: [XPTransaction]
    @Query(sort: \ScoreSnapshot.day) private var scores: [ScoreSnapshot]
    @Query private var sessions: [FocusSession]
    @AppStorage(DashboardCard.orderKey) private var order = ""
    @AppStorage(DashboardCard.hiddenKey) private var hidden = ""
    @State private var sheet: HomeSheet?
    @State private var focusing: PlanTask?
    @State private var isResuming = false

    private enum HomeSheet: Identifiable {
        case plan(PlanTarget), review, customise
        var id: String {
            switch self {
            case .plan(let target): return "plan-\(target.id)"
            case .review: return "review"
            case .customise: return "customise"
            }
        }
    }

    private var today: Date { Date.now.startOfDay }
    private var todayTasks: [PlanTask] {
        allTasks.filter { $0.day == today && $0.isTrackable && $0.status != .moved && $0.status != .cancelled }
    }
    private var tomorrowPlanned: Bool { allTasks.contains { $0.day == today.adding(days: 1) && $0.status != .moved } }
    private var isEvening: Bool { Date.now.minutesIntoDay >= (profiles.first?.planningReminder ?? 1200) - 60 }
    private var visibleCards: [DashboardCard] {
        let off = Set(hidden.split(separator: ",").map(String.init))
        return DashboardCard.ordered(order).filter { !off.contains($0.rawValue) }
    }

    var body: some View {
        NavigationStack {
            Page {
                if let profile = profiles.first {
                    header(profile)
                    if ActiveFocus.load() != nil { runningCard }
                    if isEvening { eveningCard }
                    todayCard
                    DailyOverview(profile: profile)
                    ForEach(visibleCards) { card in
                        DashboardCardView(card: card, profile: profile, tab: $tab)
                    }
                    Button("Customise dashboard", systemImage: "slider.horizontal.3") { sheet = .customise }
                        .font(.footnote)
                        .padding(.top, 4)
                }
            }
            .navigationTitle(greeting)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink { SearchView() } label: { Label("Search", systemImage: "magnifyingglass") }
                    NavigationLink { AssistantView() } label: { Label("Assistant", systemImage: "sparkles") }
                }
            }
            .onAppear { Insights.recordTodayScore(in: context) }
            .sheet(item: $sheet) { item in
                switch item {
                case .plan(let target): PlanFlowView(target: target)
                case .review: ReviewView()
                case .customise: CustomiseDashboard()
                }
            }
            .fullScreenCover(item: $focusing) { task in
                FocusView(title: task.title, category: task.category, subject: task.subjectName,
                          linkedID: task.linkedID, taskID: task.uid, suggestedMinutes: task.minutes)
            }
            .fullScreenCover(isPresented: $isResuming) { FocusView(title: "Focus", category: .study) }
        }
    }

    private var greeting: String {
        let part: String
        switch Date.now.minutesIntoDay {
        case ..<720: part = "Good morning"
        case ..<1020: part = "Good afternoon"
        default: part = "Good evening"
        }
        let name = profiles.first?.name.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? part : "\(part), \(name)"
    }

    // MARK: Cards

    private func header(_ profile: UserProfile) -> some View {
        let xp = XP.total(transactions)
        let level = Levels.info(xp: xp)
        let score = scores.last { $0.day == today }?.value
        let todayXP = XP.total(transactions, since: today)
        let streak = Insights.studyStreak(in: context)
        return Card {
            Text(Date.now.formatted(date: .complete, time: .omitted)).secondaryText()
            HStack(spacing: 18) {
                NavigationLink { ProgressTab() } label: {
                    Ring(value: score.map { Double($0) / 100 }, label: score.map { "\($0)" } ?? "–", size: 88)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(score.map { "Life Score \($0). Open character and Life Score" } ?? "Open character and Life Score")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Day \(profile.dayNumber) of \(profile.challengeDays)").font(.title3.weight(.semibold))
                    if let days = profile.daysToExam {
                        Text(days >= 0 ? "\(days) days to the A/L exam" : "Exam date passed").secondaryText()
                    }
                    Text("\(level.title), \(xp) XP").font(.subheadline)
                    Bar(value: level.progress(xp: xp), color: Theme.blue)
                }
            }
            HStack {
                Label("+\(todayXP) XP today", systemImage: "bolt.fill")
                Spacer()
                Label(streak == 1 ? "1-day study streak" : "\(streak)-day study streak", systemImage: "flame.fill")
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
        }
    }

    private var runningCard: some View {
        Card {
            HStack {
                Label(ActiveFocus.load()?.title ?? "Focus session", systemImage: "timer").font(.headline).lineLimit(2)
                Spacer()
                Button("Open timer") { isResuming = true }.buttonStyle(.borderedProminent)
            }
        }
    }

    private var eveningCard: some View {
        Card("Wrap up the day") {
            Button { sheet = .review } label: { Label("Evening review", systemImage: "moon.stars.fill") }
            Button { sheet = .plan(PlanTarget(day: today.adding(days: 1))) } label: {
                Label(tomorrowPlanned ? "Tomorrow is planned. Change it" : "Plan tomorrow", systemImage: "wand.and.stars")
            }
        }
    }

    @ViewBuilder private var todayCard: some View {
        let tasks = todayTasks
        let now = Date.now.minutesIntoDay
        if tasks.isEmpty {
            Card("Today") {
                Text("No plan yet.").secondaryText()
                PrimaryButton("Plan the rest of today", icon: "wand.and.stars") { sheet = .plan(PlanTarget(day: today)) }
            }
        } else {
            let done = tasks.filter { $0.status == .done }.count
            let next = tasks.first { $0.status == .planned && $0.end > now }
            Card("Today") {
                HStack {
                    Bar(value: Double(done) / Double(tasks.count), color: Theme.green)
                    Text(Insights.percent(Double(done) / Double(tasks.count))).font(.footnote).monospacedDigit()
                }
                Text("\(done) of \(tasks.count) done").secondaryText()
                if let next {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(next.start <= now ? "Now" : "Next, at \(DayTime.text(next.start))").secondaryText()
                            Text(next.title).font(.headline)
                        }
                        Spacer()
                        if next.category.isDemanding, !next.isFixed {
                            Button("Focus") { focusing = next }.buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    Text("Nothing else is planned. Rest.").secondaryText()
                }
                Button("Open planner") { tab = .planner }
            }
        }
    }
}

// MARK: - Daily overview

private struct DailyOverview: View {
    @Environment(\.modelContext) private var context
    var profile: UserProfile
    @Query private var sessions: [FocusSession]
    @Query private var water: [HydrationEntry]
    @Query private var fun: [EntertainmentSession]
    @Query private var workouts: [Workout]

    var body: some View {
        let today = Date.now.startOfDay
        let study = sessions.filter { $0.category.isAcademic && $0.start >= today }.reduce(0) { $0 + $1.minutes }
        let ml = water.filter { $0.date >= today }.reduce(0) { $0 + $1.ml }
        let funMinutes = fun.filter { $0.start >= today }.reduce(0) { $0 + $1.minutes }
        let weekStart = today.startOfWeek
        let gymWeek = Set(workouts.filter { $0.date >= weekStart }.map { $0.date.startOfDay }).count
        let gymToday = workouts.contains { $0.date >= today }
        Card {
            Grid(horizontalSpacing: 12, verticalSpacing: 14) {
                GridRow {
                    tile("Study today", "\(DayTime.duration(study)) of \(DayTime.duration(profile.studyMinutesTarget))",
                         Double(study) / Double(max(profile.studyMinutesTarget, 1)), Theme.purple)
                    tile("Gym this week", "\(gymWeek) of \(profile.gymWeeklyTarget)\(gymToday ? ", done today" : "")",
                         Double(gymWeek) / Double(max(profile.gymWeeklyTarget, 1)), Theme.green)
                }
                GridRow {
                    tile("Water", String(format: "%g of %g L", Double(ml) / 1000, Double(profile.waterTargetML) / 1000),
                         Double(ml) / Double(max(profile.waterTargetML, 1)), Theme.blue)
                    tile("Free time left", DayTime.duration(max(0, profile.entertainmentMinutes - funMinutes)),
                         Double(funMinutes) / Double(max(profile.entertainmentMinutes, 1)), Theme.color(.leisure))
                }
            }
        }
    }

    private func tile(_ title: String, _ value: String, _ share: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(Theme.secondary)
            Text(value).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
            Bar(value: share, color: color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Progress cards

private struct DashboardCardView: View {
    @Environment(\.modelContext) private var context
    var card: DashboardCard
    var profile: UserProfile
    @Binding var tab: AppTab
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Card {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { expanded.toggle() }
            } label: {
                HStack {
                    Text(card.label).font(.headline)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .foregroundStyle(Theme.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(expanded ? "Collapses the card" : "Shows more detail")
            content
        }
    }

    @ViewBuilder private var content: some View {
        switch card {
        case .academic: AcademicCard(profile: profile, expanded: expanded, tab: $tab)
        case .hours: HoursCard(expanded: expanded)
        case .readiness: ReadinessCard(expanded: expanded)
        case .goals: GoalsCard(expanded: expanded, tab: $tab)
        case .business: BusinessCard(expanded: expanded, tab: $tab)
        case .fitness: FitnessCard(profile: profile, expanded: expanded)
        case .personal: PersonalCard(expanded: expanded)
        case .habits: HabitsCard(expanded: expanded)
        case .deadlines: DeadlinesCard(expanded: expanded)
        }
    }
}

private struct AcademicCard: View {
    var profile: UserProfile
    var expanded: Bool
    @Binding var tab: AppTab
    @Query(sort: \Subject.order) private var subjects: [Subject]

    var body: some View {
        let shown = subjects.filter { !$0.isFinalRevision }
        ForEach(expanded ? shown : Array(shown.prefix(3))) { subject in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(subject.name).font(.subheadline)
                    Spacer()
                    Text(subject.completion.map(Insights.percent) ?? "No syllabus yet").secondaryText()
                }
                if let pace = Insights.pace(for: subject, profile: profile) {
                    Bar(value: pace.actual, color: Theme.color(pace.status), marker: pace.expected)
                    if expanded {
                        Text("\(pace.status.label). \(subject.remainingTopics.count) topics left, \(String(format: "%.1f", pace.topicsPerWeekNeeded)) a week needed.")
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
            }
        }
        if expanded { Button("Open Academics") { tab = .academics } }
    }
}

private struct HoursCard: View {
    @Environment(\.modelContext) private var context
    var expanded: Bool
    @Query private var sessions: [FocusSession]

    var body: some View {
        let report = Insights.hourReport(in: context)
        VStack(alignment: .leading, spacing: 8) {
            Bar(value: report.progress, color: Theme.purple)
            Text("\(Int(report.remainingHours.rounded()).formatted()) hours left of \(report.goalHours.formatted())").font(.subheadline)
            if let active = Program.activeSubject(in: context) {
                Text("\(active.name)\(Program.currentLesson(active).map { ": \($0.title)" } ?? "")").secondaryText().lineLimit(2)
            }
            if let perDay = report.requiredPerDay {
                Text("\(String(format: "%.1f", perDay)) h a day needed: \(report.level.label.lowercased())")
                    .font(.caption)
                    .foregroundStyle(report.level == .unrealistic || report.level == .veryHigh ? Theme.amber : Theme.secondary)
            }
            if expanded {
                if let maths = Program.subjects(in: context).first, let target = Program.targetDate(maths, in: context),
                   maths.completedAt == nil {
                    Text("\(maths.name) target: \(max(0, Program.daysFromStartOrToday(to: target, in: context))) days left").secondaryText()
                }
                NavigationLink("Open the programme dashboard") { ProgramDashboardView() }
            }
        }
    }
}

private struct ReadinessCard: View {
    @Environment(\.modelContext) private var context
    var expanded: Bool
    @Query private var papers: [PastPaper]

    var body: some View {
        let score = Readiness.score(Insights.readinessInput(in: context))
        VStack(alignment: .leading, spacing: 8) {
            if let score {
                HStack {
                    Text("\(score)").font(.title2.weight(.bold)).monospacedDigit()
                    Text("out of 100, from your own results").secondaryText()
                }
            } else {
                Text("Record past papers and mocks to see this.").secondaryText()
            }
            if expanded {
                Text("Based on your personal trends, not on verified district cut-offs.").font(.caption).foregroundStyle(Theme.secondary)
                NavigationLink("Open readiness") { ReadinessView() }
            }
        }
    }
}

private struct GoalsCard: View {
    var expanded: Bool
    @Binding var tab: AppTab
    @Query(sort: \LongTermGoal.targetDate) private var goals: [LongTermGoal]

    var body: some View {
        let active = goals.filter { $0.status == .active }
        if active.isEmpty {
            Text("No active goals.").secondaryText()
        }
        ForEach(expanded ? active : Array(active.prefix(2))) { goal in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(goal.title).font(.subheadline).lineLimit(2)
                    Spacer()
                    if goal.isBehind { Text("Behind").font(.caption).foregroundStyle(Theme.amber) }
                }
                Bar(value: goal.progress, color: Theme.blue, marker: goal.expectedProgress)
            }
        }
        if expanded { Button("Open Goals") { tab = .goals } }
    }
}

private struct BusinessCard: View {
    var expanded: Bool
    @Binding var tab: AppTab
    @Query private var activities: [BusinessActivity]
    @Query private var revenue: [RevenueEntry]

    var body: some View {
        let open = activities.filter { !$0.isDone }
        let weekAgo = Date.now.startOfDay.adding(days: -6)
        let doneWeek = activities.filter { ($0.doneAt ?? .distantPast) >= weekAgo }.count
        let due = open.filter { ($0.due ?? .distantFuture) < Date.now.startOfDay.adding(days: 1) }
        Text("\(open.count) open activities, \(due.count) due today, \(doneWeek) done this week").secondaryText()
        if expanded {
            ForEach(due.prefix(5)) { item in Label(item.title, systemImage: item.kind.icon).font(.subheadline) }
            let month = revenue.filter { $0.date >= Date.now.startOfMonth }
            if !month.isEmpty {
                Text("Revenue this month: \(month.reduce(0) { $0 + $1.amount }.formatted(.number.precision(.fractionLength(0))))")
                    .font(.subheadline)
            }
            Button("Open Business") { tab = .business }
        }
    }
}

private struct FitnessCard: View {
    @Environment(\.modelContext) private var context
    var profile: UserProfile
    var expanded: Bool
    @Query private var workouts: [Workout]

    var body: some View {
        let count = Insights.workouts(inWeekOf: .now, in: context)
        HStack(spacing: 6) {
            ForEach(0..<max(profile.gymWeeklyTarget, 1), id: \.self) { index in
                Capsule().fill(index < count ? Theme.green : Theme.raised).frame(height: 10)
            }
        }
        Text("\(count) of \(profile.gymWeeklyTarget) sessions this week").secondaryText()
        if expanded {
            let last = workouts.sorted { $0.date > $1.date }.first
            if let last {
                Text("Last: \(last.title), \(last.date.formatted(.dateTime.weekday().day().month()))").font(.subheadline)
            }
            NavigationLink("Open fitness") { FitnessView() }
        }
    }
}

private struct PersonalCard: View {
    var expanded: Bool
    @Query private var skills: [Skill]
    @Query private var journal: [JournalEntry]

    var body: some View {
        if skills.isEmpty {
            Text("No skills being learned yet.").secondaryText()
        }
        ForEach(expanded ? skills : Array(skills.prefix(2))) { skill in
            VStack(alignment: .leading, spacing: 4) {
                Text(skill.name).font(.subheadline)
                Bar(value: skill.progress, color: Theme.color(.personal))
            }
        }
        if expanded {
            Text("\(journal.filter { $0.date >= Date.now.startOfDay.adding(days: -6) }.count) journal entries this week").secondaryText()
            NavigationLink("Open skills") { SkillsView() }
        }
    }
}

private struct HabitsCard: View {
    @Environment(\.modelContext) private var context
    var expanded: Bool
    @Query(sort: \Habit.order) private var habits: [Habit]

    var body: some View {
        let today = Date.now.startOfDay
        let daily = habits.filter { $0.frequency == .daily }
        let done = daily.filter { $0.isDone(on: today) }.count
        Text(daily.isEmpty ? "No daily habits." : "\(done) of \(daily.count) done today").secondaryText()
        if expanded {
            ForEach(habits) { habit in
                Button {
                    TaskActions.toggle(habit, on: today, in: context)
                } label: {
                    HStack {
                        Label(habit.title, systemImage: habit.icon)
                        Spacer()
                        Image(systemName: habit.isDone(on: today) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(habit.isDone(on: today) ? Theme.green : Theme.secondary)
                    }
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct DeadlinesCard: View {
    var expanded: Bool
    @Query(sort: \Project.deadline) private var projects: [Project]

    var body: some View {
        let open = projects.filter { !$0.isDone }
        if open.isEmpty { Text("No open projects.").secondaryText() }
        ForEach(expanded ? open : Array(open.prefix(2))) { project in
            NavigationLink { ProjectDetail(project: project) } label: { ProjectRow(project: project) }
                .buttonStyle(.plain)
        }
        if expanded { NavigationLink("All projects") { ProjectsView() } }
    }
}

// MARK: - Customise

private struct CustomiseDashboard: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DashboardCard.orderKey) private var order = ""
    @AppStorage(DashboardCard.hiddenKey) private var hidden = ""
    @State private var cards: [DashboardCard] = []
    @State private var off: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(cards) { card in
                        Toggle(card.label, isOn: Binding(
                            get: { !off.contains(card.rawValue) },
                            set: { isOn in
                                if isOn { off.remove(card.rawValue) } else { off.insert(card.rawValue) }
                            }))
                    }
                    .onMove { cards.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text("Drag to reorder. Turned-off cards are hidden from Home.")
                }
            }
            .themedForm()
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        order = cards.map { $0.rawValue }.joined(separator: ",")
                        hidden = off.sorted().joined(separator: ",")
                        dismiss()
                    }
                }
            }
            .onAppear {
                cards = DashboardCard.ordered(order)
                off = Set(hidden.split(separator: ",").map(String.init))
            }
        }
    }
}
