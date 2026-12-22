import Foundation
import LifeResetCore
import SwiftData

@MainActor
enum Records {
    static func all<T: PersistentModel>(_ type: T.Type, in context: ModelContext) -> [T] {
        (try? context.fetch(FetchDescriptor<T>())) ?? []
    }

    static func profile(in context: ModelContext) -> UserProfile {
        if let existing = all(UserProfile.self, in: context).first { return existing }
        let profile = UserProfile()
        context.insert(profile)
        return profile
    }

    static func tasks(on day: Date, in context: ModelContext) -> [PlanTask] {
        let target = day.startOfDay
        let descriptor = FetchDescriptor<PlanTask>(
            predicate: #Predicate { $0.day == target }, sortBy: [SortDescriptor(\.start)])
        return (try? context.fetch(descriptor)) ?? []
    }

    static func sessions(on day: Date, in context: ModelContext) -> [FocusSession] {
        let from = day.startOfDay
        let to = from.adding(days: 1)
        let descriptor = FetchDescriptor<FocusSession>(predicate: #Predicate { $0.start >= from && $0.start < to })
        return (try? context.fetch(descriptor)) ?? []
    }
}

/// Every award has a key naming what earned it, so nothing is paid twice,
/// and undoing the action takes the XP back.
@MainActor
enum XP {
    static func amount(for reason: XPReason) -> Int {
        UserDefaults.standard.object(forKey: "xp.\(reason.rawValue)") as? Int ?? reason.defaultXP
    }

    static func setAmount(_ value: Int, for reason: XPReason) {
        UserDefaults.standard.set(value, forKey: "xp.\(reason.rawValue)")
    }

    static func find(_ key: String, in context: ModelContext) -> XPTransaction? {
        let descriptor = FetchDescriptor<XPTransaction>(predicate: #Predicate { $0.key == key })
        return (try? context.fetch(descriptor))?.first
    }

    static func award(_ reason: XPReason, key: String, note: String = "", date: Date = .now,
                      stat: CharacterStat? = nil, amount custom: Int? = nil, in context: ModelContext) {
        guard find(key, in: context) == nil else { return }
        let value = custom ?? amount(for: reason)
        guard value > 0 else { return }
        context.insert(XPTransaction(key: key, date: date, amount: value, reason: reason,
                                     stat: stat ?? reason.stat, note: note))
        Feedback.play(.xp)
    }

    static func revoke(_ key: String, in context: ModelContext) {
        if let transaction = find(key, in: context) { context.delete(transaction) }
    }

    /// Pays one award per 45 minutes worked that day, up to 8 hours in total, and takes
    /// awards back if sessions were removed.
    static func syncFocus(on day: Date, in context: ModelContext) {
        let sessions = Records.sessions(on: day, in: context)
        let academic = sessions.filter { $0.category.isAcademic }.reduce(0) { $0 + $1.minutes }
        let other = sessions.filter { !$0.category.isAcademic }.reduce(0) { $0 + $1.minutes }
        let academicUnits = Levels.focusUnits(minutesToday: academic, alreadyPaid: 0)
        let limit = Levels.maxRewardedFocusMinutes / 45
        let otherUnits = min(Levels.focusUnits(minutesToday: other, alreadyPaid: 0), limit - academicUnits)

        for (group, units, stat) in [("study", academicUnits, CharacterStat.intelligence),
                                     ("work", otherUnits, CharacterStat.entrepreneur)] {
            for index in 1...limit {
                let key = "focus-\(day.dayKey)-\(group)-\(index)"
                if index <= units {
                    award(.focusSession, key: key, date: day, stat: stat, in: context)
                } else {
                    revoke(key, in: context)
                }
            }
        }
    }

    static func total(_ transactions: [XPTransaction], since date: Date? = nil) -> Int {
        transactions.filter { date == nil || $0.date >= date! }.reduce(0) { $0 + $1.amount }
    }
}
