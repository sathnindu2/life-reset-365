import Charts
import LifeResetCore
import SwiftData
import SwiftUI

struct ProgressTab: View {
    @Environment(\.modelContext) private var context
    @Query private var transactions: [XPTransaction]
    @Query(sort: \ScoreSnapshot.day) private var scores: [ScoreSnapshot]
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @Query private var profiles: [UserProfile]

    var body: some View {
        Page {
            character
            WeeklyChallengesCard()
            moreLinks
            scoreCard
            stats
            xpChart
            roadmap
            history
        }
        .navigationTitle("Character")
    }

    private var moreLinks: some View {
        Card {
            NavigationLink { AchievementsView() } label: { Label("Achievements", systemImage: "trophy.fill") }
            NavigationLink { RewardsView() } label: { Label("Reward shop", systemImage: "gift.fill") }
            NavigationLink { ReviewsView() } label: { Label("Weekly and monthly reviews", systemImage: "calendar.badge.checkmark") }
        }
    }

    private var character: some View {
        let xp = XP.total(transactions)
        let level = Levels.info(xp: xp)
        let today = Date.now.startOfDay
        let rank = Rank.current(dailyScores: scores.map { $0.value })
        return Card {
            HStack(alignment: .firstTextBaseline) {
                Text(level.title).font(.title2.weight(.bold))
                Spacer()
                Text(rank.map { "\($0.label) rank" } ?? "Unranked").foregroundStyle(Theme.amber)
            }
            Bar(value: level.progress(xp: xp), color: Theme.blue)
            if let next = level.next {
                Text("\(xp) XP. \(next - xp) to the next level.").secondaryText()
            } else {
                Text("\(xp) XP. Highest level reached.").secondaryText()
            }
            HStack {
                figure("Today", XP.total(transactions, since: today))
                figure("7 days", XP.total(transactions, since: today.adding(days: -6)))
                figure("All time", xp)
            }
            if rank == nil {
                Text("Ranks start after 7 days with a Life Score. They follow your 28-day average, so steady days count more than one big one.")
                    .secondaryText()
            }
        }
    }

    private func figure(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var scoreCard: some View {
        let parts = Insights.scoreParts(in: context)
        let total = LifeScore.total(parts)
        return Card {
            HStack {
                Text("Life Score").font(.headline)
                Spacer()
                Text(total.map { "\($0)" } ?? "–").font(.title2.weight(.bold)).monospacedDigit()
            }
            if scores.count >= 2 {
                Chart(scores.suffix(60)) { item in
                    LineMark(x: .value("Day", item.day, unit: .day), y: .value("Score", item.value))
                }
                .chartYScale(domain: 0...100)
                .frame(height: 140)
            }
            ForEach(parts) { part in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("\(part.name), \(Insights.percent(part.weight)) of the score").font(.subheadline)
                        Spacer()
                        Text(part.value.map(Insights.percent) ?? "No data").secondaryText()
                    }
                    if let value = part.value { Bar(value: value) }
                    Text(part.explanation).font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            Text("Parts without data are left out and the rest are weighted up.").font(.caption).foregroundStyle(Theme.secondary)
        }
    }

    private var stats: some View {
        Card("Attributes") {
            ForEach(CharacterStat.allCases, id: \.self) { stat in
                let xp = transactions.filter { $0.statRaw == stat.rawValue }.reduce(0) { $0 + $1.amount }
                let level = Levels.stat(xp: xp)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(stat.label).font(.subheadline)
                        Spacer()
                        Text("\(level.title), \(xp) XP").secondaryText()
                    }
                    Bar(value: level.progress(xp: xp))
                }
            }
        }
    }

    private struct DayXP: Identifiable {
        let day: Date
        let xp: Int
        var id: Date { day }
    }

    private var xpChart: some View {
        let today = Date.now.startOfDay
        let totals = Dictionary(grouping: transactions) { $0.date.startOfDay }
            .mapValues { items in items.reduce(0) { $0 + $1.amount } }
        let days = (0..<14).reversed().map { offset -> DayXP in
            let day = today.adding(days: -offset)
            return DayXP(day: day, xp: totals[day] ?? 0)
        }
        return Card("XP, last 14 days") {
            Chart(days) { item in
                BarMark(x: .value("Day", item.day, unit: .day), y: .value("XP", item.xp))
                    .foregroundStyle(Theme.purple)
            }
            .frame(height: 150)
        }
    }

    /// Where the syllabus should be at the end of each quarter of the challenge.
    @ViewBuilder private var roadmap: some View {
        if let profile = profiles.first, let start = profile.startDate {
            let reports = subjects.compactMap { Insights.pace(for: $0, profile: profile) }
            Card("Syllabus roadmap") {
                if reports.isEmpty {
                    Text("Add your syllabus in the Study tab and quarterly targets appear here.").secondaryText()
                } else {
                    let with = subjects.filter { $0.completion != nil }
                    let baseline = with.map { $0.baseline }.reduce(0, +) / Double(with.count)
                    ForEach(1...4, id: \.self) { quarter in
                        let end = start.adding(days: profile.challengeDays * quarter / 4 - 1)
                        let target = baseline + (1 - baseline) * Double(quarter) / 4
                        HStack {
                            Text("Quarter \(quarter), by \(end.formatted(date: .abbreviated, time: .omitted))").font(.subheadline)
                            Spacer()
                            Text(Insights.percent(target)).monospacedDigit()
                        }
                    }
                    let actual = reports.map { $0.actual }.reduce(0, +) / Double(reports.count)
                    Text("You are at \(Insights.percent(actual)) now.").secondaryText()
                }
            }
        }
    }

    @ViewBuilder private var history: some View {
        let recent = transactions.sorted { $0.date > $1.date }.prefix(15)
        if !recent.isEmpty {
            Card("Recent XP") {
                ForEach(recent) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.reason?.label ?? "XP").font(.subheadline)
                            if !item.note.isEmpty { Text(item.note).font(.caption).foregroundStyle(Theme.secondary) }
                        }
                        Spacer()
                        Text("+\(item.amount)").foregroundStyle(Theme.green).monospacedDigit()
                    }
                }
            }
        }
    }
}
