import Charts
import LifeResetCore
import SwiftData
import SwiftUI

struct LifestyleView: View {
    @Query private var profiles: [UserProfile]

    var body: some View {
        NavigationStack {
            Page {
                if let profile = profiles.first {
                    EntertainmentCard(profile: profile)
                    GymWeekCard(profile: profile)
                    TrackingCards(profile: profile)
                    Card("More") {
                        link("Fitness and workouts", "figure.strengthtraining.traditional") { FitnessView() }
                        link("Water history", "drop.fill") { HydrationHistory() }
                        link("Sleep history", "bed.double.fill") { SleepHistory() }
                        link("Entertainment history", "gamecontroller.fill") { EntertainmentHistory() }
                        link("Social media and distractions", "iphone") { ScreenTimeHistory() }
                        link("Manage habits", "repeat") { HabitsManager() }
                        link("Skills", "hammer.fill") { SkillsView() }
                        link("Journal", "book.closed.fill") { JournalView() }
                    }
                }
            }
            .navigationTitle("Lifestyle")
        }
    }

    private func link<Destination: View>(_ title: String, _ icon: String,
                                         @ViewBuilder _ destination: @escaping () -> Destination) -> some View {
        NavigationLink { destination() } label: { Label(title, systemImage: icon).frame(minHeight: 32) }
    }
}

// MARK: - Gym

struct GymWeekCard: View {
    @Environment(\.modelContext) private var context
    var profile: UserProfile
    @Query private var workouts: [Workout]

    var body: some View {
        let start = Date.now.startOfWeek
        let days = (0..<7).map { start.adding(days: $0) }
        let done = Set(workouts.filter { $0.date >= start }.map { $0.date.startOfDay })
        let left = days.filter { $0 >= Date.now.startOfDay }.count
        Card("Strength training this week") {
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { day in
                    VStack(spacing: 4) {
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption2).foregroundStyle(Theme.secondary)
                        Circle()
                            .fill(done.contains(day) ? Theme.green : Weekdays.contains(profile.gymWeekdays, day: day) ? Theme.purple.opacity(0.35) : Theme.raised)
                            .frame(width: 26, height: 26)
                            .overlay {
                                if day == Date.now.startOfDay { Circle().stroke(Theme.lilac, lineWidth: 2) }
                            }
                            .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide)))\(Weekdays.contains(profile.gymWeekdays, day: day) ? ", training day" : "")\(done.contains(day) ? ", done" : "")")
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if profile.gymWeekdays != 0 {
                Text("Training days: \(Weekdays.text(profile.gymWeekdays))").font(.caption).foregroundStyle(Theme.lilac)
            }
            let count = done.count
            Text(count >= profile.gymWeeklyTarget
                 ? "\(count) of \(profile.gymWeeklyTarget) done. Target reached, so rest days are fine."
                 : "\(count) of \(profile.gymWeeklyTarget) done, \(left) days left this week.")
                .secondaryText()
            if count < profile.gymWeeklyTarget && profile.gymWeeklyTarget - count > left {
                Text("The target can't be reached this week. Don't cram sessions in; start again on Monday.")
                    .font(.caption).foregroundStyle(Theme.amber)
            }
        }
    }
}

// MARK: - Entertainment

/// A running entertainment timer, stored so it survives the app closing.
struct ActiveEntertainment: Codable {
    var start: Date
    var kindRaw: String

    private static let key = "activeEntertainment"

    static func load() -> ActiveEntertainment? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(ActiveEntertainment.self, from: $0) }
    }

    static func store(_ value: ActiveEntertainment?) {
        UserDefaults.standard.set(value.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}

struct EntertainmentCard: View {
    @Environment(\.modelContext) private var context
    var profile: UserProfile
    @Query private var sessions: [EntertainmentSession]
    @State private var running = ActiveEntertainment.load()
    @State private var kind: EntertainmentKind = .video
    @State private var isLogging = false

    var body: some View {
        let today = Date.now.startOfDay
        let used = sessions.filter { $0.start >= today }.reduce(0) { $0 + $1.minutes }
        Card("Free time") {
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                let live = running.map { max(0, Int(timeline.date.timeIntervalSince($0.start) / 60)) } ?? 0
                let total = used + live
                VStack(alignment: .leading, spacing: 8) {
                    Bar(value: Double(total) / Double(max(profile.entertainmentMinutes, 1)), color: Theme.color(.leisure))
                    Text(total <= profile.entertainmentMinutes
                         ? "\(DayTime.duration(profile.entertainmentMinutes - total)) of your \(DayTime.duration(profile.entertainmentMinutes)) left today"
                         : "\(DayTime.duration(total)) today, past your \(DayTime.duration(profile.entertainmentMinutes)) allowance")
                        .secondaryText()
                    if running != nil {
                        Text("Timer running: \(DayTime.duration(live))").font(.subheadline)
                    }
                }
            }
            HStack {
                if running == nil {
                    Picker("Kind", selection: $kind) {
                        ForEach(EntertainmentKind.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    Spacer()
                    Button("Start", systemImage: "play.fill") {
                        let value = ActiveEntertainment(start: .now, kindRaw: kind.rawValue)
                        ActiveEntertainment.store(value)
                        running = value
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Stop", systemImage: "stop.fill", action: stop).buttonStyle(.borderedProminent)
                }
                Button("Log", systemImage: "square.and.pencil") { isLogging = true }.buttonStyle(.bordered)
            }
        }
        .sheet(isPresented: $isLogging) { EntertainmentEditor() }
    }

    private func stop() {
        guard let value = running else { return }
        let minutes = Int(Date.now.timeIntervalSince(value.start) / 60)
        if minutes > 0 {
            context.insert(EntertainmentSession(start: value.start, minutes: min(minutes, 720),
                                                kind: EntertainmentKind(rawValue: value.kindRaw) ?? .other, fromTimer: true))
            try? context.save()
        }
        ActiveEntertainment.store(nil)
        running = nil
    }
}

private struct EntertainmentEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var kind: EntertainmentKind = .video
    @State private var minutes = 30
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                Picker("Kind", selection: $kind) {
                    ForEach(EntertainmentKind.allCases) { Text($0.label).tag($0) }
                }
                DurationStepper(title: "Time", minutes: $minutes, range: 5...600, step: 5)
                DatePicker("When", selection: $date, in: ...Date.now)
            }
            .themedForm()
            .navigationTitle("Log free time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        context.insert(EntertainmentSession(start: date, minutes: minutes, kind: kind, fromTimer: false))
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - History screens

private struct DayAmount: Identifiable {
    var day: Date
    var value: Double
    var id: Date { day }
}

private func lastDays(_ count: Int) -> [Date] {
    let today = Date.now.startOfDay
    return (0..<count).reversed().map { today.adding(days: -$0) }
}

struct HydrationHistory: View {
    @Query private var water: [HydrationEntry]
    @Query private var profiles: [UserProfile]

    var body: some View {
        let target = Double(profiles.first?.waterTargetML ?? 3000) / 1000
        let points = lastDays(14).map { day in
            DayAmount(day: day, value: Double(water.filter { $0.date >= day && $0.date < day.adding(days: 1) }
                .reduce(0) { $0 + $1.ml }) / 1000)
        }
        let week = points.suffix(7).map { $0.value }.reduce(0, +) / 7
        Page {
            Card("Litres a day, last 14 days") {
                Chart {
                    ForEach(points) { BarMark(x: .value("Day", $0.day, unit: .day), y: .value("Litres", $0.value)).foregroundStyle(Theme.blue) }
                    RuleMark(y: .value("Target", target)).foregroundStyle(.white.opacity(0.5))
                }
                .frame(height: 180)
                Text(String(format: "7-day average: %.1f L. Target %.1f L, which you can change in Profile.", week, target)).secondaryText()
                Text("More isn't always better. Drink to thirst and adjust the target for heat and exercise.")
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
        }
        .navigationTitle("Water")
    }
}

struct SleepHistory: View {
    @Query(sort: \SleepRecord.day) private var records: [SleepRecord]
    @Query private var profiles: [UserProfile]

    var body: some View {
        let hours = SleepGuidance.recommendedHours(age: profiles.first?.age ?? 17)
        let recent = records.suffix(30)
        let average = recent.isEmpty ? 0 : Double(recent.reduce(0) { $0 + $1.minutes }) / Double(recent.count) / 60
        let bedtimes = recent.map { $0.bedtime < 720 ? $0.bedtime + DayTime.day : $0.bedtime }
        let spread = (bedtimes.max() ?? 0) - (bedtimes.min() ?? 0)
        Page {
            Card("Hours slept") {
                if recent.isEmpty {
                    Text("Log your sleep each morning from Lifestyle.").secondaryText()
                } else {
                    Chart {
                        ForEach(Array(recent)) { record in
                            BarMark(x: .value("Day", record.day, unit: .day), y: .value("Hours", Double(record.minutes) / 60))
                                .foregroundStyle(record.minutes >= hours.lowerBound * 60 ? Theme.green : Theme.amber)
                        }
                        RuleMark(y: .value("Target", hours.lowerBound)).foregroundStyle(.white.opacity(0.5))
                    }
                    .frame(height: 180)
                    Text(String(format: "Average %.1f hours over %ld nights. %ld–%ld hours is recommended.", average, recent.count,
                                hours.lowerBound, hours.upperBound))
                        .secondaryText()
                    Text(spread <= 60 ? "Consistent: bedtimes within an hour of each other."
                         : "Bedtimes vary by \(DayTime.duration(spread)). A steadier bedtime makes waking easier.")
                        .secondaryText()
                }
            }
        }
        .navigationTitle("Sleep")
    }
}

struct EntertainmentHistory: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \EntertainmentSession.start, order: .reverse) private var sessions: [EntertainmentSession]
    @Query private var profiles: [UserProfile]

    var body: some View {
        let allowance = Double(profiles.first?.entertainmentMinutes ?? 90)
        let points = lastDays(14).map { day in
            DayAmount(day: day, value: Double(sessions.filter { $0.start >= day && $0.start < day.adding(days: 1) }
                .reduce(0) { $0 + $1.minutes }))
        }
        List {
            Section("Minutes a day") {
                Chart {
                    ForEach(points) { BarMark(x: .value("Day", $0.day, unit: .day), y: .value("Minutes", $0.value)).foregroundStyle(Theme.color(.leisure)) }
                    RuleMark(y: .value("Allowance", allowance)).foregroundStyle(.white.opacity(0.5))
                }
                .frame(height: 160)
                let byKind = Dictionary(grouping: sessions.filter { $0.start >= Date.now.startOfDay.adding(days: -6) }) { $0.kind }
                ForEach(EntertainmentKind.allCases.filter { byKind[$0] != nil }) { kind in
                    LabeledContent(kind.label, value: DayTime.duration(byKind[kind]?.reduce(0) { $0 + $1.minutes } ?? 0))
                }
            }
            .listRowBackground(Theme.card)
            Section("Sessions") {
                ForEach(sessions.prefix(100)) { item in
                    LabeledContent("\(item.kind.label) · \(item.start.formatted(date: .abbreviated, time: .shortened))",
                                   value: DayTime.duration(item.minutes))
                }
                .onDelete { offsets in
                    let items = Array(sessions.prefix(100))
                    for index in offsets { context.delete(items[index]) }
                    try? context.save()
                }
            }
            .listRowBackground(Theme.card)
        }
        .themedForm()
        .navigationTitle("Free time")
    }
}

struct ScreenTimeHistory: View {
    @Query(sort: \ScreenTimeRecord.day) private var records: [ScreenTimeRecord]
    @Query private var profiles: [UserProfile]
    @Query(sort: \FocusSession.start, order: .reverse) private var sessions: [FocusSession]

    var body: some View {
        let target = Double(profiles.first?.screenTargetMinutes ?? 120)
        let recent = records.suffix(30)
        let distractions = sessions.prefix(50).filter { $0.distractions > 0 }
        Page {
            Card("Social media, minutes a day") {
                if recent.isEmpty {
                    Text("Log today's total from Lifestyle. Find it in Settings > Screen Time.").secondaryText()
                } else {
                    Chart {
                        ForEach(Array(recent)) { BarMark(x: .value("Day", $0.day, unit: .day), y: .value("Minutes", $0.minutes)).foregroundStyle(Theme.purple) }
                        RuleMark(y: .value("Goal", target)).foregroundStyle(.white.opacity(0.5))
                    }
                    .frame(height: 180)
                    let first = recent.prefix(7).map { $0.minutes }
                    let last = recent.suffix(7).map { $0.minutes }
                    if recent.count >= 10, !first.isEmpty, !last.isEmpty {
                        let before = first.reduce(0, +) / first.count
                        let after = last.reduce(0, +) / last.count
                        Text(after < before ? "Down from \(before) to \(after) minutes a day." : "From \(before) to \(after) minutes a day.")
                            .secondaryText()
                    }
                }
                Text("The app can't read Screen Time by itself: that needs Apple's Family Controls permission, which a sideloaded app doesn't have. Logging is manual.")
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            Card("Distraction log") {
                if distractions.isEmpty {
                    Text("Tap \"I got distracted\" during a focus session to log one.").secondaryText()
                }
                ForEach(distractions.prefix(15)) { session in
                    LabeledContent(session.title, value: "\(session.distractions)× on \(session.start.formatted(.dateTime.day().month()))")
                }
            }
        }
        .navigationTitle("Social media")
    }
}
