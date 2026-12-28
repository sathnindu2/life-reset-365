import LifeResetCore
import SwiftData
import SwiftUI

enum DashboardCard: String, CaseIterable, Identifiable {
    case academic, hours, readiness, goals, business, fitness, personal, habits, deadlines
    var id: String { rawValue }

    var label: String {
        switch self {
        case .academic: return "Academic progress"
        case .hours: return "\(Int(CommercePlan.totalHourGoal).formatted())-hour countdown"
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
    @State private var isStartingFocus = false
    @Query private var goals: [LongTermGoal]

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
                    hero(profile)
                    statTiles
                    onTrackBanner
                    quickActions
                    PlanTodayCard()
                    if ActiveFocus.load() != nil { runningCard }
                    if isEvening { eveningCard }
                    todayCard
                    CareCard(profile: profile)
                    UpkeepCard()
                    weeklyProgress
                    goalRing
                    DailyOverview(profile: profile)
                    ForEach(visibleCards) { card in
                        DashboardCardView(card: card, profile: profile, tab: $tab)
                    }
                    Button("Customise dashboard", systemImage: "slider.horizontal.3") { sheet = .customise }
                        .font(.footnote)
                        .padding(.top, 4)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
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
            .fullScreenCover(isPresented: $isStartingFocus) { StudyTimerStart() }
        }
    }

    private var greetingPart: String {
        switch Date.now.minutesIntoDay {
        case ..<720: return "Good morning"
        case ..<1020: return "Good afternoon"
        default: return "Good evening"
        }
    }

    // MARK: Header

    private func hero(_ profile: UserProfile) -> some View {
        let name = profile.name.trimmingCharacters(in: .whitespaces)
        return ZStack(alignment: .topLeading) {
            MountainArt()
                .frame(height: 230)
                .padding(.horizontal, -16)
                .opacity(0.9)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: "sparkle").font(.title2).foregroundStyle(Theme.accent)
                    Text("LIFE RESET 365").font(.headline.weight(.heavy)).tracking(1)
                    Spacer()
                    NavigationLink { SearchView() } label: { circleIcon("magnifyingglass") }
                        .accessibilityLabel("Search")
                    NavigationLink { AssistantView() } label: { circleIcon("sparkles") }
                        .accessibilityLabel("Assistant")
                }
                .padding(.top, 8)
                (Text("\(greetingPart)\(name.isEmpty ? "" : ",")\n")
                    + Text(name.isEmpty ? "" : name).foregroundStyle(Theme.lilac)
                    + Text(name.isEmpty ? "" : "! 👋"))
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 10)
                Text(heroLine(profile)).font(.subheadline).foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading)
    }

    private func heroLine(_ profile: UserProfile) -> String {
        var parts = [Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))]
        if let days = profile.daysToExam, days >= 0 { parts.append("\(days) days to the A/L exam") }
        return parts.joined(separator: " · ")
    }

    private func circleIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(Theme.card.opacity(0.85), in: Circle())
            .overlay(Circle().strokeBorder(Theme.stroke))
    }

    // MARK: Stat tiles

    private var statTiles: some View {
        let tasks = todayTasks
        let done = tasks.filter { $0.status == .done }.count
        let focus = sessions.filter { $0.start >= today }.reduce(0) { $0 + $1.minutes }
        let score = scores.last { $0.day == today }?.value
        let streak = Insights.studyStreak(in: context)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            StatTile(icon: "checkmark", tint: Theme.purple, title: "Tasks today",
                     value: tasks.isEmpty ? "0" : "\(done)/\(tasks.count)")
            StatTile(icon: "clock.fill", tint: Theme.blue, title: "Focus time", value: DayTime.duration(focus))
            NavigationLink { ProgressTab() } label: {
                StatTile(icon: "chart.bar.fill", tint: Theme.lilac, title: "Life Score", value: score.map { "\($0)%" } ?? "–")
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens your character, level and Life Score")
            StatTile(icon: "flame.fill", tint: Theme.amber, title: "Study streak", value: streak == 1 ? "1 day" : "\(streak) days")
        }
    }

    private var onTrackBanner: some View {
        let target = Program.targetMinutes(on: today, in: context)
        let studied = sessions.filter { $0.category.isAcademic && $0.start >= today }.reduce(0) { $0 + $1.minutes }
        let share = min(1, Double(studied) / Double(max(target, 1)))
        return GlowCard {
            HStack(spacing: 14) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.title2.weight(.semibold))
                    .frame(width: 48, height: 48)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 2) {
                    Text(studied == 0 ? "Today's target: \(DayTime.duration(target)) of study" : "You're \(Insights.percent(share)) through today's study")
                        .font(.headline)
                    Text(studied == 0 ? "Start with 20 minutes on yesterday's wrong questions." : "\(DayTime.duration(studied)) of \(DayTime.duration(target))")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
            }
        }
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick actions").font(.headline)
            HStack(spacing: 10) {
                QuickAction(icon: "plus", label: "Plan day") { sheet = .plan(PlanTarget(day: today)) }
                QuickAction(icon: "play.fill", label: "Start focus") { isStartingFocus = true }
                QuickAction(icon: "arrow.triangle.2.circlepath", label: "Habits") { tab = .lifestyle }
                QuickAction(icon: "scope", label: "Goals") { tab = .goals }
            }
        }
    }

    // MARK: Cards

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
        Card {
            HStack {
                Text("Today's tasks").font(.headline)
                Spacer()
                Button("View all") { tab = .planner }.font(.subheadline)
            }
            if tasks.isEmpty {
                Text("No plan yet.").secondaryText()
                PrimaryButton("Plan the rest of today", icon: "wand.and.stars") { sheet = .plan(PlanTarget(day: today)) }
            } else {
                ForEach(tasks.prefix(6)) { task in
                    HStack(spacing: 12) {
                        Button {
                            if task.status == .done { TaskActions.reopen(task, in: context) } else { TaskActions.complete(task, in: context) }
                        } label: {
                            Image(systemName: task.status == .done ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(task.status == .done ? Theme.purple : Theme.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(task.status == .done ? "Mark \(task.title) not done" : "Mark \(task.title) done")
                        VStack(alignment: .leading, spacing: 1) {
                            Text(task.title)
                                .strikethrough(task.status == .done, color: Theme.secondary)
                                .foregroundStyle(task.status == .done ? Theme.secondary : .primary)
                                .lineLimit(2)
                            Text(DayTime.text(task.start)).font(.caption).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        if task.status == .planned, task.category.isDemanding, !task.isFixed, task.end > now {
                            Button { focusing = task } label: {
                                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.lilac)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Focus on \(task.title)")
                        }
                    }
                }
                if tasks.count > 6 {
                    Text("\(tasks.count - 6) more in the planner").font(.caption).foregroundStyle(Theme.secondary)
                }
            }
        }
    }

    private var weeklyProgress: some View {
        let start = today.startOfWeek
        let days = (0..<7).map { start.adding(days: $0) }
        let values = days.map { day -> DayShare in
            let next = day.adding(days: 1)
            let studied = sessions.filter { $0.category.isAcademic && $0.start >= day && $0.start < next }.reduce(0) { $0 + $1.minutes }
            let target = Program.targetMinutes(on: day, in: context)
            return DayShare(day: day, share: min(1.2, Double(studied) / Double(max(target, 1))))
        }
        let best = values.max { $0.share < $1.share }
        return Card("Weekly progress") {
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(values) { item in
                    let day = item.day
                    let share = item.share
                    VStack(spacing: 6) {
                        if let best, best.day == day, share > 0 {
                            Text(Insights.percent(min(1, share))).font(.caption2.weight(.bold))
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(Theme.raised, in: Capsule())
                        }
                        RoundedRectangle(cornerRadius: 7)
                            .fill(day == today ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(LinearGradient(colors: [Theme.purple.opacity(0.9), Theme.deep.opacity(0.6)], startPoint: .top, endPoint: .bottom)))
                            .frame(height: max(6, 110 * share))
                            .opacity(share == 0 ? 0.35 : 1)
                        Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption2).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 160, alignment: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Study against each day's target this week")
            Text("Study against each day's target.").font(.caption).foregroundStyle(Theme.secondary)
        }
    }

    @ViewBuilder private var goalRing: some View {
        if let goal = goals.filter({ $0.status == .active }).sorted(by: { $0.priorityRaw > $1.priorityRaw }).first {
            Card {
                HStack {
                    Text("Your goals").font(.headline)
                    Spacer()
                    Button("View all") { tab = .goals }.font(.subheadline)
                }
                HStack(spacing: 18) {
                    Ring(value: goal.progress, label: Insights.percent(goal.progress), size: 104)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(goal.title).font(.headline).lineLimit(3)
                        Text("Due \(goal.targetDate.formatted(.dateTime.month(.wide).year()))").secondaryText()
                        Button { tab = .goals } label: {
                            Label("Keep going", systemImage: "arrow.right")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Theme.accent, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct DayShare: Identifiable {
    var day: Date
    var share: Double
    var id: Date { day }
}

struct StatTile: View {
    var icon: String
    var tint: Color
    var title: String
    var value: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .top, endPoint: .bottom), in: Circle())
                .shadow(color: tint.opacity(0.5), radius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(Theme.secondary)
                Text(value).font(.title3.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.stroke))
        .accessibilityElement(children: .combine)
    }
}

struct QuickAction: View {
    var icon: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(Theme.cardFill, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.lilac.opacity(0.3)))
                Text(label).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

/// Fin & Min twice a day, the derma stamp every 2 weeks and strength training on your set days.
private struct CareCard: View {
    @Environment(\.modelContext) private var context
    var profile: UserProfile
    @Query(sort: \Habit.order) private var habits: [Habit]
    @Query private var workouts: [Workout]

    var body: some View {
        let today = Date.now.startOfDay
        let care = habits.filter { $0.title.hasPrefix("Fin & Min") || $0.title == "Derma stamp" }
        let trainingDay = Weekdays.contains(profile.gymWeekdays, day: today)
        let trained = workouts.contains { $0.date >= today }
        if !care.isEmpty || profile.gymWeekdays != 0 {
            Card("Care and training") {
                ForEach(care) { habit in
                    let due = habit.isDue(on: today)
                    let done = habit.isDone(on: today)
                    Button {
                        if due || done { TaskActions.toggle(habit, on: today, in: context) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: habit.icon).foregroundStyle(Theme.lilac).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(habit.title)
                                Text(due ? [habit.reminder, habit.secondReminder].filter { $0 >= 0 }.map(DayTime.text).joined(separator: ", ")
                                     : habit.scheduleText)
                                    .font(.caption).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            if due || done {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(done ? Theme.green : Theme.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!due && !done)
                }
                if profile.gymWeekdays != 0 {
                    HStack(spacing: 12) {
                        Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(Theme.green).frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(trainingDay ? "Strength training today" : "Rest from training today")
                            Text("\(Weekdays.text(profile.gymWeekdays)) · \(Insights.workouts(inWeekOf: .now, in: context)) of \(profile.gymWeeklyTarget) this week")
                                .font(.caption).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        if trainingDay {
                            Image(systemName: trained ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(trained ? Theme.green : Theme.secondary)
                        }
                    }
                    if trainingDay && !trained {
                        NavigationLink("Log the workout") { FitnessView() }.font(.subheadline)
                    }
                }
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
                    let target = Program.targetMinutes(on: today, in: context)
                    tile("Study today", "\(DayTime.duration(study)) of \(DayTime.duration(target))",
                         Double(study) / Double(max(target, 1)), Theme.purple)
                    tile("Training this week", "\(gymWeek) of \(profile.gymWeeklyTarget)\(gymToday ? ", done today" : "")",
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
                    if !subject.lessons.isEmpty {
                        Text("\(subject.lessons.filter { $0.isSatisfied }.count) of \(subject.lessons.count) days done").secondaryText()
                    } else {
                        Text(subject.completion.map(Insights.percent) ?? "No syllabus yet").secondaryText()
                    }
                }
                if !subject.lessons.isEmpty {
                    Bar(value: Program.masteryShare(subject) ?? 0, color: Theme.purple)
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
                Text("\(active.name)\(Program.suggestedLesson(active, in: context).map { ": \($0.title)" } ?? "")").secondaryText().lineLimit(2)
            }
            if let perDay = report.requiredPerDay {
                Text("\(String(format: "%.1f", perDay)) h a day needed: \(report.level.label.lowercased())")
                    .font(.caption)
                    .foregroundStyle(report.level == .unrealistic || report.level == .veryHigh ? Theme.amber : Theme.secondary)
            }
            if expanded {
                if let active = Program.activeSubject(in: context), let target = Program.targetDate(active, in: context) {
                    Text("\(active.name) Day 30: \(target.formatted(date: .abbreviated, time: .omitted))").secondaryText()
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
        let daily = habits.filter { $0.frequency != .weekly && $0.isDue(on: today) }
        let done = daily.filter { $0.isDone(on: today) }.count
        Text(daily.isEmpty ? "No habits due today." : "\(done) of \(daily.count) done today").secondaryText()
        if expanded {
            ForEach(habits.filter { $0.isDue(on: today) || $0.isDone(on: today) }) { habit in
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
