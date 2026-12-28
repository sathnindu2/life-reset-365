import LifeResetCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - CSV

@MainActor
enum CSVExport {
    private static func field(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return escaped.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"\(escaped)\"" : escaped
    }

    private static func row(_ values: [String]) -> String { values.map(field).joined(separator: ",") }

    private static func date(_ value: Date?) -> String {
        value.map { ISO8601DateFormatter().string(from: $0) } ?? ""
    }

    /// One CSV file per kind of record, written to a temporary folder.
    static func files(in context: ModelContext) throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LifeReset365 CSV \(Date.now.dayKey)")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var tables: [(String, [String])] = []

        tables.append(("study-sessions", [row(["start", "minutes", "kind", "subject", "title", "source"])]
            + Records.all(FocusSession.self, in: context).sorted { $0.start < $1.start }.map {
                row([date($0.start), "\($0.minutes)", $0.category.label, $0.subjectName, $0.title,
                     $0.fromTimer ? "timer" : ($0.taskID == nil ? "logged" : "plan")])
            }))
        tables.append(("papers-and-mocks", [row(["date", "subject", "type", "paper", "marks", "out of", "percent", "minutes", "ran out of time"])]
            + Records.all(PastPaper.self, in: context).sorted { $0.date < $1.date }.map {
                row([date($0.date), $0.subject?.name ?? "", $0.kind.label, $0.title, "\($0.marks)", "\($0.outOf)",
                     String(format: "%.1f", $0.percent), "\($0.minutes)", $0.ranOutOfTime ? "yes" : "no"])
            }))
        tables.append(("topics", [row(["subject", "unit", "topic", "status", "understanding", "difficulty", "times revised", "next revision", "source"])]
            + Records.all(Subject.self, in: context).sorted { $0.order < $1.order }.flatMap { subject in
                subject.sortedUnits.flatMap { unit in unit.sortedTopics.map {
                    row([subject.name, unit.title, $0.title, $0.status.label, "\($0.understanding)", "\($0.difficulty)",
                         "\($0.timesRevised)", date($0.nextRevision), $0.isImported ? "syllabus" : "added by you"])
                } }
            }))
        tables.append(("planned-tasks", [row(["day", "start", "end", "title", "category", "status", "reason"])]
            + Records.all(PlanTask.self, in: context).sorted { ($0.day, $0.start) < ($1.day, $1.start) }.map {
                row([$0.day.dayKey, DayTime.text($0.start), DayTime.text($0.end), $0.title, $0.category.label, $0.statusRaw, $0.missReason])
            }))
        tables.append(("workouts", [row(["date", "title", "minutes", "exercises"])]
            + Records.all(Workout.self, in: context).sorted { $0.date < $1.date }.map { workout in
                row([date(workout.date), workout.title, "\(workout.minutes)",
                     workout.sortedSets.map { "\($0.exercise) \($0.sets)x\($0.reps)\($0.weightKg > 0 ? " @\($0.weightKg)kg" : "")" }.joined(separator: "; ")])
            }))
        tables.append(("water", [row(["time", "ml"])]
            + Records.all(HydrationEntry.self, in: context).sorted { $0.date < $1.date }.map { row([date($0.date), "\($0.ml)"]) }))
        tables.append(("sleep", [row(["morning", "bedtime", "wake", "minutes"])]
            + Records.all(SleepRecord.self, in: context).sorted { $0.day < $1.day }.map {
                row([$0.day.dayKey, DayTime.text($0.bedtime), DayTime.text($0.wake), "\($0.minutes)"])
            }))
        tables.append(("entertainment", [row(["start", "minutes", "kind"])]
            + Records.all(EntertainmentSession.self, in: context).sorted { $0.start < $1.start }.map {
                row([date($0.start), "\($0.minutes)", $0.kind.label])
            }))
        tables.append(("social-media", [row(["day", "minutes"])]
            + Records.all(ScreenTimeRecord.self, in: context).sorted { $0.day < $1.day }.map { row([$0.day.dayKey, "\($0.minutes)"]) }))
        tables.append(("business-activities", [row(["business", "title", "kind", "due", "done", "minutes"])]
            + Records.all(BusinessActivity.self, in: context).map {
                row([$0.business?.name ?? "", $0.title, $0.kind.label, date($0.due), date($0.doneAt), "\($0.minutes)"])
            }))
        tables.append(("revenue", [row(["date", "business", "amount", "sales", "note"])]
            + Records.all(RevenueEntry.self, in: context).sorted { $0.date < $1.date }.map {
                row([date($0.date), $0.business?.name ?? "", "\($0.amount)", "\($0.sales)", $0.note])
            }))
        tables.append(("xp", [row(["date", "amount", "reason", "note"])]
            + Records.all(XPTransaction.self, in: context).sorted { $0.date < $1.date }.map {
                row([date($0.date), "\($0.amount)", $0.reason?.label ?? $0.reasonRaw, $0.note])
            }))

        var urls: [URL] = []
        for (name, lines) in tables {
            let url = folder.appendingPathComponent("\(name).csv")
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            urls.append(url)
        }
        return urls
    }
}

// MARK: - Reset

enum ResetCategory: String, CaseIterable, Identifiable {
    case challenge, academic, studyHours, habits, dailyPlans, fitness, lifestyle, business, projects, goals, journal
    case gamification, settings
    var id: String { rawValue }

    var label: String {
        switch self {
        case .challenge: return "Challenge"
        case .academic: return "Academic progress"
        case .studyHours: return "Study-hour counters and lectures"
        case .habits: return "Habit history"
        case .dailyPlans: return "Daily plans and reviews"
        case .fitness: return "Fitness records"
        case .lifestyle: return "Water, sleep, free time, social media"
        case .business: return "Business records"
        case .projects: return "Projects"
        case .goals: return "Long-term goals"
        case .journal: return "Journal and skills"
        case .gamification: return "XP, levels, achievements and coins"
        case .settings: return "Personal settings, including the exam date"
        }
    }

    var detail: String {
        switch self {
        case .challenge: return "Day 1 starts today. Life Score history and the streak start again."
        case .academic: return "Plan day ticks, scores and statuses, moved dates, weekly upkeep, mastery checks, assessments, papers and mocks. The 90 days, budgets and topics stay."
        case .studyHours: return "All study sessions and lectures, so the 5,000-hour countdown starts again."
        case .habits: return "Completions and streaks. The habits themselves stay."
        case .dailyPlans: return "Timetables, planned tasks and evening reviews."
        case .fitness: return "Workouts and their exercises."
        case .lifestyle: return "Water, sleep, entertainment and social media logs."
        case .business: return "Businesses with their activities, customers and revenue."
        case .projects: return "All projects and their steps."
        case .goals: return "All goals, milestones and progress notes."
        case .journal: return "Journal entries and skills."
        case .gamification: return "XP, achievements and redeemed rewards. Your reward list stays."
        case .settings: return "Times, targets, commitments and app preferences go back to the defaults."
        }
    }
}

@MainActor
enum ResetService {
    static func count(_ category: ResetCategory, in context: ModelContext) -> String {
        func n<T: PersistentModel>(_ type: T.Type) -> Int { Records.all(type, in: context).count }
        switch category {
        case .challenge: return "Day \(Records.profile(in: context).dayNumber), \(n(ScoreSnapshot.self)) daily scores"
        case .academic:
            let topics = Records.all(SyllabusTopic.self, in: context).filter { $0.status != .notStarted || $0.timesRevised > 0 }.count
            return "\(topics) topics with progress, \(n(PastPaper.self)) papers"
        case .studyHours: return "\(Insights.studySessions(in: context).count) study sessions"
        case .habits: return "\(n(HabitCompletion.self)) completions"
        case .dailyPlans: return "\(n(PlanTask.self)) planned tasks, \(n(DailyReview.self)) reviews"
        case .fitness: return "\(n(Workout.self)) workouts"
        case .lifestyle: return "\(n(HydrationEntry.self) + n(SleepRecord.self) + n(EntertainmentSession.self) + n(ScreenTimeRecord.self)) entries"
        case .business: return "\(n(Business.self)) businesses, \(n(BusinessActivity.self)) activities"
        case .projects: return "\(n(Project.self)) projects"
        case .goals: return "\(n(LongTermGoal.self)) goals"
        case .journal: return "\(n(JournalEntry.self)) entries, \(n(Skill.self)) skills"
        case .gamification: return "\(XP.total(Records.all(XPTransaction.self, in: context))) XP, \(n(Achievement.self)) achievements"
        case .settings: return "\(n(Commitment.self)) commitments and your preferences"
        }
    }

    static func reset(_ categories: Set<ResetCategory>, in context: ModelContext) {
        let profile = Records.profile(in: context)
        let subjects = Records.all(Subject.self, in: context)

        if categories.contains(.academic) {
            for topic in Records.all(SyllabusTopic.self, in: context) {
                topic.statusRaw = TopicStatus.notStarted.rawValue
                topic.isCompleted = false; topic.completedAt = nil; topic.lastStudied = nil; topic.lastRevised = nil
                topic.timesRevised = 0; topic.nextRevision = nil; topic.hadMistakes = false; topic.accuracy = -1
                topic.mistakesSince = nil; topic.understanding = 3
                for sub in topic.subtopics { sub.isDone = false }
            }
            for subject in subjects { subject.baseline = 0; subject.recentMark = -1; subject.completedAt = nil }
            for lesson in Records.all(SyllabusUnit.self, in: context) {
                lesson.lessonStatusRaw = LessonStatus.notStarted.rawValue
                lesson.theoryDone = false; lesson.exercisesDone = false; lesson.mistakesReviewed = false
                lesson.questionsDone = 0; lesson.masteredAt = nil
                lesson.planTicksRaw = ""; lesson.planScoresRaw = ""; lesson.usedShortDay = false
            }
            BackupService.wipe(UpkeepLog.self, context)
            profile.planShiftDays = 0
            BackupService.wipe(LessonAssessment.self, context)
            BackupService.wipe(PastPaper.self, context)
            BackupService.wipe(ReadinessSnapshot.self, context)
        }
        if categories.contains(.studyHours) {
            for session in Insights.studySessions(in: context) { context.delete(session) }
            BackupService.wipe(LectureRecord.self, context)
            SessionDraft.store(nil)
        }
        if categories.contains(.habits) { BackupService.wipe(HabitCompletion.self, context) }
        if categories.contains(.dailyPlans) { BackupService.wipe(DailyPlan.self, context); BackupService.wipe(PlanTask.self, context); BackupService.wipe(DailyReview.self, context) }
        if categories.contains(.fitness) { BackupService.wipe(Workout.self, context); BackupService.wipe(ExerciseSet.self, context) }
        if categories.contains(.lifestyle) {
            BackupService.wipe(HydrationEntry.self, context); BackupService.wipe(SleepRecord.self, context); BackupService.wipe(EntertainmentSession.self, context); BackupService.wipe(ScreenTimeRecord.self, context)
            ActiveEntertainment.store(nil)
        }
        if categories.contains(.business) {
            BackupService.wipe(Business.self, context); BackupService.wipe(BusinessActivity.self, context); BackupService.wipe(Customer.self, context); BackupService.wipe(RevenueEntry.self, context)
        }
        if categories.contains(.projects) { BackupService.wipe(Project.self, context); BackupService.wipe(ProjectMilestone.self, context) }
        if categories.contains(.goals) { BackupService.wipe(LongTermGoal.self, context); BackupService.wipe(GoalMilestone.self, context); BackupService.wipe(GoalCheckIn.self, context) }
        if categories.contains(.journal) { BackupService.wipe(JournalEntry.self, context); BackupService.wipe(Skill.self, context) }
        if categories.contains(.gamification) {
            BackupService.wipe(XPTransaction.self, context); BackupService.wipe(Achievement.self, context); BackupService.wipe(RewardRedemption.self, context)
            UserDefaults.standard.set(0, forKey: "celebration.level")
        }
        if categories.contains(.settings) {
            let fresh = ProfileDTO(UserProfile())
            let keep = (profile.name, profile.startDate, profile.onboardingDone)
            fresh.apply(to: profile)
            profile.name = keep.0; profile.startDate = keep.1; profile.onboardingDone = keep.2; profile.onboardingStep = 7
            profile.configVersion = 0
            BackupService.wipe(Commitment.self, context)
            for key in UserDefaults.standard.dictionaryRepresentation().keys
            where key.hasPrefix("xp.") || key.hasPrefix("dashboard.") || key.hasPrefix("sound.") || key == Feedback.hapticsKey {
                UserDefaults.standard.removeObject(forKey: key)
            }
            Migration.run(in: context)
        }
        if categories.contains(.challenge) {
            profile.startDate = Date.now.startOfDay
            for subject in subjects { subject.baseline = subject.completion ?? 0 }
            BackupService.wipe(ScoreSnapshot.self, context)
        }
        try? context.save()
        for project in Records.all(Project.self, in: context) { TaskActions.syncProject(project.uid, in: context) }
        try? context.save()
        Reminders.rebuild(in: context)
    }
}

// MARK: - Screens

struct DataManagementView: View {
    @Environment(\.modelContext) private var context
    @State private var backupURL: URL?
    @State private var csvURLs: [URL] = []
    @State private var isImporting = false
    @State private var pending: BackupFile?
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                if let backupURL {
                    ShareLink(item: backupURL) { Label("Save or share JSON backup", systemImage: "square.and.arrow.up") }
                } else {
                    Button("Prepare JSON backup", systemImage: "doc.badge.gearshape") { prepareBackup() }
                }
                Button("Restore from a backup", systemImage: "arrow.down.doc") { isImporting = true }
            } header: {
                Text("Backup")
            } footer: {
                Text("Save the backup to Files or iCloud Drive regularly. If the app expires and has to be reinstalled, you can restore everything from it.")
            }
            Section {
                if csvURLs.isEmpty {
                    Button("Prepare CSV files", systemImage: "tablecells") { prepareCSV() }
                } else {
                    ShareLink(items: csvURLs) { Label("Share \(csvURLs.count) CSV files", systemImage: "square.and.arrow.up") }
                }
            } header: {
                Text("Export")
            } footer: {
                Text("Study sessions, papers, topics, tasks, workouts, water, sleep, free time, social media, business and XP, ready for a spreadsheet.")
            }
            Section("Reset and data management") {
                NavigationLink { ResetFlow(preset: [.challenge], title: "Reset challenge progress") } label: {
                    Label("A. Reset challenge progress", systemImage: "arrow.counterclockwise")
                }
                NavigationLink { ResetFlow(preset: [.gamification], title: "Reset gamification") } label: {
                    Label("B. Reset gamification", systemImage: "gamecontroller")
                }
                NavigationLink { ResetFlow(preset: nil, title: "Fresh start") } label: {
                    Label("C. Complete fresh start", systemImage: "sparkles")
                }
            }
            Section {
                Label("Everything is stored only on this iPhone. Nothing is uploaded, and there's no account.", systemImage: "lock.fill")
                    .secondaryText()
            }
        }
        .themedForm()
        .navigationTitle("Your data")
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                do { pending = try BackupService.read(url) } catch { message = "That file isn't a Life Reset 365 backup." }
            case .failure:
                message = "The file couldn't be opened."
            }
        }
        .alert("Replace everything with this backup?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { file in
            Button("Replace", role: .destructive) {
                BackupService.restore(file, in: context)
                message = "Restored the backup from \(file.createdAt.formatted(date: .abbreviated, time: .shortened))."
                backupURL = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: { file in
            Text("All current data is replaced by the backup from \(file.createdAt.formatted(date: .abbreviated, time: .shortened)). Make a backup of the current data first if you might want it.")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func prepareBackup() {
        do { backupURL = try BackupService.exportFile(in: context) } catch { message = "The backup couldn't be written." }
    }

    private func prepareCSV() {
        do { csvURLs = try CSVExport.files(in: context) } catch { message = "The CSV files couldn't be written." }
    }
}

private struct ResetFlow: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var preset: Set<ResetCategory>?
    var title: String
    @State private var selected: Set<ResetCategory> = []
    @State private var backupURL: URL?
    @State private var typed = ""
    @State private var isConfirming = false
    @State private var finished = false

    private var categories: [ResetCategory] { preset.map { Array($0) } ?? ResetCategory.allCases }

    var body: some View {
        Form {
            Section {
                ForEach(categories) { category in
                    if preset == nil {
                        Toggle(isOn: Binding(get: { selected.contains(category) },
                                             set: { if $0 { selected.insert(category) } else { selected.remove(category) } })) {
                            row(category)
                        }
                    } else {
                        row(category)
                    }
                }
            } header: {
                Text(preset == nil ? "Choose what to delete" : "What will be reset")
            } footer: {
                Text("Anything not listed is kept. Your exam date and long-term goals stay unless you select them.")
            }
            if !selected.isEmpty {
                Section("1. Back up first") {
                    if let backupURL {
                        ShareLink(item: backupURL) { Label("Save the backup", systemImage: "square.and.arrow.up") }
                    } else {
                        Button("Prepare a JSON backup", systemImage: "doc.badge.gearshape") {
                            backupURL = try? BackupService.exportFile(in: context)
                        }
                    }
                }
                Section {
                    TextField("Type RESET", text: $typed)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button("Reset", role: .destructive) { isConfirming = true }
                        .disabled(typed != "RESET")
                } header: {
                    Text("2. Confirm")
                } footer: {
                    if finished { Text("Done. The selected data was reset.").foregroundStyle(Theme.green) }
                }
            }
        }
        .themedForm()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if let preset { selected = preset } }
        .confirmationDialog("This can't be undone without a backup.", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Delete \(selected.count == 1 ? "it" : "them") now", role: .destructive) {
                ResetService.reset(selected, in: context)
                typed = ""
                finished = true
            }
        }
    }

    private func row(_ category: ResetCategory) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(category.label)
            Text(category.detail).font(.caption).foregroundStyle(Theme.secondary)
            Text("Now: \(ResetService.count(category, in: context))").font(.caption).foregroundStyle(Theme.amber)
        }
    }
}
