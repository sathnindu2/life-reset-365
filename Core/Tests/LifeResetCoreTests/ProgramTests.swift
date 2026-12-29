import XCTest
@testable import LifeResetCore

final class ProgramTests: XCTestCase {

    func testCommercePlanMatchesTheGuides() {
        XCTAssertEqual(CommercePlan.days.count, 90)
        for subject in CommercePlan.subjects {
            XCTAssertEqual(CommercePlan.days(for: subject).map { $0.day }, Array(1...30), subject)
        }
        // Day 1 dates in the guides: Fri 1 Jan, Mon 1 Feb and Wed 3 Mar 2027.
        XCTAssertEqual(CommercePlan.firstOffset(of: "Accounting"), 0)
        XCTAssertEqual(CommercePlan.firstOffset(of: "Economics"), 31)
        XCTAssertEqual(CommercePlan.firstOffset(of: "Business Studies"), 61)
        XCTAssertEqual(CommercePlan.revisionOffset, 91)
        XCTAssertEqual(CommercePlan.minutes(for: "Accounting"), 6690)
        XCTAssertEqual(CommercePlan.minutes(for: "Economics"), 8340)
        XCTAssertEqual(CommercePlan.minutes(for: "Business Studies"), 7350)
        XCTAssertEqual(CommercePlan.totalHourGoal, 1000)
        XCTAssertEqual(CommercePlan.revisionHours, 627)
        let second = CommercePlan.day(subject: "Accounting", number: 2)
        XCTAssertEqual(second?.minutes, 270)
        XCTAssertEqual(second?.scores, [PlanScore("Paper I", 4, 5), PlanScore("Paper II", 65, 100)])
        XCTAssertEqual(CommercePlan.day(subject: "Accounting", number: 1)?.scores, [PlanScore("Paper I", 10, 13)])
        XCTAssertEqual(CommercePlan.day(subject: "Accounting", number: 16)?.scores, [PlanScore("Paper II", 42, 60)])
        XCTAssertEqual(CommercePlan.day(subject: "Accounting", number: 28)?.scores, [PlanScore("Both papers", 255, 300)])
        XCTAssertTrue(CommercePlan.day(subject: "Economics", number: 25)?.isMock ?? false)
        for day in CommercePlan.days {
            XCTAssertFalse(day.tasks.isEmpty, "\(day.subject) \(day.day)")
            XCTAssertGreaterThan(day.minutes, 0)
        }
    }

    func testPlanDayStatus() {
        let scores = [PlanScore("Paper I", 4, 5), PlanScore("Paper II", 65, 100)]
        XCTAssertNil(PlanProgress.passed(scores, got: [4, nil]))
        XCTAssertEqual(PlanProgress.passed(scores, got: [4, 65]), true)
        XCTAssertEqual(PlanProgress.passed(scores, got: [3, 90]), false)
        XCTAssertEqual(PlanProgress.status(tasksDone: 0, tasksTotal: 5, scores: scores, got: [nil, nil], redone: false, studied: false), .notStarted)
        XCTAssertEqual(PlanProgress.status(tasksDone: 2, tasksTotal: 5, scores: scores, got: [nil, nil], redone: false, studied: false), .learning)
        XCTAssertEqual(PlanProgress.status(tasksDone: 5, tasksTotal: 5, scores: scores, got: [3, 70], redone: false, studied: true), .needsRevision)
        // Redoing the lost questions next morning lets you carry on.
        XCTAssertEqual(PlanProgress.status(tasksDone: 5, tasksTotal: 5, scores: scores, got: [3, 70], redone: true, studied: true), .completed)
        XCTAssertEqual(PlanProgress.status(tasksDone: 5, tasksTotal: 5, scores: scores, got: [5, 80], redone: false, studied: true), .completed)
        XCTAssertEqual(PlanProgress.status(tasksDone: 5, tasksTotal: 5, scores: scores, got: [5, 80], redone: true, studied: true), .mastered)
        XCTAssertEqual(PlanProgress.status(tasksDone: 3, tasksTotal: 5, scores: scores, got: [5, 80], redone: true, studied: true), .practising)
        XCTAssertEqual(PlanProgress.status(tasksDone: 4, tasksTotal: 4, scores: [], got: [], redone: false, studied: false), .completed)
    }

    func testStagesOpenOnTheirDates() {
        let firsts = [0, 31, 61, 91]
        XCTAssertEqual(PlanStages.states(complete: [false, false, false, false], firstOffsets: firsts, todayOffset: -3),
                       [.active, .locked, .locked, .locked])
        XCTAssertEqual(PlanStages.states(complete: [false, false, false, false], firstOffsets: firsts, todayOffset: 5),
                       [.active, .locked, .locked, .locked])
        // Behind on Accounting: Economics still opens on 1 February.
        XCTAssertEqual(PlanStages.states(complete: [false, false, false, false], firstOffsets: firsts, todayOffset: 31),
                       [.active, .active, .locked, .locked])
        // Finished early: the next subject opens.
        XCTAssertEqual(PlanStages.states(complete: [true, false, false, false], firstOffsets: firsts, todayOffset: 20),
                       [.completed, .active, .locked, .locked])
    }

    func testHourBudgetPace() {
        XCTAssertEqual(HourBudget(allocated: 650, spent: 0).perDay(days: 90) ?? 0, 7.22, accuracy: 0.01)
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
