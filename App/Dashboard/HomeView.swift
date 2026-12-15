import LifeResetCore
import SwiftData
import SwiftUI

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Binding var tab: AppTab
    @Query private var profiles: [UserProfile]
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @Query(sort: \PlanTask.start) private var allTasks: [PlanTask]
    @Query(sort: \Project.deadline) private var projects: [Project]
    @Query private var transactions: [XPTransaction]
    @Query(sort: \ScoreSnapshot.day) private var scores: [ScoreSnapshot]
    @State private var sheet: HomeSheet?
    @State private var focusing: PlanTask?
    @State private var isResuming = false

    private enum HomeSheet: Identifiable {
        case plan(PlanTarget), review
        var id: String {
            switch self {
            case .plan(let target): return "plan-\(target.id)"
            case .review: return "review"
            }
        }
    }

    private var today: Date { Date.now.startOfDay }
    private var todayTasks: [PlanTask] { allTasks.filter { $0.day == today && $0.isTrackable && $0.status != .moved } }
    private var tomorrowPlanned: Bool { allTasks.contains { $0.day == today.adding(days: 1) && $0.status != .moved } }
    private var isEvening: Bool { Date.now.minutesIntoDay >= (profiles.first?.planningReminder ?? 1200) - 60 }

    var body: some View {
        NavigationStack {
            Page {
                if let profile = profiles.first {
                    header(profile)
                    if let running = ActiveFocus.load() { runningCard(running) }
                    if isEvening { eveningCard }
                    todayCard
                    academicCard(profile)
                    deadlinesCard
                    TrackingCards(profile: profile)
                }
            }
            .navigationTitle(greeting)
            .onAppear { Insights.recordTodayScore(in: context) }
            .sheet(item: $sheet) { item in
                switch item {
                case .plan(let target): PlanFlowView(target: target)
                case .review: ReviewView()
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
        return Card {
            HStack(spacing: 18) {
                Ring(value: score.map { Double($0) / 100 }, label: score.map { "\($0)" } ?? "–", size: 88)
                    .accessibilityLabel(score.map { "Life Score \($0)" } ?? "Life Score not available yet")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Day \(profile.dayNumber) of \(profile.challengeDays)").font(.title3.weight(.semibold))
                    Text("\(profile.daysLeft) days left").secondaryText()
                    Text("\(level.title), \(xp) XP").font(.subheadline)
                    Bar(value: level.progress(xp: xp), color: Theme.blue)
                }
            }
            if score == nil {
                Text("Your Life Score appears once there is something to measure, such as a finished task or a logged night.")
                    .secondaryText()
            }
        }
    }

    private func runningCard(_ focus: ActiveFocus) -> some View {
        Card {
            HStack {
                Label(focus.title, systemImage: "timer").font(.headline).lineLimit(2)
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
                Bar(value: Double(done) / Double(tasks.count), color: Theme.green)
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
                Button("Open schedule") { tab = .schedule }
            }
        }
    }

    private func academicCard(_ profile: UserProfile) -> some View {
        Card("A/L syllabus") {
            ForEach(subjects) { subject in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(subject.name).font(.subheadline)
                        Spacer()
                        Text(subject.completion.map(Insights.percent) ?? "Not added").secondaryText()
                    }
                    if let pace = Insights.pace(for: subject, profile: profile) {
                        Bar(value: pace.actual, color: Theme.color(pace.status), marker: pace.expected)
                    }
                }
            }
            Button("Open study") { tab = .study }
        }
    }

    @ViewBuilder private var deadlinesCard: some View {
        let open = projects.filter { !$0.isDone }.prefix(3)
        if !open.isEmpty {
            Card("Deadlines") {
                ForEach(open) { project in
                    NavigationLink { ProjectDetail(project: project) } label: { ProjectRow(project: project) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}
