import LifeResetCore
import SwiftData
import SwiftUI

struct SearchView: View {
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @Query(sort: \Project.deadline) private var projects: [Project]
    @Query(sort: \LongTermGoal.targetDate) private var goals: [LongTermGoal]
    @Query(sort: \Habit.order) private var habits: [Habit]
    @Query(sort: \BusinessActivity.createdAt, order: .reverse) private var activities: [BusinessActivity]
    @Query(sort: \JournalEntry.date, order: .reverse) private var journal: [JournalEntry]
    @Query(sort: \Skill.createdAt) private var skills: [Skill]
    @Query(sort: \PlanTask.day, order: .reverse) private var tasks: [PlanTask]
    @State private var text = ""

    private func matches(_ value: String) -> Bool { value.localizedCaseInsensitiveContains(text) }

    var body: some View {
        List {
            if text.count < 2 {
                Text("Search subjects, topics, tasks, projects, goals, habits, business activities, skills and journal entries.")
                    .secondaryText()
                    .listRowBackground(Color.clear)
            } else {
                results
            }
        }
        .themedForm()
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search everything")
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var results: some View {
        let subjectHits = subjects.filter { matches($0.name) }
        let topicHits = subjects.flatMap { $0.topics }.filter { matches($0.title) || matches($0.notes) }.prefix(30)
        let projectHits = projects.filter { matches($0.title) || matches($0.details) }
        let goalHits = goals.filter { goal in matches(goal.title) || matches(goal.details) || goal.milestones.contains { matches($0.title) } }
        let habitHits = habits.filter { matches($0.title) }
        let activityHits = activities.filter { matches($0.title) || matches($0.customerName) || matches($0.notes) }.prefix(20)
        let skillHits = skills.filter { matches($0.name) || matches($0.notes) }
        let journalHits = journal.filter { matches($0.title) || matches($0.content) || matches($0.tags) }.prefix(20)
        let taskHits = tasks.filter { matches($0.title) }.prefix(20)
        let total = subjectHits.count + topicHits.count + projectHits.count + goalHits.count + habitHits.count
            + activityHits.count + skillHits.count + journalHits.count + taskHits.count

        if total == 0 {
            ContentUnavailableView.search(text: text).listRowBackground(Color.clear)
        }
        if !subjectHits.isEmpty {
            Section("Subjects") {
                ForEach(subjectHits) { subject in NavigationLink(subject.name) { SubjectView(subject: subject) } }
            }
        }
        if !topicHits.isEmpty {
            Section("Topics") {
                ForEach(Array(topicHits)) { topic in
                    NavigationLink { TopicView(topic: topic) } label: {
                        VStack(alignment: .leading) {
                            Text(topic.title)
                            Text("\(topic.unit?.subject?.name ?? "") · \(topic.status.label)").secondaryText()
                        }
                    }
                }
            }
        }
        if !taskHits.isEmpty {
            Section("Planned tasks") {
                ForEach(Array(taskHits)) { task in
                    LabeledContent(task.title, value: "\(task.day.formatted(.dateTime.day().month())) · \(task.status.rawValue)")
                }
            }
        }
        if !projectHits.isEmpty {
            Section("Projects") {
                ForEach(projectHits) { project in
                    NavigationLink { ProjectDetail(project: project) } label: { ProjectRow(project: project) }
                }
            }
        }
        if !goalHits.isEmpty {
            Section("Goals") {
                ForEach(goalHits) { goal in NavigationLink { GoalDetail(goal: goal) } label: { GoalRow(goal: goal) } }
            }
        }
        if !habitHits.isEmpty {
            Section("Habits") {
                ForEach(habitHits) { habit in Label(habit.title, systemImage: habit.icon) }
            }
        }
        if !activityHits.isEmpty {
            Section("Business") {
                ForEach(Array(activityHits)) { ActivityRow(activity: $0) }
            }
        }
        if !skillHits.isEmpty {
            Section("Skills") {
                ForEach(skillHits) { skill in Text(skill.name) }
            }
        }
        if !journalHits.isEmpty {
            Section("Journal") {
                ForEach(Array(journalHits)) { entry in
                    NavigationLink { JournalEditor(entry: entry) } label: {
                        VStack(alignment: .leading) {
                            Text(entry.title.isEmpty ? "Untitled" : entry.title)
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted)).secondaryText()
                        }
                    }
                }
            }
        }
    }
}
