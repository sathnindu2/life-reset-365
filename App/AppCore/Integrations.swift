import EventKit
import LifeResetCore
import SwiftData
import SwiftUI

// MARK: - Apple Calendar

/// Reads calendar events so plans avoid them, and adds a day's plan only when asked.
/// Existing events are never changed or deleted.
@MainActor
enum CalendarService {
    static let store = EKEventStore()
    static let readKey = "calendar.read"

    static var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static var readsEvents: Bool { hasAccess && UserDefaults.standard.bool(forKey: readKey) }

    static func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    /// Timed events on the day, as fixed blocks. All-day events are left out.
    static func fixedBlocks(on day: Date) -> [FixedBlock] {
        guard readsEvents else { return [] }
        let start = day.startOfDay
        let predicate = store.predicateForEvents(withStart: start, end: start.adding(days: 1), calendars: nil)
        return store.events(matching: predicate).filter { !$0.isAllDay }.compactMap { event in
            let from = max(0, Int(event.startDate.timeIntervalSince(start) / 60))
            let to = min(DayTime.day + 360, Int(event.endDate.timeIntervalSince(start) / 60))
            guard to > from else { return nil }
            return FixedBlock(title: event.title ?? "Calendar event", category: .appointment, start: from, end: to)
        }
    }

    /// Adds the day's trackable blocks to the default calendar. Returns how many were added.
    static func add(_ tasks: [PlanTask]) throws -> Int {
        guard hasAccess, let calendar = store.defaultCalendarForNewEvents else { return 0 }
        var added = 0
        for task in tasks where task.isTrackable && !task.isFixed && task.status == .planned {
            let event = EKEvent(eventStore: store)
            event.title = task.title
            event.startDate = task.startDate()
            event.endDate = task.endDate()
            event.notes = "From Life Reset 365"
            event.calendar = calendar
            try store.save(event, span: .thisEvent, commit: false)
            added += 1
        }
        try store.commit()
        return added
    }
}

struct CalendarSettings: View {
    @AppStorage(CalendarService.readKey) private var reads = false
    @State private var denied = false

    var body: some View {
        Form {
            Section {
                Toggle("Plan around my calendar events", isOn: Binding(
                    get: { reads && CalendarService.hasAccess },
                    set: { isOn in
                        guard isOn else { reads = false; return }
                        Task {
                            let allowed = await CalendarService.requestAccess()
                            reads = allowed
                            denied = !allowed
                        }
                    }))
                if denied {
                    Text("Calendar access is off. Turn it on in Settings > Privacy & Security > Calendars.")
                        .font(.footnote).foregroundStyle(Theme.amber)
                }
            } footer: {
                Text("Timed events become fixed blocks in your plans. All-day events are ignored. Your events are never changed or deleted. In the Planner you can also add an approved day to your calendar.")
            }
        }
        .themedForm()
        .navigationTitle("Apple Calendar")
    }
}

// MARK: - Weekly challenges

struct WeeklyChallenge: Identifiable {
    var id: String
    var title: String
    var progress: Int
    var target: Int
    var isDone: Bool { progress >= target }
}

/// Three challenges a week: two steady ones and one that rotates. Progress comes from what you record.
@MainActor
enum WeeklyChallenges {
    static func current(in context: ModelContext) -> [WeeklyChallenge] {
        let profile = Records.profile(in: context)
        let start = Date.now.startOfWeek
        let end = start.adding(days: 7)
        let studyDays = Set(Insights.studySessions(in: context).filter { $0.start >= start && $0.minutes > 0 }
            .map { $0.start.startOfDay }).count
        var list = [
            WeeklyChallenge(id: "study-days", title: "Study on 5 days", progress: studyDays, target: 5),
            WeeklyChallenge(id: "gym", title: "Train \(profile.gymWeeklyTarget) times",
                            progress: Insights.workouts(inWeekOf: start, in: context), target: max(1, profile.gymWeeklyTarget))
        ]
        let week = Calendar.current.component(.weekOfYear, from: start)
        switch week % 4 {
        case 0:
            let papers = Records.all(PastPaper.self, in: context).filter { $0.date >= start && $0.date < end }.count
            list.append(WeeklyChallenge(id: "papers", title: "Sit 2 timed papers or mocks", progress: papers, target: 2))
        case 1:
            let nights = Records.all(SleepRecord.self, in: context)
                .filter { $0.day >= start && $0.minutes >= SleepGuidance.recommendedHours(age: profile.age).lowerBound * 60 }.count
            list.append(WeeklyChallenge(id: "sleep", title: "Sleep enough on 5 nights", progress: nights, target: 5))
        case 2:
            let revised = Records.all(SyllabusTopic.self, in: context).filter { ($0.lastRevised ?? .distantPast) >= start }.count
            list.append(WeeklyChallenge(id: "revision", title: "Revise 6 topics", progress: revised, target: 6))
        default:
            let calm = Records.all(ScreenTimeRecord.self, in: context)
                .filter { $0.day >= start && $0.minutes <= profile.screenTargetMinutes }.count
            list.append(WeeklyChallenge(id: "screen", title: "Stay under your social media limit on 5 days", progress: calm, target: 5))
        }
        return list
    }

    /// Bonus XP for each challenge completed this week. Paid once.
    static func award(in context: ModelContext) {
        let week = Date.now.startOfWeek.dayKey
        for challenge in current(in: context) where challenge.isDone {
            XP.award(.weeklyChallenge, key: "challenge-\(week)-\(challenge.id)", note: challenge.title, in: context)
        }
    }
}

struct WeeklyChallengesCard: View {
    @Environment(\.modelContext) private var context
    @Query private var transactions: [XPTransaction]

    var body: some View {
        let challenges = WeeklyChallenges.current(in: context)
        Card("This week's challenges") {
            ForEach(challenges) { challenge in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(challenge.title).font(.subheadline)
                        Spacer()
                        if challenge.isDone {
                            Label("+\(XP.amount(for: .weeklyChallenge)) XP", systemImage: "checkmark.seal.fill")
                                .font(.caption).foregroundStyle(Theme.green)
                        } else {
                            Text("\(challenge.progress)/\(challenge.target)").font(.caption).monospacedDigit().foregroundStyle(Theme.secondary)
                        }
                    }
                    Bar(value: Double(challenge.progress) / Double(challenge.target), color: challenge.isDone ? Theme.green : Theme.blue)
                }
            }
        }
    }
}

// MARK: - Appearance

enum AccentChoice: String, CaseIterable, Identifiable {
    case purple, blue, green, pink, amber
    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .purple: return Theme.purple
        case .blue: return Theme.blue
        case .green: return Theme.green
        case .pink: return Color(red: 0.95, green: 0.45, blue: 0.75)
        case .amber: return Theme.amber
        }
    }

    static let key = "theme.accent"
}

struct AppearanceSettings: View {
    @AppStorage(AccentChoice.key) private var accent = AccentChoice.purple.rawValue

    var body: some View {
        Form {
            Section {
                ForEach(AccentChoice.allCases) { choice in
                    Button {
                        accent = choice.rawValue
                    } label: {
                        HStack {
                            Circle().fill(choice.color).frame(width: 24, height: 24)
                            Text(choice.label).foregroundStyle(.primary)
                            Spacer()
                            if accent == choice.rawValue { Image(systemName: "checkmark").foregroundStyle(choice.color) }
                        }
                    }
                }
            } header: {
                Text("Accent colour")
            } footer: {
                Text("Used for buttons, switches and links. The app stays in dark mode.")
            }
        }
        .themedForm()
        .navigationTitle("Appearance")
    }
}
