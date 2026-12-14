import Foundation

/// One fast: when it started, when it ended (nil while it's still going) and how many hours it aimed for.
struct Fast: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var start: Date
    var end: Date? = nil
    var goalHours: Double

    var isValid: Bool {
        start.timeIntervalSinceReferenceDate.isFinite && goalHours.isFinite && Fasting.goalRange.contains(goalHours)
            && (end.map { $0 > start && $0.timeIntervalSince(start) <= Fasting.longestFast } ?? true)
    }
    /// How long it has gone on, or went on once ended.
    func length(at now: Date) -> TimeInterval { max(0, (end ?? now).timeIntervalSince(start)) }
    func hours(at now: Date) -> Double { length(at: now) / 3600 }
    func reachedGoal(at now: Date) -> Bool { length(at: now) >= goalHours * 3600 }
    /// When the goal is (or was) reached.
    var goalTime: Date { start.addingTimeInterval(goalHours * 3600) }
}

/// Time-restricted eating: a fast timer with a goal, a log of past fasts and what the research says about them.
/// Off until it's switched on in Settings, and kept apart from food so it never touches calories or macros.
enum Fasting {
    static let defaultGoal = 16.0
    static let goalRange = 10.0...24.0
    /// The usual plans: hours fasting, with the rest of the day as the eating window.
    static let plans: [Double] = [12, 14, 16, 18, 20]
    /// Nothing longer than a week is kept, so a timer left running by mistake can't sit in the log forever.
    static let longestFast: TimeInterval = 7 * 24 * 3600
    /// Past this, Today asks whether the fast is still going rather than just counting up.
    static let checkAfter: TimeInterval = 48 * 3600
    static let historyLimit = 500
    /// An ended fast shorter than this was a mis-tap, so it's dropped rather than logged.
    static let shortest: TimeInterval = 60

    static func isOn(_ data: AppData) -> Bool { data.fastingOn ?? false }
    static func goal(_ data: AppData) -> Double { data.fastGoal ?? defaultGoal }
    static func current(_ data: AppData) -> Fast? { data.fasts?.last { $0.end == nil } }
    /// Ended fasts, newest first.
    static func finished(_ data: AppData) -> [Fast] {
        (data.fasts ?? []).filter { $0.end != nil }.sorted { $0.start > $1.start }
    }

    static func isValid(_ data: AppData) -> Bool {
        let fasts = data.fasts ?? []
        return fasts.allSatisfy(\.isValid) && fasts.filter { $0.end == nil }.count <= 1
            && Set(fasts.map(\.id)).count == fasts.count && fasts.count <= historyLimit
            && (data.fastGoal.map { $0.isFinite && goalRange.contains($0) } ?? true)
    }

    /// "16:8" for a 16 hour fast, or "24 h" for a whole day.
    static func planName(_ hours: Double) -> String {
        let whole = Int(hours.rounded())
        return whole >= 24 ? "24 h" : "\(whole):\(24 - whole)"
    }

    /// "13h 20m", in the reader's own language.
    static func text(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds)).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    // MARK: Changes

    /// Starts a fast unless one is already going. A start in the future is moved to now.
    @discardableResult static func starting(at time: Date, goal: Double, now: Date = Date(), in data: inout AppData) -> Bool {
        guard current(data) == nil, goalRange.contains(goal), now.timeIntervalSince(time) <= longestFast,
              !overlaps(Fast(start: min(time, now), goalHours: goal), data.fasts ?? [], now: now) else { return false }
        var fasts = data.fasts ?? []
        fasts.append(Fast(start: min(time, now), goalHours: goal))
        data.fasts = trimmed(fasts)
        return true
    }

    /// Ends the running fast. One ended within a minute of starting is dropped, as a mis-tap.
    @discardableResult static func ending(at time: Date, in data: inout AppData) -> Bool {
        guard var fasts = data.fasts, let index = fasts.lastIndex(where: { $0.end == nil }) else { return false }
        let start = fasts[index].start
        guard time.timeIntervalSince(start) <= longestFast else { return false }
        if time.timeIntervalSince(start) < shortest { fasts.remove(at: index) } else { fasts[index].end = time }
        data.fasts = fasts.isEmpty ? nil : fasts
        return true
    }

    /// Changes a fast's times. The end must come after the start, and nothing may start in the future.
    @discardableResult static func editing(_ id: UUID, start: Date, end: Date?, goal: Double? = nil, now: Date = Date(),
                                           in data: inout AppData) -> Bool {
        guard var fasts = data.fasts, let index = fasts.firstIndex(where: { $0.id == id }), start <= now else { return false }
        var fast = fasts[index]
        fast.start = start
        fast.end = end.map { min($0, now) }
        if let goal { fast.goalHours = goal }
        guard fast.isValid, fast.length(at: now) <= longestFast, !overlaps(fast, fasts, now: now) else { return false }
        fasts[index] = fast
        data.fasts = fasts
        return true
    }

    /// Logs a fast that has already ended. It can't overlap another fast or end in the future.
    @discardableResult static func adding(start: Date, end: Date, goal: Double, now: Date = Date(), in data: inout AppData) -> Bool {
        let fast = Fast(start: start, end: end, goalHours: goal)
        guard fast.isValid, end <= now, end.timeIntervalSince(start) >= shortest,
              !overlaps(fast, (data.fasts ?? []), now: now) else { return false }
        data.fasts = trimmed((data.fasts ?? []) + [fast])
        return true
    }

    /// Whether a fast shares any time with another one in the list.
    static func overlaps(_ fast: Fast, _ others: [Fast], now: Date) -> Bool {
        let end = fast.end ?? now
        return others.contains { $0.id != fast.id && $0.start < end && ($0.end ?? now) > fast.start }
    }

    static func deleting(_ id: UUID, in data: inout AppData) {
        guard var fasts = data.fasts else { return }
        fasts.removeAll { $0.id == id }
        data.fasts = fasts.isEmpty ? nil : fasts
    }

    /// Keeps the newest fasts, and always the running one.
    private static func trimmed(_ fasts: [Fast]) -> [Fast] {
        guard fasts.count > historyLimit else { return fasts }
        return Array(fasts.sorted { $0.start < $1.start }.suffix(historyLimit))
    }

    // MARK: Reading the log

    /// The last food logged today or yesterday, if it was eaten before now. A fast can start from it.
    static func lastFood(_ data: AppData, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let lastEnd = finished(data).compactMap(\.end).max() ?? .distantPast
        return recentEntries(data, now: now, calendar: calendar).map(\.time)
            .filter { $0 <= now && $0 > lastEnd && now.timeIntervalSince($0) < 24 * 3600 }.max()
    }

    /// The first food logged after a running fast began, so Today can offer to end the fast then.
    static func foodDuring(_ fast: Fast, in data: AppData, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard fast.end == nil else { return nil }
        return recentEntries(data, now: now, calendar: calendar).map(\.time)
            .filter { $0.timeIntervalSince(fast.start) >= shortest && $0 <= now }.min()
    }

    private static func recentEntries(_ data: AppData, now: Date, calendar: Calendar) -> [LogEntry] {
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        return [now, yesterday].flatMap { data.logs[dayKey($0)] ?? [] }
    }

    struct Week: Equatable, Sendable {
        var count: Int
        var reached: Int
        var averageHours: Double?
        var longestHours: Double?
    }

    /// Fasts that ended in the last seven days.
    static func week(_ data: AppData, now: Date = Date()) -> Week {
        let since = now.addingTimeInterval(-7 * 24 * 3600)
        let fasts = finished(data).filter { ($0.end ?? now) > since }
        let hours = fasts.map { $0.hours(at: now) }
        return Week(count: fasts.count, reached: fasts.filter { $0.reachedGoal(at: now) }.count,
                    averageHours: hours.isEmpty ? nil : hours.reduce(0, +) / Double(hours.count), longestHours: hours.max())
    }

    /// Days in a row ending with a fast that reached its goal, counted by the day each fast ended.
    /// Today doesn't break the run until it's over, so a streak still shows while today's fast is going.
    static func streak(_ data: AppData, now: Date = Date(), calendar: Calendar = .current) -> Int {
        let days = Set(finished(data).filter { $0.reachedGoal(at: now) }.compactMap { $0.end.map(dayKey) })
        var day = days.contains(dayKey(now)) ? now : (calendar.date(byAdding: .day, value: -1, to: now) ?? now)
        var count = 0
        while days.contains(dayKey(day)) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    // MARK: What happens during a fast

    struct Stage: Identifiable, Sendable {
        var id: Double { from }
        let from: Double
        let title: String
        let detail: String
    }

    /// Rough stages from the research on the metabolic switch (Anton et al. 2018; de Cabo and Mattson 2019).
    static var stages: [Stage] {
        [
            Stage(from: 0, title: String(localized: "Digesting"),
                  detail: String(localized: "Your body is still using energy from your last meal.")),
            Stage(from: 4, title: String(localized: "Running on stored glucose"),
                  detail: String(localized: "Blood sugar settles and the liver releases its stored glucose (glycogen) to keep you going.")),
            Stage(from: 12, title: String(localized: "Metabolic switch"),
                  detail: String(localized: "For most people the liver's glycogen runs low after about 12 hours. The body turns to fat, breaking it into fatty acids and ketones for energy.")),
        ]
    }

    static func stage(hours: Double) -> Stage { stages.last { hours >= $0.from } ?? stages[0] }

    // MARK: Sources

    static let sources: [(title: String, url: URL)] = [
        (String(localized: "Semnani-Azad et al., BMJ 2025: intermittent fasting vs other diets, 99 trials"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC12175170/")!),
        (String(localized: "Liu et al., NEJM 2022: calorie restriction with or without time-restricted eating"), URL(string: "https://pubmed.ncbi.nlm.nih.gov/35443107/")!),
        (String(localized: "Lowe et al., JAMA Internal Medicine 2020: 16:8 eating and weight loss"), URL(string: "https://pubmed.ncbi.nlm.nih.gov/32986097/")!),
        (String(localized: "Sutton et al., Cell Metabolism 2018: early time-restricted eating in prediabetes"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5990470/")!),
        (String(localized: "Anton et al., Obesity 2018: flipping the metabolic switch"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5783752/")!),
        (String(localized: "Johns Hopkins Medicine: de Cabo and Mattson's NEJM 2019 fasting review"), URL(string: "https://www.hopkinsmedicine.org/news/newsroom/news-releases/2019/12/intermittent-fasting-live-fast-live-longer")!),
        (String(localized: "healthdirect (Australian Government): intermittent fasting"), URL(string: "https://www.healthdirect.gov.au/intermittent-fasting")!),
    ]
}
