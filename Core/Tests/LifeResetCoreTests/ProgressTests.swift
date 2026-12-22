import XCTest
@testable import LifeResetCore

final class ProgressTests: XCTestCase {

    func testSixThousandHoursFromTodayIsFlagged() {
        // 579 days from 22 Dec 2026 to 23 Jul 2028, nothing logged yet.
        let report = StudyHourPlanner.report(doneMinutes: 0, goalHours: 6000, daysLeft: 579)
        XCTAssertEqual(report.requiredPerDay ?? 0, 10.36, accuracy: 0.01)
        XCTAssertEqual(report.level, .unrealistic)
        XCTAssertEqual(report.sustainableGoal, 2800)
    }

    func testHourTargetLevels() {
        XCTAssertEqual(StudyHourPlanner.report(doneMinutes: 6000 * 60, goalHours: 6000, daysLeft: 10).level, .reached)
        XCTAssertEqual(StudyHourPlanner.report(doneMinutes: 0, goalHours: 300, daysLeft: 100).level, .comfortable)
        XCTAssertEqual(StudyHourPlanner.report(doneMinutes: 0, goalHours: 500, daysLeft: 100).level, .demanding)
        XCTAssertEqual(StudyHourPlanner.report(doneMinutes: 0, goalHours: 10, daysLeft: 0).level, .noTimeLeft)
        XCTAssertNil(StudyHourPlanner.report(doneMinutes: 0, goalHours: 10, daysLeft: 0).requiredPerDay)
    }

    func testReadinessUsesOnlyRecordedParts() {
        XCTAssertNil(Readiness.score(ReadinessInput()))
        XCTAssertEqual(Readiness.score(ReadinessInput(mocks: 0.8)), 80)
        XCTAssertEqual(Readiness.score(ReadinessInput(syllabus: 1, mocks: 0.5)), 72)
        XCTAssertEqual(Readiness.parts(ReadinessInput()).reduce(0) { $0 + $1.weight }, 1, accuracy: 0.0001)
    }

    func testStreaks() {
        let days: Set<Int> = [1, 2, 3, 7, 8, 9, 10]
        XCTAssertEqual(Streak.current(days: days, today: 10), 4)
        XCTAssertEqual(Streak.current(days: days, today: 11), 4)
        XCTAssertEqual(Streak.current(days: days, today: 12), 0)
        XCTAssertEqual(Streak.longest(days: days), 4)
        XCTAssertEqual(Streak.longest(days: []), 0)
    }

    func testAchievementsFollowRecordedActivityOnly() {
        XCTAssertTrue(AchievementCatalog.earned(AchievementStats()).isEmpty)
        var stats = AchievementStats()
        stats.studyMinutes = 520 * 60
        stats.bestGymWeek = 4
        let earned = AchievementCatalog.earned(stats)
        XCTAssertEqual(earned, ["hours-100", "hours-500", "gym-4"])
        XCTAssertEqual(Set(AchievementCatalog.all.map { $0.id }).count, AchievementCatalog.all.count)
        XCTAssertTrue(earned.allSatisfy { AchievementCatalog.definition($0) != nil })
    }

    func testCoins() {
        XCTAssertEqual(Coins.balance(xp: 1234, achievementCoins: 50, spent: 100), 73)
        XCTAssertEqual(Coins.balance(xp: 0, achievementCoins: 0, spent: 40), 0)
    }
}
