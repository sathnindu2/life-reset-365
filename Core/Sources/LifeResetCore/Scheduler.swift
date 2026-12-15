import Foundation

// MARK: - Input

/// Something that happens at a set time: school, tuition, an appointment.
public struct FixedBlock: Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var category: TaskCategory
    public var start: Int
    public var end: Int
    public var travelMinutes: Int

    public init(id: UUID = UUID(), title: String, category: TaskCategory = .lesson,
                start: Int, end: Int, travelMinutes: Int = 0) {
        self.id = id
        self.title = title
        self.category = category
        self.start = start
        self.end = end
        self.travelMinutes = travelMinutes
    }
}

/// Something the scheduler may place wherever it fits.
public struct FlexibleTask: Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var category: TaskCategory
    public var minutes: Int
    public var priority: PriorityLevel
    public var dueInDays: Int?
    public var preferredStart: Int?
    public var dependsOn: [UUID]
    public var canSplit: Bool

    public init(id: UUID = UUID(), title: String, category: TaskCategory, minutes: Int,
                priority: PriorityLevel = .medium, dueInDays: Int? = nil, preferredStart: Int? = nil,
                dependsOn: [UUID] = [], canSplit: Bool = true) {
        self.id = id
        self.title = title
        self.category = category
        self.minutes = minutes
        self.priority = priority
        self.dueInDays = dueInDays
        self.preferredStart = preferredStart
        self.dependsOn = dependsOn
        self.canSplit = canSplit
    }
}

public struct MealSlot: Equatable, Sendable {
    public var title: String
    public var preferredStart: Int
    public var minutes: Int

    public init(title: String, preferredStart: Int, minutes: Int) {
        self.title = title
        self.preferredStart = preferredStart
        self.minutes = minutes
    }
}

public struct SchedulerSettings: Equatable, Sendable {
    public var morningRoutine = 45
    public var windDown = 30
    public var workBlock = 50
    public var breakMinutes = 10
    public var buffer = 5
    /// Classes, study, projects and business together never exceed this.
    public var maxDemandingMinutes = 600
    public var peakStart: Int?
    public var peakEnd: Int?
    public var meals = [
        MealSlot(title: "Lunch", preferredStart: 13 * 60, minutes: 40),
        MealSlot(title: "Dinner", preferredStart: 19 * 60 + 30, minutes: 40)
    ]

    public init() {}
}

public struct DayRequest: Sendable {
    public var wake: Int
    public var bedtime: Int
    /// Wake-up time on the following day. Used to protect tonight's sleep.
    public var nextWake: Int
    public var age: Int
    /// When re-planning a day already in progress, nothing is placed before this.
    public var notBefore: Int?
    public var fixed: [FixedBlock]
    public var tasks: [FlexibleTask]
    public var settings: SchedulerSettings

    public init(wake: Int, bedtime: Int, nextWake: Int, age: Int, notBefore: Int? = nil,
                fixed: [FixedBlock] = [], tasks: [FlexibleTask] = [],
                settings: SchedulerSettings = SchedulerSettings()) {
        self.wake = wake
        self.bedtime = bedtime
        self.nextWake = nextWake
        self.age = age
        self.notBefore = notBefore
        self.fixed = fixed
        self.tasks = tasks
        self.settings = settings
    }
}

// MARK: - Output

public struct ScheduledBlock: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var sourceID: UUID?
    public var title: String
    public var category: TaskCategory
    public var start: Int
    public var end: Int
    public var priority: PriorityLevel
    public var isFixed: Bool
    public var part: Int
    public var parts: Int

    public init(id: UUID = UUID(), sourceID: UUID?, title: String, category: TaskCategory, start: Int, end: Int,
                priority: PriorityLevel, isFixed: Bool, part: Int, parts: Int) {
        self.id = id
        self.sourceID = sourceID
        self.title = title
        self.category = category
        self.start = start
        self.end = end
        self.priority = priority
        self.isFixed = isFixed
        self.part = part
        self.parts = parts
    }

    public var minutes: Int { end - start }
}

public enum UnscheduledReason: Equatable, Sendable {
    case noTime
    case dailyLimit
    case waitingForDependency

    public var label: String {
        switch self {
        case .noTime: return "No free slot left"
        case .dailyLimit: return "Daily work limit reached"
        case .waitingForDependency: return "Waiting for another task"
        }
    }
}

public struct UnscheduledTask: Identifiable, Equatable, Sendable {
    public var id: UUID { task.id }
    public var task: FlexibleTask
    public var minutesLeft: Int
    public var reason: UnscheduledReason
}

public struct ScheduleResult: Equatable, Sendable {
    public var blocks: [ScheduledBlock] = []
    public var unscheduled: [UnscheduledTask] = []
    public var warnings: [String] = []
    public var bedtime = 0
    public var demandingMinutes = 0
}

// MARK: - Engine

public enum Scheduler {

    private struct Interval {
        var start: Int
        var end: Int
        var isMeal = false
    }

    private struct Chunk {
        var task: FlexibleTask
        var minutes: Int
        var part: Int
        var parts: Int
    }

    public static func plan(_ request: DayRequest) -> ScheduleResult {
        let s = request.settings
        var result = ScheduleResult()
        var busy: [Interval] = []

        // 1. Sleep comes first. Bedtime moves earlier if the night would be too short.
        let minimumSleep = SleepGuidance.recommendedHours(age: request.age).lowerBound * 60
        let latestBedtime = DayTime.day + request.nextWake - minimumSleep
        result.bedtime = min(request.bedtime, latestBedtime)
        if result.bedtime < request.bedtime {
            result.warnings.append(
                "Bedtime moved from \(DayTime.text(request.bedtime)) to \(DayTime.text(result.bedtime)) "
                + "so you get at least \(minimumSleep / 60) hours of sleep.")
        }

        let dayStart = max(request.wake + s.morningRoutine, request.notBefore ?? 0)
        let dayEnd = result.bedtime - s.windDown

        // 2. Fixed commitments, with travel time around them.
        for block in request.fixed.sorted(by: { $0.start < $1.start }) where block.end > block.start {
            if let clash = result.blocks.first(where: {
                $0.isFixed && $0.category != .travel && $0.start < block.end && block.start < $0.end
            }) {
                result.warnings.append("\(block.title) clashes with \(clash.title). Only \(clash.title) was kept.")
                continue
            }
            // An earlier block's return trip may run into this one. The commitment wins.
            let before = result.blocks.count
            result.blocks.removeAll { $0.category == .travel && $0.start < block.end && block.start < $0.end }
            if result.blocks.count < before {
                result.warnings.append("Not enough travel time before \(block.title).")
            }
            if block.start < request.wake {
                result.warnings.append("\(block.title) starts before you wake up.")
            }
            if block.end > result.bedtime {
                result.warnings.append("\(block.title) ends after your bedtime.")
            }
            result.blocks.append(ScheduledBlock(
                sourceID: block.id, title: block.title, category: block.category,
                start: block.start, end: block.end, priority: .critical,
                isFixed: true, part: 1, parts: 1))
            if block.category.isDemanding { result.demandingMinutes += block.end - block.start }

            if block.travelMinutes > 0 {
                let trips = [
                    Interval(start: block.start - block.travelMinutes, end: block.start),
                    Interval(start: block.end, end: block.end + block.travelMinutes)
                ]
                for trip in trips {
                    let overlaps = result.blocks.contains { $0.start < trip.end && trip.start < $0.end }
                    if overlaps {
                        result.warnings.append("Not enough travel time around \(block.title).")
                    } else {
                        result.blocks.append(ScheduledBlock(
                            sourceID: block.id, title: "Travel: \(block.title)", category: .travel,
                            start: trip.start, end: trip.end, priority: .high,
                            isFixed: true, part: 1, parts: 1))
                    }
                }
            }
        }
        for block in result.blocks {
            busy.append(Interval(start: block.start - s.buffer, end: block.end + s.buffer))
        }

        func isFree(_ start: Int, _ end: Int) -> Bool {
            start >= dayStart && !busy.contains { $0.start < end && start < $0.end }
        }

        /// The gap after a block may run into a meal, because a meal is already a break.
        func gapFits(_ start: Int, _ end: Int) -> Bool {
            !busy.contains { !$0.isMeal && $0.start < end && start < $0.end }
        }

        func place(_ block: ScheduledBlock, gapAfter: Int) {
            result.blocks.append(block)
            busy.append(Interval(start: block.start, end: block.end + gapAfter, isMeal: block.category == .meal))
        }

        /// Earliest start where `minutes` plus the gap after it fit. The gap may run into wind-down.
        func earliestFit(minutes: Int, gapAfter: Int, from: Int, to: Int) -> Int? {
            let lower = max(from, dayStart)
            let candidates = ([lower] + busy.map { $0.end }.filter { $0 > lower }).sorted()
            for start in candidates {
                let end = start + minutes
                if end > min(to, dayEnd) { return nil }
                if isFree(start, end) && gapFits(end, min(end + gapAfter, max(end, dayEnd))) { return start }
            }
            return nil
        }

        /// Free start closest to a wanted time, within `reach` minutes either way.
        func nearestFit(to wanted: Int, minutes: Int, gapAfter: Int, reach: Int) -> Int? {
            for offset in stride(from: 0, through: reach, by: 5) {
                for start in (offset == 0 ? [wanted] : [wanted + offset, wanted - offset]) {
                    let end = start + minutes
                    if end <= dayEnd && isFree(start, end) && gapFits(end, end + gapAfter) { return start }
                }
            }
            return nil
        }

        // 3. Meals.
        for meal in s.meals where meal.preferredStart + meal.minutes > dayStart
            && meal.preferredStart < dayEnd {
            if let start = nearestFit(to: meal.preferredStart, minutes: meal.minutes, gapAfter: 0, reach: 120) {
                place(ScheduledBlock(sourceID: nil, title: meal.title, category: .meal,
                                     start: start, end: start + meal.minutes, priority: .high,
                                     isFixed: false, part: 1, parts: 1), gapAfter: 0)
            } else {
                result.warnings.append("No room for \(meal.title.lowercased()) near \(DayTime.text(meal.preferredStart)).")
            }
        }

        // 4. Order the tasks. Anything blocked by a task that is not in this plan waits.
        let known = Set(request.tasks.map { $0.id })
        var ready: [FlexibleTask] = []
        for task in request.tasks where task.minutes > 0 {
            if task.dependsOn.allSatisfy({ known.contains($0) }) {
                ready.append(task)
            } else {
                result.unscheduled.append(UnscheduledTask(
                    task: task, minutesLeft: task.minutes, reason: .waitingForDependency))
            }
        }
        ready.sort { a, b in
            let x = PriorityEngine.score(a, allTasks: request.tasks)
            let y = PriorityEngine.score(b, allTasks: request.tasks)
            return x == y ? a.title < b.title : x > y
        }
        let (ordered, circular) = dependencyOrder(ready)
        for task in circular {
            result.unscheduled.append(UnscheduledTask(
                task: task, minutesLeft: task.minutes, reason: .waitingForDependency))
        }

        // 5. Split into blocks. Tasks due today or tomorrow go first in full; the rest take
        //    turns, so one subject cannot use up the day.
        let urgent = ordered.filter { ($0.dueInDays ?? 99) <= 1 || $0.priority == .critical }
        let normal = ordered.filter { !(($0.dueInDays ?? 99) <= 1 || $0.priority == .critical) }
        var queue = urgent.flatMap { chunks(of: $0, settings: s) }
        let normalChunks = normal.map { chunks(of: $0, settings: s) }
        let rounds = normalChunks.map { $0.count }.max() ?? 0
        for round in 0..<rounds {
            for list in normalChunks where round < list.count { queue.append(list[round]) }
        }

        // Tasks with a requested time, such as the gym, get their slot before the others fill it.
        queue = queue.filter { $0.task.preferredStart != nil } + queue.filter { $0.task.preferredStart == nil }

        // 6. Place each block.
        var outstanding: [UUID: Int] = [:]
        for chunk in queue { outstanding[chunk.task.id, default: 0] += 1 }
        var finishedAt: [UUID: Int] = [:]
        var leftMinutes: [UUID: Int] = [:]
        var leftReason: [UUID: UnscheduledReason] = [:]
        // Tasks already held back also hold back whatever depends on them.
        for item in result.unscheduled { leftMinutes[item.task.id] = item.minutesLeft }
        var waiting = queue

        func skip(_ chunk: Chunk, _ reason: UnscheduledReason) {
            leftMinutes[chunk.task.id, default: 0] += chunk.minutes
            leftReason[chunk.task.id] = reason
        }

        while !waiting.isEmpty {
            var later: [Chunk] = []
            for chunk in waiting {
                let task = chunk.task
                if task.dependsOn.contains(where: { outstanding[$0, default: 0] > 0 }) {
                    later.append(chunk)
                    continue
                }
                outstanding[task.id, default: 0] -= 1

                if task.dependsOn.contains(where: { leftMinutes[$0] != nil }) {
                    skip(chunk, .waitingForDependency)
                    continue
                }
                if task.category.isDemanding
                    && result.demandingMinutes + chunk.minutes > s.maxDemandingMinutes {
                    skip(chunk, .dailyLimit)
                    continue
                }

                let gap = task.category.isDemanding ? s.breakMinutes : s.buffer
                var from = task.dependsOn.compactMap { finishedAt[$0] }.max() ?? dayStart
                if task.preferredStart != nil, let previous = finishedAt[task.id] {
                    from = max(from, previous)
                }

                var start: Int?
                if let wanted = task.preferredStart, chunk.part == 1,
                   let found = nearestFit(to: max(wanted, from), minutes: chunk.minutes, gapAfter: gap, reach: 90),
                   found >= from {
                    start = found
                }
                if start == nil, task.category.isDemanding, task.priority >= .high,
                   let peakStart = s.peakStart, let peakEnd = s.peakEnd {
                    start = earliestFit(minutes: chunk.minutes, gapAfter: gap,
                                        from: max(from, peakStart), to: peakEnd)
                }
                if start == nil {
                    start = earliestFit(minutes: chunk.minutes, gapAfter: gap, from: from, to: dayEnd)
                }

                guard let begin = start else {
                    skip(chunk, .noTime)
                    continue
                }
                let end = begin + chunk.minutes
                place(ScheduledBlock(sourceID: task.id, title: task.title, category: task.category,
                                     start: begin, end: end, priority: task.priority,
                                     isFixed: false, part: chunk.part, parts: chunk.parts), gapAfter: gap)
                if task.category.isDemanding { result.demandingMinutes += chunk.minutes }
                finishedAt[task.id] = max(finishedAt[task.id] ?? 0, end + gap)
            }
            // The order has no cycles, so every pass settles at least one block.
            if later.count == waiting.count {
                for chunk in later { skip(chunk, .waitingForDependency) }
                break
            }
            waiting = later
        }

        for task in ordered {
            guard let minutes = leftMinutes[task.id], let reason = leftReason[task.id] else { continue }
            result.unscheduled.append(UnscheduledTask(task: task, minutesLeft: minutes, reason: reason))
            if let due = task.dueInDays, due <= 1 {
                result.warnings.append("\(task.title) is due soon, but \(DayTime.duration(minutes)) does not fit.")
            }
        }

        result.blocks = addBreaks(to: renumbered(result.blocks), minutes: s.breakMinutes)
        return result
    }

    /// Sorts by time and numbers each task's parts in the order they happen.
    private static func renumbered(_ blocks: [ScheduledBlock]) -> [ScheduledBlock] {
        var sorted = blocks.sorted { $0.start < $1.start }
        var total: [UUID: Int] = [:]
        for block in sorted where !block.isFixed {
            if let id = block.sourceID { total[id, default: 0] += 1 }
        }
        var seen: [UUID: Int] = [:]
        for index in sorted.indices where !sorted[index].isFixed {
            guard let id = sorted[index].sourceID else { continue }
            seen[id, default: 0] += 1
            sorted[index].part = seen[id] ?? 1
            sorted[index].parts = total[id] ?? 1
        }
        return sorted
    }

    /// Shows the gap after demanding work as a break wherever the next block leaves room.
    private static func addBreaks(to blocks: [ScheduledBlock], minutes: Int) -> [ScheduledBlock] {
        var output: [ScheduledBlock] = []
        for (index, block) in blocks.enumerated() {
            output.append(block)
            guard block.category.isDemanding, !block.isFixed, index + 1 < blocks.count else { continue }
            let next = blocks[index + 1]
            guard next.category != .meal, next.category != .rest, next.category != .travel,
                  next.start - block.end >= minutes else { continue }
            output.append(ScheduledBlock(sourceID: nil, title: "Break", category: .rest,
                                         start: block.end, end: block.end + minutes, priority: .medium,
                                         isFixed: false, part: 1, parts: 1))
        }
        return output
    }

    private static func chunks(of task: FlexibleTask, settings: SchedulerSettings) -> [Chunk] {
        guard task.canSplit, task.category.isDemanding, task.minutes > settings.workBlock else {
            return [Chunk(task: task, minutes: task.minutes, part: 1, parts: 1)]
        }
        let count = Int((Double(task.minutes) / Double(settings.workBlock)).rounded(.up))
        let size = min(settings.workBlock, DayTime.roundUp5(Double(task.minutes) / Double(count)))
        return (1...count).map { index in
            let minutes = index == count ? task.minutes - size * (count - 1) : size
            return Chunk(task: task, minutes: minutes, part: index, parts: count)
        }
    }

    /// Keeps priority order but moves every prerequisite ahead of what depends on it.
    /// Tasks that depend on each other in a circle come back separately.
    private static func dependencyOrder(_ tasks: [FlexibleTask]) -> ([FlexibleTask], [FlexibleTask]) {
        var remaining = tasks
        var ordered: [FlexibleTask] = []
        while !remaining.isEmpty {
            let open = Set(remaining.map { $0.id })
            guard let index = remaining.firstIndex(where: { task in
                !task.dependsOn.contains { open.contains($0) }
            }) else { break }
            ordered.append(remaining.remove(at: index))
        }
        return (ordered, remaining)
    }
}

// MARK: - Priority

public enum PriorityEngine {
    /// 0–100 from importance, deadline, size of the job against the time left, and what it unlocks.
    public static func score(_ task: FlexibleTask, allTasks: [FlexibleTask] = []) -> Double {
        var score = Double(task.priority.rawValue) * 10
        if let due = task.dueInDays {
            switch due {
            case ...0: score += 40
            case 1: score += 35
            case 2: score += 28
            case 3: score += 22
            case 4...7: score += 14
            case 8...14: score += 7
            default: score += 2
            }
            let minutesPerDay = Double(task.minutes) / Double(max(due, 1))
            score += min(15, minutesPerDay / 180 * 15)
        }
        let unlocks = allTasks.filter { $0.dependsOn.contains(task.id) }.count
        score += min(5, Double(unlocks) * 2.5)
        return min(100, score)
    }
}

// MARK: - Sleep

public enum SleepGuidance {
    /// Hours per night: 9–12 under 13, 8–10 for teenagers, 7–9 for adults.
    public static func recommendedHours(age: Int) -> ClosedRange<Int> {
        switch age {
        case ..<13: return 9...12
        case 13...19: return 8...10
        default: return 7...9
        }
    }

    /// `bedtime` and `wake` are minutes after midnight. A bedtime before noon counts as after midnight.
    public static func minutesAsleep(bedtime: Int, wake: Int) -> Int {
        let normalised = bedtime < 720 ? bedtime + DayTime.day : bedtime
        return DayTime.day + wake - normalised
    }
}
