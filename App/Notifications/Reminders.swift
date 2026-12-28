import Foundation
import LifeResetCore
import SwiftData
import UserNotifications

/// Local notifications only. Nothing leaves the phone.
@MainActor
enum Reminders {

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Clears everything pending and adds it again from the database.
    static func rebuild(in context: ModelContext) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let profile = Records.profile(in: context)
        guard profile.remindersOn, profile.onboardingDone else { return }

        var requests: [UNNotificationRequest] = []

        requests.append(daily("plan", at: profile.planningReminder, title: "Review today, plan tomorrow",
                              body: "A short evening review, then tomorrow's plan. Most answers are already filled in."))
        requests.append(daily("winddown", at: profile.bedtime - 30, title: "Time to wind down",
                              body: "Bedtime is \(DayTime.text(profile.bedtime)). Put the phone away after this."))
        requests.append(daily("morning", at: profile.wake + 10, title: "Good morning",
                              body: "Log last night's sleep and check today's plan."))
        if profile.waterReminders {
            for hour in [10, 13, 16, 18] {
                requests.append(daily("water-\(hour)", at: hour * 60, title: "Water",
                                      body: "Have a glass and log it."))
            }
        }

        // Habits come first: the Fin & Min and derma stamp reminders must never be crowded out.
        var habitRequests: [UNNotificationRequest] = []
        for habit in Records.all(Habit.self, in: context) {
            let id = "habit-\(habit.uid?.uuidString ?? habit.title)"
            let times = [habit.reminder, habit.secondReminder].filter { $0 >= 0 }
            for (index, time) in times.enumerated() {
                let key = "\(id)-\(index)"
                let body = "Tick it off in Lifestyle when it's done."
                switch habit.frequency {
                case .daily, .weekly:
                    habitRequests.append(daily(key, at: time, title: habit.title, body: body))
                case .days:
                    for weekday in Weekdays.all where Weekdays.contains(habit.daysMask, weekday: weekday) {
                        habitRequests.append(weekly("\(key)-\(weekday)", weekday: weekday, at: time, title: habit.title, body: body))
                    }
                case .fortnightly:
                    // iOS can't repeat every 14 days, so the next few are added one by one and topped up on each launch.
                    var day = habit.nextDue() ?? Date.now.startOfDay
                    for number in 0..<4 {
                        if let request = once("\(key)-\(number)", at: day.addingTimeInterval(TimeInterval(time * 60)),
                                              title: habit.title, body: "Due today. " + body) {
                            habitRequests.append(request)
                        }
                        day = day.adding(days: 14)
                    }
                }
            }
        }
        requests.insert(contentsOf: habitRequests, at: 0)
        if profile.reviewReminders {
            requests.append(UNNotificationRequest(
                identifier: "weekly-review", content: content("Weekly review", "See how the week went and what to focus on next."),
                trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 19, minute: 0, weekday: 1), repeats: true)))
            requests.append(UNNotificationRequest(
                identifier: "monthly-review", content: content("Monthly review", "Check last month against your roadmap."),
                trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 19, minute: 0), repeats: true)))
        }
        for goal in Records.all(LongTermGoal.self, in: context) where goal.status == .active {
            for milestone in goal.milestones where !milestone.isDone && milestone.due < Date.now.adding(days: 14) {
                let when = milestone.due.startOfDay.adding(days: -1).addingTimeInterval(18 * 3600)
                if let request = once("milestone-\(milestone.uid)", at: when, title: "Goal step due tomorrow",
                                      body: "\(milestone.title) (\(goal.title))") {
                    requests.append(request)
                }
            }
        }

        let today = Date.now.startOfDay
        for day in [today, today.adding(days: 1)] {
            for task in Records.tasks(on: day, in: context)
            where task.status == .planned && task.isTrackable && task.part == 1 {
                if let request = once("task-\(task.uid)", at: task.startDate().addingTimeInterval(-300),
                                      title: task.title, body: "Starts at \(DayTime.text(task.start)).") {
                    requests.append(request)
                }
            }
        }

        for project in Records.all(Project.self, in: context).filter({ !$0.isDone })
            .sorted(by: { $0.deadline < $1.deadline }).prefix(6) {
            let left = project.deadline.days(since: today)
            let enabled = ProjectAlerts.enabled
            for offset in ProjectPlanner.alertOffsets(daysUntilDeadline: left) where enabled.contains(offset) {
                let when = project.deadline.startOfDay.adding(days: -offset).addingTimeInterval(8 * 3600)
                let due = offset == 0 ? "today" : offset == 1 ? "tomorrow" : "in \(offset) days"
                if let request = once("project-\(project.uid)-\(offset)", at: when,
                                      title: "\(project.title) is due \(due)",
                                      body: "\(DayTime.duration(project.remainingMinutes)) of work left.") {
                    requests.append(request)
                }
            }
        }

        // iOS keeps at most 64 pending notifications per app.
        for request in requests.prefix(60) { center.add(request) }
    }

    private static func content(_ title: String, _ body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        return content
    }

    private static func daily(_ id: String, at minutes: Int, title: String, body: String) -> UNNotificationRequest {
        let time = ((minutes % DayTime.day) + DayTime.day) % DayTime.day
        let parts = DateComponents(hour: time / 60, minute: time % 60)
        return UNNotificationRequest(identifier: id, content: content(title, body),
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: true))
    }

    private static func weekly(_ id: String, weekday: Int, at minutes: Int, title: String, body: String) -> UNNotificationRequest {
        let time = ((minutes % DayTime.day) + DayTime.day) % DayTime.day
        let parts = DateComponents(hour: time / 60, minute: time % 60, weekday: weekday)
        return UNNotificationRequest(identifier: id, content: content(title, body),
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: true))
    }

    private static func once(_ id: String, at date: Date, title: String, body: String) -> UNNotificationRequest? {
        guard date > .now else { return nil }
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return UNNotificationRequest(identifier: id, content: content(title, body),
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }
}

/// Which deadline alerts to send: days before the deadline, 0 meaning on the day.
enum ProjectAlerts {
    static let key = "reminders.projectAlerts"
    static let all = [7, 3, 1, 0]

    static var enabled: Set<Int> {
        guard let stored = UserDefaults.standard.string(forKey: key) else { return Set(all) }
        return Set(stored.split(separator: ",").compactMap { Int($0) })
    }

    static func set(_ offset: Int, on: Bool) {
        var current = enabled
        if on { current.insert(offset) } else { current.remove(offset) }
        UserDefaults.standard.set(current.sorted().map(String.init).joined(separator: ","), forKey: key)
    }

    static func label(_ offset: Int) -> String {
        offset == 0 ? "On the deadline" : offset == 1 ? "1 day before" : "\(offset) days before"
    }
}
