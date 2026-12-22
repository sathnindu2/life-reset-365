import Charts
import LifeResetCore
import SwiftData
import SwiftUI

/// Every past paper, mock and test across subjects.
struct ExamsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PastPaper.date, order: .reverse) private var papers: [PastPaper]
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var filter: PaperKind?
    @State private var adding: PaperKind?

    private var shown: [PastPaper] { papers.filter { filter == nil || $0.kind == filter } }

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $filter) {
                    Text("All").tag(PaperKind?.none)
                    ForEach(PaperKind.allCases) { Text($0.label).tag(PaperKind?.some($0)) }
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)

            if shown.count >= 2 { Section("Percentage over time") { trendChart }.listRowBackground(Theme.card) }
            if !shown.isEmpty { Section("By subject") { subjectSummary }.listRowBackground(Theme.card) }

            Section("Results") {
                if shown.isEmpty {
                    Text("Nothing recorded yet.").secondaryText()
                }
                ForEach(shown) { paper in PaperRow(paper: paper) }
                    .onDelete { offsets in
                        let items = shown
                        for index in offsets {
                            XP.revoke("paper-\(items[index].uid)", in: context)
                            context.delete(items[index])
                        }
                        try? context.save()
                    }
            }
            .listRowBackground(Theme.card)
        }
        .themedForm()
        .navigationTitle("Papers and mocks")
        .toolbar {
            Menu("Add", systemImage: "plus") {
                ForEach(PaperKind.allCases) { kind in
                    Button(kind.label) { adding = kind }
                }
            }
        }
        .sheet(item: $adding) { PastPaperEditor(kind: $0) }
    }

    private var trendChart: some View {
        Chart(shown.sorted { $0.date < $1.date }) { paper in
            LineMark(x: .value("Date", paper.date), y: .value("Percent", paper.percent))
                .foregroundStyle(by: .value("Subject", paper.subject?.name ?? "Other"))
            PointMark(x: .value("Date", paper.date), y: .value("Percent", paper.percent))
                .foregroundStyle(by: .value("Subject", paper.subject?.name ?? "Other"))
        }
        .chartYScale(domain: 0...100)
        .chartForegroundStyleScale(range: [Theme.purple, Theme.blue, Theme.green, Theme.amber])
        .frame(height: 180)
    }

    @ViewBuilder private var subjectSummary: some View {
        let averages = subjects.compactMap { subject -> SubjectAverage? in
            let items = shown.filter { $0.subject == subject }
            guard !items.isEmpty else { return nil }
            return SubjectAverage(name: subject.name, percent: items.map { $0.percent }.reduce(0, +) / Double(items.count),
                                  count: items.count)
        }
        let best = averages.max { $0.percent < $1.percent }?.name
        let worst = averages.min { $0.percent < $1.percent }?.name
        ForEach(averages) { item in
            HStack {
                Text(item.name)
                if averages.count > 1 && item.name == best { Text("strongest").font(.caption).foregroundStyle(Theme.green) }
                if averages.count > 1 && item.name == worst { Text("weakest").font(.caption).foregroundStyle(Theme.amber) }
                Spacer()
                Text("\(Int(item.percent.rounded()))% avg of \(item.count)").monospacedDigit().secondaryText()
            }
        }
        let weakTopicIDs = shown.flatMap { $0.weakTopicIDs }
        if !weakTopicIDs.isEmpty {
            let counts = Dictionary(grouping: weakTopicIDs) { $0 }.mapValues { $0.count }
            let topics = subjects.flatMap { $0.topics }.filter { counts[$0.uid] != nil }
                .sorted { (counts[$0.uid] ?? 0) > (counts[$1.uid] ?? 0) }.prefix(5)
            VStack(alignment: .leading, spacing: 4) {
                Text("Topics that lost marks most often").font(.subheadline)
                ForEach(Array(topics)) { topic in
                    Text("\(topic.title) (\(counts[topic.uid] ?? 0)×)").secondaryText()
                }
            }
        }
        let timed = shown.filter { $0.kind != .schoolTest }
        if !timed.isEmpty {
            let late = timed.filter { $0.ranOutOfTime }.count
            Text("Ran out of time in \(late) of \(timed.count) timed papers.").secondaryText()
        }
    }
}

private struct SubjectAverage: Identifiable {
    var name: String
    var percent: Double
    var count: Int
    var id: String { name }
}

private struct PaperRow: View {
    var paper: PastPaper

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(paper.subject?.name ?? "No subject") · \(paper.title)")
                Spacer()
                Text("\(Int(paper.percent.rounded()))%").font(.headline).monospacedDigit()
            }
            Text([paper.kind.label, paper.date.formatted(date: .abbreviated, time: .omitted), DayTime.duration(paper.minutes),
                  paper.questionsTotal > 0 ? "\(paper.questionsDone)/\(paper.questionsTotal) questions" : nil,
                  paper.ranOutOfTime ? "ran out of time" : nil].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(Theme.secondary)
            if !paper.mistakes.isEmpty { Text("Mistakes: \(paper.mistakes)").font(.caption).foregroundStyle(Theme.secondary) }
        }
    }
}

// MARK: - Readiness

struct ReadinessView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ReadinessSnapshot.day) private var history: [ReadinessSnapshot]
    @Query private var papers: [PastPaper]
    @Query private var profiles: [UserProfile]

    var body: some View {
        let parts = Readiness.parts(Insights.readinessInput(in: context))
        let score = LifeScore.total(parts)
        Page {
            Card {
                HStack(spacing: 18) {
                    Ring(value: score.map { Double($0) / 100 }, label: score.map { "\($0)" } ?? "–", size: 96)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Readiness for a \(profiles.first?.ambition ?? "District Rank")").font(.headline)
                        Text("Built from your own recorded results.").secondaryText()
                    }
                }
                Label("This is a personal trend, not a prediction. District cut-offs change every year and aren't available here, so no mark or score guarantees a rank.",
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
            }
            if history.count >= 2 {
                Card("Trend") {
                    Chart(history.suffix(120)) { item in
                        LineMark(x: .value("Day", item.day, unit: .day), y: .value("Readiness", item.value))
                            .foregroundStyle(Theme.accent)
                    }
                    .chartYScale(domain: 0...100)
                    .frame(height: 160)
                }
            }
            Card("How it's worked out") {
                ForEach(parts) { part in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("\(part.name), \(Insights.percent(part.weight))").font(.subheadline)
                            Spacer()
                            Text(part.value.map(Insights.percent) ?? "No data").secondaryText()
                        }
                        if let value = part.value { Bar(value: value) }
                        Text(part.explanation).font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
            }
            MockSubjectChart(papers: papers.filter { $0.kind == .mock })
            NavigationLink { ExamsView() } label: { Label("All papers and mocks", systemImage: "doc.text") }
                .padding(.top, 4)
        }
        .navigationTitle("Readiness")
        .onAppear { Insights.recordReadiness(in: context) }
    }
}

private struct MockSubjectChart: View {
    var papers: [PastPaper]

    var body: some View {
        if !papers.isEmpty {
            Card("Mock exams by subject") {
                Chart(papers.sorted { $0.date < $1.date }) { paper in
                    LineMark(x: .value("Date", paper.date), y: .value("Percent", paper.percent))
                        .foregroundStyle(by: .value("Subject", paper.subject?.name ?? "Other"))
                    PointMark(x: .value("Date", paper.date), y: .value("Percent", paper.percent))
                        .foregroundStyle(by: .value("Subject", paper.subject?.name ?? "Other"))
                }
                .chartYScale(domain: 0...100)
                .chartForegroundStyleScale(range: [Theme.purple, Theme.blue, Theme.green, Theme.amber])
                .frame(height: 180)
            }
        }
    }
}
