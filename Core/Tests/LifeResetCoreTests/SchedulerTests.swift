import XCTest
@testable import LifeResetCore

final class SchedulerTests: XCTestCase {

    private func request(tasks: [FlexibleTask], fixed: [FixedBlock] = [], age: Int = 17,
                         wake: Int = 360, bedtime: Int = 1320, nextWake: Int = 360) -> DayRequest {
        DayRequest(wake: wake, bedtime: bedtime, nextWake: nextWake, age: age, fixed: fixed, tasks: tasks)
    }

    private func assertNoOverlap(_ result: ScheduleResult, file: StaticString = #filePath, line: UInt = #line) {
        for (a, b) in zip(result.blocks, result.blocks.dropFirst()) {
            XCTAssertLessThanOrEqual(a.end, b.start, "\(a.title) overlaps \(b.title)", file: file, line: line)
        }
    }

    func testBlocksNeverOverlapAndStayBeforeWindDown() {
        let tasks = ["Business Studies", "Economics", "ICT"].map {
            FlexibleTask(title: $0, category: .study, minutes: 120, priority: .high)
        } + [
            FlexibleTask(title: "Gym", category: .fitness, minutes: 60, preferredStart: 1020),
            FlexibleTask(title: "Post on Instagram", category: .business, minutes: 45)
        ]
        let school = FixedBlock(title: "School", start: 450, end: 810, travelMinutes: 30)
        let result = Scheduler.plan(request(tasks: tasks, fixed: [school]))
        assertNoOverlap(result)
        for block in result.blocks where !block.isFixed {
            XCTAssertGreaterThanOrEqual(block.start, 360 + 45)
            XCTAssertLessThanOrEqual(block.end, result.bedtime)
        }
    }

    func testRandomDaysNeverOverlapOrExceedTheLimit() {
        var generator = SeededGenerator(state: 365)
        for _ in 0..<500 {
            let tasks = (0..<Int.random(in: 1...9, using: &generator)).map { index in
                FlexibleTask(title: "Task \(index)",
                             category: [.study, .project, .fitness, .business, .personal].randomElement(using: &generator)!,
                             minutes: Int.random(in: 10...260, using: &generator),
                             priority: PriorityLevel.allCases.randomElement(using: &generator)!,
                             dueInDays: Bool.random(using: &generator) ? Int.random(in: 0...9, using: &generator) : nil,
                             preferredStart: Bool.random(using: &generator) ? Int.random(in: 400...1200, using: &generator) : nil)
            }
            let fixed = (0..<Int.random(in: 0...3, using: &generator)).map { index -> FixedBlock in
                let start = Int.random(in: 400...1100, using: &generator)
                return FixedBlock(title: "Class \(index)", start: start,
                                  end: start + Int.random(in: 30...180, using: &generator),
                                  travelMinutes: Int.random(in: 0...40, using: &generator))
            }
            let result = Scheduler.plan(request(tasks: tasks, fixed: fixed))
            assertNoOverlap(result)
            XCTAssertLessThanOrEqual(result.demandingMinutes, 600)

            for task in tasks {
                let placed = result.blocks.filter { $0.sourceID == task.id }.reduce(0) { $0 + $1.minutes }
                let left = result.unscheduled.first { $0.task.id == task.id }?.minutesLeft ?? 0
                XCTAssertEqual(placed + left, task.minutes, "No minutes may go missing")
            }
        }
    }

    func testTeenSleepIsProtected() {
        // 00:30 to 06:00 is 5.5 hours, so bedtime has to move to 22:00.
        let result = Scheduler.plan(request(tasks: [], age: 17, bedtime: 1470, nextWake: 360))
        XCTAssertEqual(result.bedtime, 1320)
        XCTAssertFalse(result.warnings.isEmpty)
    }

    func testProjectDueTomorrowIsPlacedBeforeOtherWork() {
        let project = FlexibleTask(title: "Business presentation", category: .project, minutes: 180,
                                   priority: .high, dueInDays: 1)
        let study = FlexibleTask(title: "Economics", category: .study, minutes: 300, priority: .medium)
        let result = Scheduler.plan(request(tasks: [study, project]))
        let placed = result.blocks.filter { $0.sourceID == project.id }.reduce(0) { $0 + $1.minutes }
        XCTAssertEqual(placed, 180)
        XCTAssertEqual(result.blocks.first { $0.category.isDemanding }?.sourceID, project.id)
    }

    func testTooMuchWorkIsReportedNotSqueezedIn() {
        let result = Scheduler.plan(request(tasks: [
            FlexibleTask(title: "Huge", category: .study, minutes: 900, priority: .high, dueInDays: 0)
        ]))
        XCTAssertEqual(result.unscheduled.count, 1)
        XCTAssertLessThanOrEqual(result.demandingMinutes, 600)
        XCTAssertTrue(result.warnings.contains { $0.contains("Huge") })
    }

    func testDependentTaskComesAfterItsPrerequisite() {
        let first = FlexibleTask(title: "Write report", category: .project, minutes: 100, priority: .low)
        let second = FlexibleTask(title: "Send report", category: .business, minutes: 20,
                                  priority: .critical, dependsOn: [first.id])
        let result = Scheduler.plan(request(tasks: [second, first]))
        let firstEnd = result.blocks.filter { $0.sourceID == first.id }.map { $0.end }.max()!
        let secondStart = result.blocks.first { $0.sourceID == second.id }!.start
        XCTAssertGreaterThanOrEqual(secondStart, firstEnd)
    }

    func testTaskWaitsForPrerequisiteOutsideThePlan() {
        let blocked = FlexibleTask(title: "Launch", category: .business, minutes: 30, dependsOn: [UUID()])
        let result = Scheduler.plan(request(tasks: [blocked]))
        XCTAssertEqual(result.unscheduled.first?.reason, .waitingForDependency)
    }

    func testWaitingPassesDownAChainOfTasks() {
        let first = FlexibleTask(title: "Design", category: .project, minutes: 30, dependsOn: [UUID()])
        let second = FlexibleTask(title: "Print", category: .project, minutes: 30, dependsOn: [first.id])
        let result = Scheduler.plan(request(tasks: [first, second]))
        XCTAssertEqual(result.unscheduled.map { $0.reason }, [.waitingForDependency, .waitingForDependency])
    }

    func testCircularDependenciesDoNotHang() {
        let a = UUID(), b = UUID()
        let result = Scheduler.plan(request(tasks: [
            FlexibleTask(id: a, title: "A", category: .study, minutes: 30, dependsOn: [b]),
            FlexibleTask(id: b, title: "B", category: .study, minutes: 30, dependsOn: [a])
        ]))
        XCTAssertEqual(result.unscheduled.count, 2)
    }

    func testClashingCommitmentsAreReported() {
        let result = Scheduler.plan(request(tasks: [], fixed: [
            FixedBlock(title: "Economics class", start: 900, end: 1020),
            FixedBlock(title: "Dentist", category: .appointment, start: 960, end: 1000)
        ]))
        XCTAssertTrue(result.warnings.contains { $0.contains("clashes") })
        assertNoOverlap(result)
    }

    func testReplanningStartsFromNow() {
        var day = self.request(tasks: [FlexibleTask(title: "ICT", category: .study, minutes: 60)])
        day.notBefore = 1000
        let result = Scheduler.plan(day)
        XCTAssertTrue(result.blocks.allSatisfy { $0.start >= 1000 })
    }
}

/// Fixed seed, so a failing random day can be reproduced.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
