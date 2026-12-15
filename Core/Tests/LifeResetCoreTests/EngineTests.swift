import XCTest
@testable import LifeResetCore

final class EngineTests: XCTestCase {

    // MARK: Academic

    func testRevisionGapGrowsAndWeakTopicsComeBackSooner() {
        let gaps = (0...5).map { SpacedRepetition.intervalDays(timesRevised: $0, understanding: 3, difficulty: 3) }
        XCTAssertEqual(gaps, gaps.sorted())
        let weak = SpacedRepetition.intervalDays(timesRevised: 3, understanding: 1, difficulty: 5)
        let strong = SpacedRepetition.intervalDays(timesRevised: 3, understanding: 5, difficulty: 1)
        XCTAssertLessThan(weak, strong)
    }

    func testRevisionNeverGoesPastTheExam() {
        XCTAssertLessThanOrEqual(
            SpacedRepetition.intervalDays(timesRevised: 5, understanding: 5, difficulty: 1, daysToExam: 9), 3)
    }

    func testPaceStatuses() {
        func status(_ actual: Double) -> PaceStatus {
            PaceTracker.report(baseline: 0, actual: actual, dayNumber: 183, totalDays: 365, topicsRemaining: 10).status
        }
        XCTAssertEqual(status(0.60), .ahead)
        XCTAssertEqual(status(0.49), .onTrack)
        XCTAssertEqual(status(0.42), .slightlyBehind)
        XCTAssertEqual(status(0.20), .significantlyBehind)
    }

    func testDayOneIsOnTrackWhateverYouStartWith() {
        let report = PaceTracker.report(baseline: 0.3, actual: 0.3, dayNumber: 1, totalDays: 365, topicsRemaining: 40)
        XCTAssertEqual(report.status, .onTrack)
    }

    func testAllocationUsesEveryMinuteAndFavoursTheSubjectBehind() {
        let result = StudyAllocator.allocate(minutes: 240, subjects: [
            SubjectNeed(name: "Business Studies", topicsRemaining: 20, averageDifficulty: 3, behindBy: 0),
            SubjectNeed(name: "Economics", topicsRemaining: 20, averageDifficulty: 3, behindBy: 0.2),
            SubjectNeed(name: "ICT", topicsRemaining: 20, averageDifficulty: 3, behindBy: 0)
        ])
        XCTAssertEqual(result.values.reduce(0, +), 240)
        XCTAssertGreaterThan(result["Economics"]!, result["ICT"]!)
        XCTAssertGreaterThanOrEqual(result["ICT"]!, 30)
    }

    func testSyllabusParserReadsOutlineAndRows() {
        let outline = SyllabusParser.parse("# Unit one\n- Topic A\n  - Part 1\n  - Part 2\n- Topic B\n\n# Empty unit\n")
        XCTAssertEqual(outline, [ParsedUnit(title: "Unit one", topics: [
            ParsedTopic(title: "Topic A", subtopics: ["Part 1", "Part 2"]),
            ParsedTopic(title: "Topic B", subtopics: [])
        ])])
        let rows = SyllabusParser.parse("Unit,Topic\nUnit one,Topic A\nUnit one,Topic B\nUnit two,Topic C")
        XCTAssertEqual(rows.map { $0.topics.count }, [2, 1])
    }

    // MARK: Projects and estimates

    func testPresentationDueWednesdayGetsAllThreeHoursOnTuesday() {
        let load = ProjectPlanner.load(remainingMinutes: 180, daysUntilDeadline: 1, maxPerDay: 300)
        XCTAssertEqual(load.minutesToday, 180)
        XCTAssertEqual(load.shortfall, 0)
    }

    func testImpossibleProjectReportsAShortfall() {
        let load = ProjectPlanner.load(remainingMinutes: 900, daysUntilDeadline: 2, maxPerDay: 240)
        XCTAssertEqual(load.minutesToday, 240)
        XCTAssertEqual(load.shortfall, 420)
    }

    func testMilestonesStayInsideTheDeadline() {
        let steps = ProjectPlanner.suggestMilestones(totalMinutes: 600, daysUntilDeadline: 10)
        XCTAssertEqual(steps.map { $0.dayOffset }, steps.map { $0.dayOffset }.sorted())
        XCTAssertLessThan(steps.last!.dayOffset, 10)
    }

    func testAlertOffsets() {
        XCTAssertEqual(ProjectPlanner.alertOffsets(daysUntilDeadline: 10), [7, 3, 1, 0])
        XCTAssertEqual(ProjectPlanner.alertOffsets(daysUntilDeadline: 2), [1, 0])
    }

    func testEstimatesLearnGradually() {
        XCTAssertEqual(EstimateLearner.multiplier(for: .study, samples: []), 1)
        let slow = Array(repeating: TimeSample(category: .study, estimated: 60, actual: 90), count: 10)
        let factor = EstimateLearner.multiplier(for: .study, samples: slow)
        XCTAssertGreaterThan(factor, 1.3)
        XCTAssertLessThan(factor, 1.5)
        XCTAssertEqual(EstimateLearner.adjusted(60, category: .study, samples: []), 60)
    }

    func testRecoveryConcerns() {
        let tired = DaySignal(sleepMinutes: 330, demandingMinutes: 300, rating: 3)
        XCTAssertEqual(RecoveryAdvisor.concerns(lastDays: Array(repeating: tired, count: 3), age: 17).count, 1)
        let fine = DaySignal(sleepMinutes: 500, demandingMinutes: 300, rating: 4)
        XCTAssertTrue(RecoveryAdvisor.concerns(lastDays: Array(repeating: fine, count: 7), age: 17).isEmpty)
    }

    // MARK: Gamification

    func testLevels() {
        XCTAssertEqual(Levels.info(xp: 0).title, "Beginner")
        XCTAssertEqual(Levels.info(xp: 999).title, "Beginner")
        XCTAssertEqual(Levels.info(xp: 1_000).title, "Disciplined")
        XCTAssertNil(Levels.info(xp: 80_000).next)
        XCTAssertEqual(Levels.stat(xp: 99).index, 1)
        XCTAssertEqual(Levels.stat(xp: 100).index, 2)
        XCTAssertEqual(Levels.stat(xp: 300).index, 3)
    }

    func testFocusRewardIsNotPaidTwiceAndStopsAtEightHours() {
        XCTAssertEqual(Levels.focusUnits(minutesToday: 95, alreadyPaid: 0), 2)
        XCTAssertEqual(Levels.focusUnits(minutesToday: 95, alreadyPaid: 2), 0)
        XCTAssertEqual(Levels.focusUnits(minutesToday: 900, alreadyPaid: 0), 10)
    }

    func testLifeScoreIgnoresPartsWithoutData() {
        XCTAssertNil(LifeScore.total([ScorePart(name: "A", weight: 1, value: nil, explanation: "")]))
        XCTAssertEqual(LifeScore.total([
            ScorePart(name: "A", weight: 0.25, value: 0.8, explanation: ""),
            ScorePart(name: "B", weight: 0.25, value: nil, explanation: "")
        ]), 80)
    }

    func testSleepAcrossMidnight() {
        XCTAssertEqual(SleepGuidance.minutesAsleep(bedtime: 1320, wake: 360), 480)
        XCTAssertEqual(SleepGuidance.minutesAsleep(bedtime: 30, wake: 450), 420)
    }
}

final class RankTests: XCTestCase {
    func testRankNeedsAWeekOfScores() {
        XCTAssertNil(Rank.current(dailyScores: [100, 100]))
        XCTAssertEqual(Rank.current(dailyScores: Array(repeating: 55, count: 7)), .gold)
        XCTAssertEqual(Rank.current(dailyScores: Array(repeating: 10, count: 60) + Array(repeating: 95, count: 28)), .master)
    }
}
