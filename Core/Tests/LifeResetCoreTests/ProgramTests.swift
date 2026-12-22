import XCTest
@testable import LifeResetCore

final class ProgramTests: XCTestCase {

    func testBudgetMatchesTheSpec() {
        XCTAssertEqual(StudyProgram.stages.map { $0.subject },
                       ["Combined Mathematics", "Physics", "ICT", "Final Revision"])
        XCTAssertEqual(StudyProgram.stages.map { $0.hours }, [650, 1250, 900, 2200])
        XCTAssertEqual(StudyProgram.totalHours, 5000)
        XCTAssertEqual(StudyProgram.stages[0].targetDays, 90)
        XCTAssertEqual(StudyProgram.stages.map { $0.lessons.count }, [13, 13, 16, 6])
    }

    func testLessonNamesAreUniqueWithinEachSubject() {
        for stage in StudyProgram.stages {
            XCTAssertEqual(Set(stage.lessons.map { $0.name }).count, stage.lessons.count, stage.subject)
        }
    }

    func testMathsNinetyDayPace() {
        let budget = HourBudget(allocated: 650, spent: 0)
        XCTAssertEqual(budget.perDay(days: 90) ?? 0, 7.22, accuracy: 0.01)
        XCTAssertNil(HourBudget(allocated: 10, spent: 12).perDay(days: 5))
        XCTAssertEqual(HourBudget(allocated: 10, spent: 12).remaining, -2)
    }

    private func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: Date(timeIntervalSince1970: 1_800_000_000))!
    }

    func testMasteryNeedsEveryStepIncludingARetentionCheck() {
        var assessments = [AssessmentRecord(percent: 85, date: day(0), isFollowUp: false)]
        var check = Mastery.check(theoryDone: true, exercisesDone: true, mistakesReviewed: true, assessments: assessments)
        XCTAssertFalse(check.isMastered)

        // A follow-up too soon does not count.
        assessments.append(AssessmentRecord(percent: 90, date: day(3), isFollowUp: true))
        check = Mastery.check(theoryDone: true, exercisesDone: true, mistakesReviewed: true, assessments: assessments)
        XCTAssertFalse(check.isMastered)

        assessments.append(AssessmentRecord(percent: 82, date: day(8), isFollowUp: true))
        check = Mastery.check(theoryDone: true, exercisesDone: true, mistakesReviewed: true, assessments: assessments)
        XCTAssertTrue(check.isMastered)

        check = Mastery.check(theoryDone: true, exercisesDone: false, mistakesReviewed: true, assessments: assessments)
        XCTAssertFalse(check.isMastered)
    }

    func testFailingAnAssessmentMeansNeedsRevision() {
        XCTAssertEqual(Mastery.status(after: 79, current: .practising), .needsRevision)
        XCTAssertEqual(Mastery.status(after: 79, current: .completed), .needsRevision)
        XCTAssertEqual(Mastery.status(after: 80, current: .learning), .practising)
        XCTAssertEqual(Mastery.status(after: 95, current: .completed), .completed)
        let check = Mastery.check(theoryDone: true, exercisesDone: true, mistakesReviewed: true, assessments: [
            AssessmentRecord(percent: 90, date: day(0), isFollowUp: false),
            AssessmentRecord(percent: 60, date: day(9), isFollowUp: true)
        ])
        XCTAssertTrue(check.failedLatest)
        XCTAssertFalse(check.isMastered)
    }

    func testStagesUnlockStrictlyInOrder() {
        XCTAssertEqual(Progression.states(completed: [false, false, false, false]), [.active, .locked, .locked, .locked])
        XCTAssertEqual(Progression.states(completed: [true, false, false, false]), [.completed, .active, .locked, .locked])
        // A later stage marked complete out of order still waits behind the active one.
        XCTAssertEqual(Progression.states(completed: [true, false, true, false]), [.completed, .active, .locked, .locked])
        XCTAssertEqual(Progression.states(completed: [true, true, true, true]), [.completed, .completed, .completed, .completed])
    }

    func testLessonSatisfaction() {
        XCTAssertFalse(Progression.isSatisfied(.completed, isPractice: false))
        XCTAssertTrue(Progression.isSatisfied(.mastered, isPractice: false))
        XCTAssertTrue(Progression.isSatisfied(.completed, isPractice: true))
        XCTAssertFalse(Progression.isSatisfied(.practising, isPractice: true))
    }
}
