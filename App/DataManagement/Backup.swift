import Foundation
import LifeResetCore
import SwiftData

/// A complete copy of the app's data as JSON. Restoring replaces everything with the file's contents.
struct BackupFile: Codable {
    var format = "LifeReset365"
    var version = 2
    var createdAt = Date.now
    var profile: ProfileDTO
    var settings: [String: Int] = [:]
    var commitments: [CommitmentDTO] = []
    var subjects: [SubjectDTO] = []
    var projects: [ProjectDTO] = []
    var plans: [PlanDTO] = []
    var tasks: [TaskDTO] = []
    var sessions: [SessionDTO] = []
    var habits: [HabitDTO] = []
    var water: [WaterDTO] = []
    var sleep: [SleepDTO] = []
    var workouts: [WorkoutDTO] = []
    var exercises: [ExerciseDTO] = []
    var screenTime: [DayValueDTO] = []
    var dailyReviews: [DailyReviewDTO] = []
    var xp: [XPDTO] = []
    var scores: [DayValueDTO] = []
    var readiness: [DayValueDTO] = []
    var goals: [GoalDTO] = []
    var businesses: [BusinessDTO] = []
    var entertainment: [FunDTO] = []
    var skills: [SkillDTO] = []
    var achievements: [AchievementDTO] = []
    var rewards: [RewardDTO] = []
    var redemptions: [RedemptionDTO] = []
    var journal: [JournalDTO] = []
    var periodReviews: [PeriodReviewDTO] = []
    // Added in version 0.3. Optional so older backups still restore.
    var lectures: [LectureDTO]?
    var audit: [AuditDTO]?
    // Added in version 0.4.
    var upkeep: [UpkeepDTO]?
}

struct UpkeepDTO: Codable { var targetID: String, date: Date, note: String }

// MARK: - Records

struct ProfileDTO: Codable {
    var name: String, age: Int, startDate: Date?, challengeDays: Int, examDate: Date?
    var wake: Int, bedtime: Int, peakStart: Int, peakEnd: Int, studyMinutesTarget: Int, learningMethods: String
    var gymWeekdays: Int, gymStart: Int, gymMinutes: Int, workoutPlace: String, fitnessGoal: String
    var waterTargetML: Int, screenTargetMinutes: Int, distractions: String, challenges: String
    var remindersOn: Bool, planningReminder: Int, waterReminders: Bool, reviewReminders: Bool
    var onboardingStep: Int, onboardingDone: Bool, configVersion: Int
    var ambition: String, studyHourGoal: Int, gymWeeklyTarget: Int, entertainmentMinutes: Int
    var gymExperience: String, currentRoutine: String, equipment: String, exercisePreferences: String, recoveryNeeds: String
    var skillsWanted: String, habitsWanted: String, entertainmentPreferences: String, selfCareRoutine: String
    var personalGoals: String, improveAreas: String
    var studyStartDate: Date?
    var planShiftDays: Int?

    init(_ p: UserProfile) {
        name = p.name; age = p.age; startDate = p.startDate; challengeDays = p.challengeDays; examDate = p.examDate
        wake = p.wake; bedtime = p.bedtime; peakStart = p.peakStart; peakEnd = p.peakEnd
        studyMinutesTarget = p.studyMinutesTarget; learningMethods = p.learningMethods
        gymWeekdays = p.gymWeekdays; gymStart = p.gymStart; gymMinutes = p.gymMinutes
        workoutPlace = p.workoutPlace; fitnessGoal = p.fitnessGoal
        waterTargetML = p.waterTargetML; screenTargetMinutes = p.screenTargetMinutes
        distractions = p.distractions; challenges = p.challenges
        remindersOn = p.remindersOn; planningReminder = p.planningReminder; waterReminders = p.waterReminders
        reviewReminders = p.reviewReminders
        onboardingStep = p.onboardingStep; onboardingDone = p.onboardingDone; configVersion = p.configVersion
        ambition = p.ambition; studyHourGoal = p.studyHourGoal; gymWeeklyTarget = p.gymWeeklyTarget
        entertainmentMinutes = p.entertainmentMinutes
        gymExperience = p.gymExperience; currentRoutine = p.currentRoutine; equipment = p.equipment
        exercisePreferences = p.exercisePreferences; recoveryNeeds = p.recoveryNeeds
        skillsWanted = p.skillsWanted; habitsWanted = p.habitsWanted; entertainmentPreferences = p.entertainmentPreferences
        selfCareRoutine = p.selfCareRoutine; personalGoals = p.personalGoals; improveAreas = p.improveAreas
        studyStartDate = p.studyStartDate; planShiftDays = p.planShiftDays
    }

    func apply(to p: UserProfile) {
        p.name = name; p.age = age; p.startDate = startDate; p.challengeDays = challengeDays; p.examDate = examDate
        p.wake = wake; p.bedtime = bedtime; p.peakStart = peakStart; p.peakEnd = peakEnd
        p.studyMinutesTarget = studyMinutesTarget; p.learningMethods = learningMethods
        p.gymWeekdays = gymWeekdays; p.gymStart = gymStart; p.gymMinutes = gymMinutes
        p.workoutPlace = workoutPlace; p.fitnessGoal = fitnessGoal
        p.waterTargetML = waterTargetML; p.screenTargetMinutes = screenTargetMinutes
        p.distractions = distractions; p.challenges = challenges
        p.remindersOn = remindersOn; p.planningReminder = planningReminder; p.waterReminders = waterReminders
        p.reviewReminders = reviewReminders
        p.onboardingStep = onboardingStep; p.onboardingDone = onboardingDone; p.configVersion = configVersion
        p.ambition = ambition; p.studyHourGoal = studyHourGoal; p.gymWeeklyTarget = gymWeeklyTarget
        p.entertainmentMinutes = entertainmentMinutes
        p.gymExperience = gymExperience; p.currentRoutine = currentRoutine; p.equipment = equipment
        p.exercisePreferences = exercisePreferences; p.recoveryNeeds = recoveryNeeds
        p.skillsWanted = skillsWanted; p.habitsWanted = habitsWanted; p.entertainmentPreferences = entertainmentPreferences
        p.selfCareRoutine = selfCareRoutine; p.personalGoals = personalGoals; p.improveAreas = improveAreas
        p.studyStartDate = studyStartDate; p.planShiftDays = planShiftDays ?? 0
    }
}

struct CommitmentDTO: Codable {
    var uid: UUID, title: String, categoryRaw: String, weekdays: Int, date: Date?, start: Int, end: Int, travelMinutes: Int
}

struct SubtopicDTO: Codable { var title: String, order: Int, isDone: Bool }

struct TopicDTO: Codable {
    var uid: UUID, title: String, order: Int, difficulty: Int, understanding: Int, priorityRaw: Int
    var isCompleted: Bool, completedAt: Date?, lastStudied: Date?, timesRevised: Int, lastRevised: Date?, nextRevision: Date?
    var hadMistakes: Bool, notes: String, statusRaw: String, isImported: Bool, accuracy: Double, mistakesSince: Date?
    var subtopics: [SubtopicDTO]
}

struct UnitDTO: Codable { var title: String, order: Int, topics: [TopicDTO], lesson: LessonDTO? = nil }

struct AssessmentDTO: Codable { var date: Date, score: Double, outOf: Double, isFollowUp: Bool, notes: String }

struct LessonDTO: Codable {
    var uid: UUID?, isProgramLesson: Bool, allocatedHours: Double, isPractice: Bool, lessonStatusRaw: String
    var theoryDone: Bool, exercisesDone: Bool, mistakesReviewed: Bool, questionsDone: Int, questionsTarget: Int
    var lessonNotes: String, masteredAt: Date?, assessments: [AssessmentDTO]
    var planDay: Int? = nil, planTicksRaw: String? = nil, planScoresRaw: String? = nil, usedShortDay: Bool? = nil
}

struct SubjectProgramDTO: Codable { var stageIndex: Int, isFinalRevision: Bool, targetDays: Int, completedAt: Date? }
struct LectureDTO: Codable { var date: Date, subjectName: String, minutes: Int, topic: String, notes: String }
struct AuditDTO: Codable { var date: Date, kind: String, detail: String, reason: String }

struct PaperDTO: Codable {
    var uid: UUID, title: String, date: Date, marks: Double, outOf: Double, minutes: Int, weakAreas: String
    var kindRaw: String, year: Int, paperType: String, questionsDone: Int, questionsTotal: Int, mistakes: String
    var ranOutOfTime: Bool, weakTopicIDs: [UUID]
}

struct SubjectDTO: Codable {
    var name: String, order: Int, baseline: Double, targetGrade: String, confidence: Int, understanding: Int
    var recentMark: Double, weakAreas: String, resources: String, pastPaperExperience: String
    var units: [UnitDTO], papers: [PaperDTO]
    var program: SubjectProgramDTO? = nil
}

struct ProjectMilestoneDTO: Codable { var title: String, minutes: Int, due: Date, order: Int, isDone: Bool }

struct ProjectDTO: Codable {
    var uid: UUID, title: String, details: String, deadline: Date, priorityRaw: Int, kindRaw: String
    var estimatedMinutes: Int, priorMinutes: Int, workedMinutes: Int, isDone: Bool, completedAt: Date?, dependsOn: UUID?
    var milestones: [ProjectMilestoneDTO]
}

struct PlanDTO: Codable { var day: Date, approvedAt: Date, bedtime: Int, isRecoveryDay: Bool, answers: Data? }

struct TaskDTO: Codable {
    var uid: UUID, day: Date, title: String, notes: String, categoryRaw: String, start: Int, end: Int, priorityRaw: Int
    var statusRaw: String, isFixed: Bool, movedTo: Date?, subjectName: String, linkedID: UUID?, part: Int, parts: Int
    var missReason: String
    var lessonID: UUID? = nil
}

struct SessionDTO: Codable {
    var start: Date, plannedMinutes: Int, minutes: Int, categoryRaw: String, title: String, subjectName: String
    var taskID: UUID?, linkedID: UUID?, fromTimer: Bool, distractions: Int
    var uid: UUID? = nil, lessonID: UUID? = nil, studyTypeRaw: String? = nil, notes: String? = nil
}

struct HabitDTO: Codable {
    var title: String, icon: String, order: Int, uid: UUID?, frequencyRaw: String, weeklyTarget: Int, xp: Int
    var reminder: Int, createdAt: Date, days: [Date]
    var daysMask: Int? = nil, anchorDate: Date? = nil, secondReminder: Int? = nil, notes: String? = nil
}

struct WaterDTO: Codable { var date: Date, ml: Int }
struct SleepDTO: Codable { var day: Date, bedtime: Int, wake: Int }
struct SetDTO: Codable { var exercise: String, sets: Int, reps: Int, weightKg: Double, order: Int }

struct WorkoutDTO: Codable {
    var date: Date, title: String, minutes: Int, exercises: String, taskID: UUID?, notes: String, sets: [SetDTO]
}

struct ExerciseDTO: Codable { var name: String, group: String, isCustom: Bool }
struct DayValueDTO: Codable { var day: Date, value: Int }
struct DailyReviewDTO: Codable { var day: Date, rating: Int, blockers: String, wins: String, improve: String }

struct XPDTO: Codable {
    var key: String, date: Date, amount: Int, reasonRaw: String, statRaw: String, note: String
}

struct GoalMilestoneDTO: Codable {
    var uid: UUID, title: String, levelRaw: String, due: Date, minutes: Int, order: Int, isDone: Bool, doneAt: Date?
}

struct CheckInDTO: Codable { var date: Date, progress: Double, note: String }

struct GoalDTO: Codable {
    var uid: UUID, title: String, details: String, categoryRaw: String, startDate: Date, targetDate: Date
    var priorityRaw: Int, statusRaw: String, estimatedHours: Int, notes: String, manualProgress: Double
    var createdAt: Date, completedAt: Date?, milestones: [GoalMilestoneDTO], checkIns: [CheckInDTO]
}

struct ActivityDTO: Codable {
    var uid: UUID, title: String, kindRaw: String, due: Date?, minutes: Int, priorityRaw: Int, customerName: String
    var notes: String, isDone: Bool, doneAt: Date?, createdAt: Date
}

struct CustomerDTO: Codable { var name: String, contact: String, notes: String, nextFollowUp: Date?, createdAt: Date }
struct RevenueDTO: Codable { var date: Date, amount: Double, note: String, sales: Int }

struct BusinessDTO: Codable {
    var name: String, offer: String, stage: String, objective: String, monthlyTarget: String, category: String
    var details: String, notes: String, weeklyHours: Int, currency: String
    var activities: [ActivityDTO], customers: [CustomerDTO], revenue: [RevenueDTO]
}

struct FunDTO: Codable { var start: Date, minutes: Int, kindRaw: String, fromTimer: Bool }

struct SkillDTO: Codable {
    var uid: UUID, name: String, resources: String, lessonsDone: Int, lessonsTotal: Int, projects: String
    var targetDate: Date?, notes: String, createdAt: Date
}

struct AchievementDTO: Codable { var key: String, unlockedAt: Date, coins: Int, seen: Bool }
struct RewardDTO: Codable { var title: String, details: String, cost: Int, createdAt: Date }
struct RedemptionDTO: Codable { var date: Date, title: String, cost: Int }
struct JournalDTO: Codable { var date: Date, title: String, content: String, category: String, tags: String }
struct PeriodReviewDTO: Codable { var key: String, completedAt: Date, notes: String, nextFocus: String }

// MARK: - Export and restore

@MainActor
enum BackupService {
    static func all<T: PersistentModel>(_ type: T.Type, _ context: ModelContext) -> [T] { Records.all(type, in: context) }

    static func lessonDTO(_ u: SyllabusUnit) -> LessonDTO {
        let assessments = u.assessments.map {
            AssessmentDTO(date: $0.date, score: $0.score, outOf: $0.outOf, isFollowUp: $0.isFollowUp, notes: $0.notes)
        }
        return LessonDTO(uid: u.uid, isProgramLesson: u.isProgramLesson, allocatedHours: u.allocatedHours,
                         isPractice: u.isPractice, lessonStatusRaw: u.lessonStatusRaw, theoryDone: u.theoryDone,
                         exercisesDone: u.exercisesDone, mistakesReviewed: u.mistakesReviewed,
                         questionsDone: u.questionsDone, questionsTarget: u.questionsTarget,
                         lessonNotes: u.lessonNotes, masteredAt: u.masteredAt, assessments: assessments,
                         planDay: u.planDay, planTicksRaw: u.planTicksRaw, planScoresRaw: u.planScoresRaw,
                         usedShortDay: u.usedShortDay)
    }

    static func makeBackup(in context: ModelContext) -> BackupFile {
        var file = BackupFile(profile: ProfileDTO(Records.profile(in: context)))
        for reason in XPReason.allCases {
            if let value = UserDefaults.standard.object(forKey: "xp.\(reason.rawValue)") as? Int {
                file.settings["xp.\(reason.rawValue)"] = value
            }
        }
        file.commitments = all(Commitment.self, context).map {
            CommitmentDTO(uid: $0.uid, title: $0.title, categoryRaw: $0.categoryRaw, weekdays: $0.weekdays, date: $0.date,
                          start: $0.start, end: $0.end, travelMinutes: $0.travelMinutes)
        }
        file.subjects = all(Subject.self, context).map { s in
            SubjectDTO(name: s.name, order: s.order, baseline: s.baseline, targetGrade: s.targetGrade, confidence: s.confidence,
                       understanding: s.understanding, recentMark: s.recentMark, weakAreas: s.weakAreas, resources: s.resources,
                       pastPaperExperience: s.pastPaperExperience,
                       units: s.units.map { u in
                           UnitDTO(title: u.title, order: u.order, topics: u.topics.map { t in
                               TopicDTO(uid: t.uid, title: t.title, order: t.order, difficulty: t.difficulty,
                                        understanding: t.understanding, priorityRaw: t.priorityRaw, isCompleted: t.isCompleted,
                                        completedAt: t.completedAt, lastStudied: t.lastStudied, timesRevised: t.timesRevised,
                                        lastRevised: t.lastRevised, nextRevision: t.nextRevision, hadMistakes: t.hadMistakes,
                                        notes: t.notes, statusRaw: t.statusRaw, isImported: t.isImported, accuracy: t.accuracy,
                                        mistakesSince: t.mistakesSince,
                                        subtopics: t.subtopics.map { SubtopicDTO(title: $0.title, order: $0.order, isDone: $0.isDone) })
                           }, lesson: lessonDTO(u))
                       },
                       papers: s.papers.map { p in
                           PaperDTO(uid: p.uid, title: p.title, date: p.date, marks: p.marks, outOf: p.outOf, minutes: p.minutes,
                                    weakAreas: p.weakAreas, kindRaw: p.kindRaw, year: p.year, paperType: p.paperType,
                                    questionsDone: p.questionsDone, questionsTotal: p.questionsTotal, mistakes: p.mistakes,
                                    ranOutOfTime: p.ranOutOfTime, weakTopicIDs: p.weakTopicIDs)
                       },
                       program: SubjectProgramDTO(stageIndex: s.stageIndex, isFinalRevision: s.isFinalRevision,
                                                  targetDays: s.targetDays, completedAt: s.completedAt))
        }
        file.projects = all(Project.self, context).map { p in
            ProjectDTO(uid: p.uid, title: p.title, details: p.details, deadline: p.deadline, priorityRaw: p.priorityRaw,
                       kindRaw: p.kindRaw, estimatedMinutes: p.estimatedMinutes, priorMinutes: p.priorMinutes,
                       workedMinutes: p.workedMinutes, isDone: p.isDone, completedAt: p.completedAt, dependsOn: p.dependsOn,
                       milestones: p.milestones.map {
                           ProjectMilestoneDTO(title: $0.title, minutes: $0.minutes, due: $0.due, order: $0.order, isDone: $0.isDone)
                       })
        }
        file.plans = all(DailyPlan.self, context).map {
            PlanDTO(day: $0.day, approvedAt: $0.approvedAt, bedtime: $0.bedtime, isRecoveryDay: $0.isRecoveryDay, answers: $0.answers)
        }
        file.tasks = all(PlanTask.self, context).map {
            TaskDTO(uid: $0.uid, day: $0.day, title: $0.title, notes: $0.notes, categoryRaw: $0.categoryRaw, start: $0.start,
                    end: $0.end, priorityRaw: $0.priorityRaw, statusRaw: $0.statusRaw, isFixed: $0.isFixed, movedTo: $0.movedTo,
                    subjectName: $0.subjectName, linkedID: $0.linkedID, part: $0.part, parts: $0.parts, missReason: $0.missReason,
                    lessonID: $0.lessonID)
        }
        file.sessions = all(FocusSession.self, context).map {
            SessionDTO(start: $0.start, plannedMinutes: $0.plannedMinutes, minutes: $0.minutes, categoryRaw: $0.categoryRaw,
                       title: $0.title, subjectName: $0.subjectName, taskID: $0.taskID, linkedID: $0.linkedID,
                       fromTimer: $0.fromTimer, distractions: $0.distractions, uid: $0.uid, lessonID: $0.lessonID,
                       studyTypeRaw: $0.studyTypeRaw, notes: $0.notes)
        }
        file.habits = all(Habit.self, context).map {
            HabitDTO(title: $0.title, icon: $0.icon, order: $0.order, uid: $0.uid, frequencyRaw: $0.frequencyRaw,
                     weeklyTarget: $0.weeklyTarget, xp: $0.xp, reminder: $0.reminder, createdAt: $0.createdAt,
                     days: $0.completions.map { $0.day }, daysMask: $0.daysMask, anchorDate: $0.anchorDate,
                     secondReminder: $0.secondReminder, notes: $0.notes)
        }
        file.water = all(HydrationEntry.self, context).map { WaterDTO(date: $0.date, ml: $0.ml) }
        file.sleep = all(SleepRecord.self, context).map { SleepDTO(day: $0.day, bedtime: $0.bedtime, wake: $0.wake) }
        file.workouts = all(Workout.self, context).map { w in
            WorkoutDTO(date: w.date, title: w.title, minutes: w.minutes, exercises: w.exercises, taskID: w.taskID, notes: w.notes,
                       sets: w.sets.map { SetDTO(exercise: $0.exercise, sets: $0.sets, reps: $0.reps, weightKg: $0.weightKg, order: $0.order) })
        }
        file.exercises = all(Exercise.self, context).map { ExerciseDTO(name: $0.name, group: $0.group, isCustom: $0.isCustom) }
        file.screenTime = all(ScreenTimeRecord.self, context).map { DayValueDTO(day: $0.day, value: $0.minutes) }
        file.dailyReviews = all(DailyReview.self, context).map {
            DailyReviewDTO(day: $0.day, rating: $0.rating, blockers: $0.blockers, wins: $0.wins, improve: $0.improve)
        }
        file.xp = all(XPTransaction.self, context).map {
            XPDTO(key: $0.key, date: $0.date, amount: $0.amount, reasonRaw: $0.reasonRaw, statRaw: $0.statRaw, note: $0.note)
        }
        file.scores = all(ScoreSnapshot.self, context).map { DayValueDTO(day: $0.day, value: $0.value) }
        file.readiness = all(ReadinessSnapshot.self, context).map { DayValueDTO(day: $0.day, value: $0.value) }
        file.goals = all(LongTermGoal.self, context).map { g in
            GoalDTO(uid: g.uid, title: g.title, details: g.details, categoryRaw: g.categoryRaw, startDate: g.startDate,
                    targetDate: g.targetDate, priorityRaw: g.priorityRaw, statusRaw: g.statusRaw, estimatedHours: g.estimatedHours,
                    notes: g.notes, manualProgress: g.manualProgress, createdAt: g.createdAt, completedAt: g.completedAt,
                    milestones: g.milestones.map {
                        GoalMilestoneDTO(uid: $0.uid, title: $0.title, levelRaw: $0.levelRaw, due: $0.due, minutes: $0.minutes,
                                         order: $0.order, isDone: $0.isDone, doneAt: $0.doneAt)
                    },
                    checkIns: g.checkIns.map { CheckInDTO(date: $0.date, progress: $0.progress, note: $0.note) })
        }
        file.businesses = all(Business.self, context).map { b in
            BusinessDTO(name: b.name, offer: b.offer, stage: b.stage, objective: b.objective, monthlyTarget: b.monthlyTarget,
                        category: b.category, details: b.details, notes: b.notes, weeklyHours: b.weeklyHours, currency: b.currency,
                        activities: b.activities.map {
                            ActivityDTO(uid: $0.uid, title: $0.title, kindRaw: $0.kindRaw, due: $0.due, minutes: $0.minutes,
                                        priorityRaw: $0.priorityRaw, customerName: $0.customerName, notes: $0.notes,
                                        isDone: $0.isDone, doneAt: $0.doneAt, createdAt: $0.createdAt)
                        },
                        customers: b.customers.map {
                            CustomerDTO(name: $0.name, contact: $0.contact, notes: $0.notes, nextFollowUp: $0.nextFollowUp, createdAt: $0.createdAt)
                        },
                        revenue: b.revenue.map { RevenueDTO(date: $0.date, amount: $0.amount, note: $0.note, sales: $0.sales) })
        }
        file.entertainment = all(EntertainmentSession.self, context).map {
            FunDTO(start: $0.start, minutes: $0.minutes, kindRaw: $0.kindRaw, fromTimer: $0.fromTimer)
        }
        file.skills = all(Skill.self, context).map {
            SkillDTO(uid: $0.uid, name: $0.name, resources: $0.resources, lessonsDone: $0.lessonsDone, lessonsTotal: $0.lessonsTotal,
                     projects: $0.projects, targetDate: $0.targetDate, notes: $0.notes, createdAt: $0.createdAt)
        }
        file.achievements = all(Achievement.self, context).map {
            AchievementDTO(key: $0.key, unlockedAt: $0.unlockedAt, coins: $0.coins, seen: $0.seen)
        }
        file.rewards = all(Reward.self, context).map { RewardDTO(title: $0.title, details: $0.details, cost: $0.cost, createdAt: $0.createdAt) }
        file.redemptions = all(RewardRedemption.self, context).map { RedemptionDTO(date: $0.date, title: $0.title, cost: $0.cost) }
        file.journal = all(JournalEntry.self, context).map {
            JournalDTO(date: $0.date, title: $0.title, content: $0.content, category: $0.category, tags: $0.tags)
        }
        file.periodReviews = all(PeriodReview.self, context).map {
            PeriodReviewDTO(key: $0.key, completedAt: $0.completedAt, notes: $0.notes, nextFocus: $0.nextFocus)
        }
        file.lectures = all(LectureRecord.self, context).map {
            LectureDTO(date: $0.date, subjectName: $0.subjectName, minutes: $0.minutes, topic: $0.topic, notes: $0.notes)
        }
        file.audit = all(AuditEntry.self, context).map { AuditDTO(date: $0.date, kind: $0.kind, detail: $0.detail, reason: $0.reason) }
        file.upkeep = all(UpkeepLog.self, context).map { UpkeepDTO(targetID: $0.targetID, date: $0.date, note: $0.note) }
        return file
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Writes the backup to a temporary file for sharing or saving to Files.
    static func exportFile(in context: ModelContext) throws -> URL {
        let data = try encoder().encode(makeBackup(in: context))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("LifeReset365 backup \(Date.now.dayKey).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func read(_ url: URL) throws -> BackupFile {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = try decoder().decode(BackupFile.self, from: Data(contentsOf: url))
        guard file.format == "LifeReset365" else { throw CocoaError(.fileReadCorruptFile) }
        return file
    }

    // MARK: Restore

    /// Removes every record of a type.
    static func wipe<T: PersistentModel>(_ type: T.Type, _ context: ModelContext) {
        for item in all(type, context) { context.delete(item) }
        try? context.save()
    }

    static func wipeEverything(_ context: ModelContext) {
        wipe(Subject.self, context); wipe(SyllabusUnit.self, context); wipe(SyllabusTopic.self, context)
        wipe(Subtopic.self, context); wipe(PastPaper.self, context)
        wipe(Project.self, context); wipe(ProjectMilestone.self, context)
        wipe(LongTermGoal.self, context); wipe(GoalMilestone.self, context); wipe(GoalCheckIn.self, context)
        wipe(Business.self, context); wipe(BusinessActivity.self, context); wipe(Customer.self, context); wipe(RevenueEntry.self, context)
        wipe(Habit.self, context); wipe(HabitCompletion.self, context)
        wipe(Workout.self, context); wipe(ExerciseSet.self, context); wipe(Exercise.self, context)
        wipe(Commitment.self, context); wipe(DailyPlan.self, context); wipe(PlanTask.self, context); wipe(FocusSession.self, context)
        wipe(HydrationEntry.self, context); wipe(SleepRecord.self, context); wipe(ScreenTimeRecord.self, context)
        wipe(DailyReview.self, context); wipe(XPTransaction.self, context); wipe(ScoreSnapshot.self, context)
        wipe(ReadinessSnapshot.self, context); wipe(EntertainmentSession.self, context); wipe(Skill.self, context)
        wipe(Achievement.self, context); wipe(Reward.self, context); wipe(RewardRedemption.self, context)
        wipe(JournalEntry.self, context); wipe(PeriodReview.self, context)
        wipe(LessonAssessment.self, context); wipe(LectureRecord.self, context); wipe(AuditEntry.self, context)
        wipe(UpkeepLog.self, context)
    }

    static func restore(_ file: BackupFile, in context: ModelContext) {
        wipeEverything(context)
        file.profile.apply(to: Records.profile(in: context))
        for (key, value) in file.settings { UserDefaults.standard.set(value, forKey: key) }

        for c in file.commitments {
            let item = Commitment(title: c.title, category: TaskCategory(rawValue: c.categoryRaw) ?? .lesson, weekdays: c.weekdays,
                                  date: c.date, start: c.start, end: c.end, travelMinutes: c.travelMinutes)
            item.uid = c.uid
            context.insert(item)
        }
        for s in file.subjects {
            let subject = Subject(name: s.name, order: s.order)
            subject.baseline = s.baseline; subject.targetGrade = s.targetGrade; subject.confidence = s.confidence
            subject.understanding = s.understanding; subject.recentMark = s.recentMark; subject.weakAreas = s.weakAreas
            subject.resources = s.resources; subject.pastPaperExperience = s.pastPaperExperience
            if let program = s.program {
                subject.stageIndex = program.stageIndex; subject.isFinalRevision = program.isFinalRevision
                subject.targetDays = program.targetDays; subject.completedAt = program.completedAt
            }
            context.insert(subject)
            for u in s.units {
                let unit = SyllabusUnit(title: u.title, order: u.order)
                if let l = u.lesson {
                    unit.uid = l.uid; unit.isProgramLesson = l.isProgramLesson; unit.allocatedHours = l.allocatedHours
                    unit.isPractice = l.isPractice; unit.lessonStatusRaw = l.lessonStatusRaw; unit.theoryDone = l.theoryDone
                    unit.exercisesDone = l.exercisesDone; unit.mistakesReviewed = l.mistakesReviewed
                    unit.questionsDone = l.questionsDone; unit.questionsTarget = l.questionsTarget
                    unit.lessonNotes = l.lessonNotes; unit.masteredAt = l.masteredAt
                    unit.planDay = l.planDay ?? 0; unit.planTicksRaw = l.planTicksRaw ?? ""
                    unit.planScoresRaw = l.planScoresRaw ?? ""; unit.usedShortDay = l.usedShortDay ?? false
                }
                context.insert(unit)
                unit.subject = subject
                for a in u.lesson?.assessments ?? [] {
                    let item = LessonAssessment(date: a.date, score: a.score, outOf: a.outOf, isFollowUp: a.isFollowUp, notes: a.notes)
                    context.insert(item)
                    item.unit = unit
                }
                for t in u.topics {
                    let topic = SyllabusTopic(title: t.title, order: t.order)
                    topic.uid = t.uid; topic.difficulty = t.difficulty; topic.understanding = t.understanding
                    topic.priorityRaw = t.priorityRaw; topic.isCompleted = t.isCompleted; topic.completedAt = t.completedAt
                    topic.lastStudied = t.lastStudied; topic.timesRevised = t.timesRevised; topic.lastRevised = t.lastRevised
                    topic.nextRevision = t.nextRevision; topic.hadMistakes = t.hadMistakes; topic.notes = t.notes
                    topic.statusRaw = t.statusRaw; topic.isImported = t.isImported; topic.accuracy = t.accuracy
                    topic.mistakesSince = t.mistakesSince
                    context.insert(topic)
                    topic.unit = unit
                    for st in t.subtopics {
                        let sub = Subtopic(title: st.title, order: st.order)
                        sub.isDone = st.isDone
                        context.insert(sub)
                        sub.topic = topic
                    }
                }
            }
            for p in s.papers {
                let paper = PastPaper(title: p.title, date: p.date, marks: p.marks, outOf: p.outOf, minutes: p.minutes, weakAreas: p.weakAreas)
                paper.uid = p.uid; paper.kindRaw = p.kindRaw; paper.year = p.year; paper.paperType = p.paperType
                paper.questionsDone = p.questionsDone; paper.questionsTotal = p.questionsTotal; paper.mistakes = p.mistakes
                paper.ranOutOfTime = p.ranOutOfTime; paper.weakTopicIDs = p.weakTopicIDs
                context.insert(paper)
                paper.subject = subject
            }
        }
        for p in file.projects {
            let project = Project(title: p.title, deadline: p.deadline, estimatedMinutes: p.estimatedMinutes)
            project.uid = p.uid; project.details = p.details; project.priorityRaw = p.priorityRaw; project.kindRaw = p.kindRaw
            project.priorMinutes = p.priorMinutes; project.workedMinutes = p.workedMinutes; project.isDone = p.isDone
            project.completedAt = p.completedAt; project.dependsOn = p.dependsOn
            context.insert(project)
            for m in p.milestones {
                let milestone = ProjectMilestone(title: m.title, minutes: m.minutes, due: m.due, order: m.order)
                milestone.isDone = m.isDone
                context.insert(milestone)
                milestone.project = project
            }
        }
        for p in file.plans {
            let plan = DailyPlan(day: p.day, bedtime: p.bedtime, isRecoveryDay: p.isRecoveryDay, answers: p.answers)
            plan.approvedAt = p.approvedAt
            context.insert(plan)
        }
        for t in file.tasks {
            let task = PlanTask(day: t.day, title: t.title, category: TaskCategory(rawValue: t.categoryRaw) ?? .personal,
                                start: t.start, end: t.end)
            task.uid = t.uid; task.notes = t.notes; task.priorityRaw = t.priorityRaw; task.statusRaw = t.statusRaw
            task.isFixed = t.isFixed; task.movedTo = t.movedTo; task.subjectName = t.subjectName; task.linkedID = t.linkedID
            task.part = t.part; task.parts = t.parts; task.missReason = t.missReason; task.lessonID = t.lessonID
            context.insert(task)
        }
        for s in file.sessions {
            let session = FocusSession(start: s.start, plannedMinutes: s.plannedMinutes, minutes: s.minutes,
                                       category: TaskCategory(rawValue: s.categoryRaw) ?? .study, title: s.title)
            session.subjectName = s.subjectName; session.taskID = s.taskID; session.linkedID = s.linkedID
            session.fromTimer = s.fromTimer; session.distractions = s.distractions
            session.uid = s.uid; session.lessonID = s.lessonID
            session.studyTypeRaw = s.studyTypeRaw ?? ""; session.notes = s.notes ?? ""
            context.insert(session)
        }
        for h in file.habits {
            let habit = Habit(title: h.title, icon: h.icon, order: h.order)
            habit.uid = h.uid ?? UUID(); habit.frequencyRaw = h.frequencyRaw; habit.weeklyTarget = h.weeklyTarget
            habit.xp = h.xp; habit.reminder = h.reminder; habit.createdAt = h.createdAt
            habit.daysMask = h.daysMask ?? 0; habit.anchorDate = h.anchorDate
            habit.secondReminder = h.secondReminder ?? -1; habit.notes = h.notes ?? ""
            context.insert(habit)
            for day in Set(h.days) {
                let completion = HabitCompletion(day: day)
                context.insert(completion)
                completion.habit = habit
            }
        }
        for w in file.water {
            let entry = HydrationEntry(ml: w.ml)
            entry.date = w.date
            context.insert(entry)
        }
        for s in file.sleep { context.insert(SleepRecord(day: s.day, bedtime: s.bedtime, wake: s.wake)) }
        for w in file.workouts {
            let workout = Workout(date: w.date, title: w.title, minutes: w.minutes, exercises: w.exercises)
            workout.taskID = w.taskID; workout.notes = w.notes
            context.insert(workout)
            for s in w.sets {
                let item = ExerciseSet(exercise: s.exercise, sets: s.sets, reps: s.reps, weightKg: s.weightKg, order: s.order)
                context.insert(item)
                item.workout = workout
            }
        }
        for e in file.exercises { context.insert(Exercise(name: e.name, group: e.group, isCustom: e.isCustom)) }
        for s in file.screenTime { context.insert(ScreenTimeRecord(day: s.day, minutes: s.value)) }
        for r in file.dailyReviews {
            let review = DailyReview(day: r.day)
            review.rating = r.rating; review.blockers = r.blockers; review.wins = r.wins; review.improve = r.improve
            context.insert(review)
        }
        for x in file.xp {
            context.insert(XPTransaction(key: x.key, date: x.date, amount: x.amount,
                                         reason: XPReason(rawValue: x.reasonRaw) ?? .scheduledTask,
                                         stat: CharacterStat(rawValue: x.statRaw) ?? .discipline, note: x.note))
        }
        for s in file.scores { context.insert(ScoreSnapshot(day: s.day, value: s.value)) }
        for s in file.readiness { context.insert(ReadinessSnapshot(day: s.day, value: s.value)) }
        for g in file.goals {
            let goal = LongTermGoal(title: g.title, category: GoalCategory(rawValue: g.categoryRaw) ?? .personal, targetDate: g.targetDate)
            goal.uid = g.uid; goal.details = g.details; goal.startDate = g.startDate; goal.priorityRaw = g.priorityRaw
            goal.statusRaw = g.statusRaw; goal.estimatedHours = g.estimatedHours; goal.notes = g.notes
            goal.manualProgress = g.manualProgress; goal.createdAt = g.createdAt; goal.completedAt = g.completedAt
            context.insert(goal)
            for m in g.milestones {
                let milestone = GoalMilestone(title: m.title, level: MilestoneLevel(rawValue: m.levelRaw) ?? .month, due: m.due,
                                              minutes: m.minutes, order: m.order)
                milestone.uid = m.uid; milestone.isDone = m.isDone; milestone.doneAt = m.doneAt
                context.insert(milestone)
                milestone.goal = goal
            }
            for c in g.checkIns {
                let item = GoalCheckIn(progress: c.progress, note: c.note)
                item.date = c.date
                context.insert(item)
                item.goal = goal
            }
        }
        for b in file.businesses {
            let business = Business(name: b.name)
            business.offer = b.offer; business.stage = b.stage; business.objective = b.objective
            business.monthlyTarget = b.monthlyTarget; business.category = b.category; business.details = b.details
            business.notes = b.notes; business.weeklyHours = b.weeklyHours; business.currency = b.currency
            context.insert(business)
            for a in b.activities {
                let activity = BusinessActivity(title: a.title, kind: ActivityKind(rawValue: a.kindRaw) ?? .task, due: a.due, minutes: a.minutes)
                activity.uid = a.uid; activity.priorityRaw = a.priorityRaw; activity.customerName = a.customerName
                activity.notes = a.notes; activity.isDone = a.isDone; activity.doneAt = a.doneAt; activity.createdAt = a.createdAt
                context.insert(activity)
                activity.business = business
            }
            for c in b.customers {
                let customer = Customer(name: c.name)
                customer.contact = c.contact; customer.notes = c.notes; customer.nextFollowUp = c.nextFollowUp
                customer.createdAt = c.createdAt
                context.insert(customer)
                customer.business = business
            }
            for r in b.revenue {
                let entry = RevenueEntry(date: r.date, amount: r.amount, note: r.note, sales: r.sales)
                context.insert(entry)
                entry.business = business
            }
        }
        for f in file.entertainment {
            context.insert(EntertainmentSession(start: f.start, minutes: f.minutes,
                                                kind: EntertainmentKind(rawValue: f.kindRaw) ?? .other, fromTimer: f.fromTimer))
        }
        for s in file.skills {
            let skill = Skill(name: s.name)
            skill.uid = s.uid; skill.resources = s.resources; skill.lessonsDone = s.lessonsDone
            skill.lessonsTotal = s.lessonsTotal; skill.projects = s.projects; skill.targetDate = s.targetDate
            skill.notes = s.notes; skill.createdAt = s.createdAt
            context.insert(skill)
        }
        for a in file.achievements {
            let item = Achievement(key: a.key, coins: a.coins)
            item.unlockedAt = a.unlockedAt
            item.seen = true
            context.insert(item)
        }
        for r in file.rewards {
            let item = Reward(title: r.title, details: r.details, cost: r.cost)
            item.createdAt = r.createdAt
            context.insert(item)
        }
        for r in file.redemptions {
            let item = RewardRedemption(title: r.title, cost: r.cost)
            item.date = r.date
            context.insert(item)
        }
        for j in file.journal {
            let entry = JournalEntry(date: j.date)
            entry.title = j.title; entry.content = j.content; entry.category = j.category; entry.tags = j.tags
            context.insert(entry)
        }
        for r in file.periodReviews {
            let review = PeriodReview(key: r.key)
            review.completedAt = r.completedAt; review.notes = r.notes; review.nextFocus = r.nextFocus
            context.insert(review)
        }
        for l in file.lectures ?? [] {
            context.insert(LectureRecord(date: l.date, subjectName: l.subjectName, minutes: l.minutes, topic: l.topic, notes: l.notes))
        }
        for u in file.upkeep ?? [] {
            context.insert(UpkeepLog(targetID: u.targetID, date: u.date, note: u.note))
        }
        for a in file.audit ?? [] {
            let entry = AuditEntry(kind: a.kind, detail: a.detail, reason: a.reason)
            entry.date = a.date
            context.insert(entry)
        }
        try? context.save()
        // Backups from before version 0.3 have no programme yet.
        Migration.run(in: context)
        if Records.profile(in: context).configVersion >= 3 { Program.install(in: context) }
        // No level-up celebration for XP that was already earned.
        let restoredXP = file.xp.reduce(0) { $0 + $1.amount }
        UserDefaults.standard.set(Levels.info(xp: restoredXP).index, forKey: "celebration.level")
        Reminders.rebuild(in: context)
    }
}
