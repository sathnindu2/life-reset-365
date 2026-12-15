import Foundation

// MARK: - Spaced repetition

public enum SpacedRepetition {
    private static let ladder: [Double] = [1, 3, 7, 16, 35, 70]

    /// Days until the next revision.
    /// - Parameters:
    ///   - timesRevised: how many revisions are already done, 0 right after first learning it.
    ///   - understanding: 1 (lost) to 5 (could teach it).
    ///   - difficulty: 1 (easy) to 5 (hard).
    ///   - hadMistakes: marks were lost on this topic in the latest past paper.
    public static func intervalDays(timesRevised: Int, understanding: Int, difficulty: Int,
                                    hadMistakes: Bool = false, daysToExam: Int? = nil) -> Int {
        let base = ladder[min(max(timesRevised, 0), ladder.count - 1)]
        let grasp = 0.5 + Double(min(max(understanding, 1), 5) - 1) * 0.25
        let ease = 1.2 - Double(min(max(difficulty, 1), 5) - 1) * 0.1
        var days = base * grasp * ease
        if hadMistakes { days *= 0.6 }
        if let exam = daysToExam, exam > 0 { days = min(days, max(1, Double(exam) / 3)) }
        return max(1, Int(days.rounded()))
    }
}

// MARK: - Pace

public enum PaceStatus: String, Codable, Sendable {
    case ahead, onTrack, slightlyBehind, significantlyBehind

    public var label: String {
        switch self {
        case .ahead: return "Ahead of schedule"
        case .onTrack: return "On track"
        case .slightlyBehind: return "Slightly behind"
        case .significantlyBehind: return "Significantly behind"
        }
    }
}

public struct PaceReport: Equatable, Sendable {
    public var expected: Double
    public var actual: Double
    public var status: PaceStatus
    /// Topics per week needed from today to finish on time.
    public var topicsPerWeekNeeded: Double
}

public enum PaceTracker {
    /// Compares progress with a straight line from where you started to 100% on the last day.
    public static func report(baseline: Double, actual: Double, dayNumber: Int, totalDays: Int,
                              topicsRemaining: Int) -> PaceReport {
        let elapsed = min(1, max(0, Double(dayNumber - 1) / Double(max(totalDays, 1))))
        let expected = baseline + (1 - baseline) * elapsed
        let gap = actual - expected
        let status: PaceStatus
        if actual >= 1 || gap >= 0.05 {
            status = .ahead
        } else if gap >= -0.03 {
            status = .onTrack
        } else if gap >= -0.12 {
            status = .slightlyBehind
        } else {
            status = .significantlyBehind
        }
        let weeksLeft = max(1, Double(totalDays - dayNumber + 1) / 7)
        return PaceReport(expected: expected, actual: actual, status: status,
                          topicsPerWeekNeeded: Double(topicsRemaining) / weeksLeft)
    }
}

// MARK: - Sharing study time between subjects

public struct SubjectNeed: Equatable, Sendable {
    public var name: String
    public var topicsRemaining: Int
    public var averageDifficulty: Double
    /// Expected progress minus actual progress. Positive means behind.
    public var behindBy: Double

    public init(name: String, topicsRemaining: Int, averageDifficulty: Double, behindBy: Double) {
        self.name = name
        self.topicsRemaining = topicsRemaining
        self.averageDifficulty = averageDifficulty
        self.behindBy = behindBy
    }
}

public enum StudyAllocator {
    /// Splits the day's study minutes. 40% is shared equally so no subject is dropped;
    /// 60% follows the remaining workload, weighted up for subjects that are behind.
    public static func allocate(minutes: Int, subjects: [SubjectNeed]) -> [String: Int] {
        guard minutes > 0, !subjects.isEmpty else { return [:] }
        let weights = subjects.map { need -> Double in
            let workload = Double(max(need.topicsRemaining, 1)) * (0.7 + need.averageDifficulty * 0.1)
            return workload * (1 + max(0, need.behindBy) * 4)
        }
        let total = weights.reduce(0, +)
        var result: [String: Int] = [:]
        var used = 0
        for (index, need) in subjects.enumerated() {
            let equal = 0.4 / Double(subjects.count)
            let share = equal + 0.6 * weights[index] / total
            let value = Int((Double(minutes) * share / 5).rounded(.down)) * 5
            result[need.name] = value
            used += value
        }
        if let neediest = zip(subjects, weights).max(by: { $0.1 < $1.1 })?.0 {
            result[neediest.name, default: 0] += minutes - used
        }
        return result
    }
}

// MARK: - Syllabus import

public struct ParsedUnit: Equatable, Sendable {
    public var title: String
    public var topics: [ParsedTopic]
}

public struct ParsedTopic: Equatable, Sendable {
    public var title: String
    public var subtopics: [String]
}

public enum SyllabusParser {
    /// Reads pasted text. Lines starting with `#` are units, `-` are topics and indented `-`
    /// are subtopics. Also reads `Unit, Topic` rows. Nothing is added that is not in the text.
    public static func parse(_ text: String) -> [ParsedUnit] {
        var units: [ParsedUnit] = []

        func unitIndex(named name: String) -> Int {
            if let index = units.firstIndex(where: { $0.title.caseInsensitiveCompare(name) == .orderedSame }) {
                return index
            }
            units.append(ParsedUnit(title: name, topics: []))
            return units.count - 1
        }

        var current: Int?
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.replacingOccurrences(of: "\t", with: "    ")
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if trimmed.hasPrefix("#") {
                let title = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !title.isEmpty { current = unitIndex(named: title) }
            } else if let first = trimmed.first, "-*•".contains(first) {
                let title = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
                if title.isEmpty { continue }
                let index = current ?? unitIndex(named: "General")
                current = index
                let indent = line.prefix(while: { $0 == " " }).count
                if indent >= 2, !units[index].topics.isEmpty {
                    units[index].topics[units[index].topics.count - 1].subtopics.append(title)
                } else {
                    units[index].topics.append(ParsedTopic(title: title, subtopics: []))
                }
            } else if let comma = trimmed.firstIndex(of: ",") {
                let unit = trimmed[..<comma].trimmingCharacters(in: .whitespaces)
                let topic = trimmed[trimmed.index(after: comma)...].trimmingCharacters(in: .whitespaces)
                if unit.isEmpty || topic.isEmpty { continue }
                if unit.lowercased() == "unit", topic.lowercased() == "topic" { continue }
                let index = unitIndex(named: unit)
                units[index].topics.append(ParsedTopic(title: topic, subtopics: []))
                current = index
            } else {
                current = unitIndex(named: trimmed)
            }
        }
        return units.filter { !$0.topics.isEmpty }
    }
}
