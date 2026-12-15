import Foundation

/// One fast: when it started, when it ended (nil while it's still going) and how many hours it aimed for.
struct Fast: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var start: Date
    var end: Date? = nil
    var goalHours: Double

    var isValid: Bool {
        Fasting.startRange.contains(start.timeIntervalSinceReferenceDate) && goalHours.isFinite && Fasting.goalRange.contains(goalHours)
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
/// It lives in Settings → Fasting, and is kept apart from food so it never touches calories or macros.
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
    /// When a fast may have started: 2000 to 2200. A start from a file or an iCloud copy outside that is refused, so a running
    /// fast's length always fits in a `Duration`.
    static let startRange: ClosedRange<TimeInterval> = -31_622_400...6_311_347_200
    /// An ended fast shorter than this was a mis-tap, so it's dropped rather than logged.
    static let shortest: TimeInterval = 60

    /// The fast usually starts at 8 pm, which puts a 16 hour fast's end at midday.
    static let defaultStart = 20 * 60
    static let minutesInDay = 24 * 60

    static func goal(_ data: AppData) -> Double { data.fastGoal ?? defaultGoal }
    /// The tracker is for adults only: false once the age check says the person is under 18.
    static var allowed: Bool {
        UserDefaults.standard.string(forKey: AgeCategory.storageKey).flatMap(AgeCategory.init(rawValue:)).map { $0 == .adult } ?? true
    }
    /// When the daily fast is planned to start, in minutes after midnight.
    static func startMinute(_ data: AppData) -> Int { data.fastFrom ?? defaultStart }
    /// When the planned fast ends and eating starts, in minutes after midnight.
    static func endMinute(start: Int, hours: Double) -> Int { (start + Int((hours * 60).rounded())) % minutesInDay }

    /// "8:00 pm" for 1200, in the reader's own clock format.
    static func clockText(_ minute: Int, calendar: Calendar = .current) -> String {
        let midnight = calendar.startOfDay(for: Date())
        return midnight.addingTimeInterval(TimeInterval(((minute % minutesInDay) + minutesInDay) % minutesInDay * 60))
            .formatted(date: .omitted, time: .shortened)
    }

    /// The latest time the planned fast started, today or yesterday.
    static func lastPlannedStart(_ data: AppData, now: Date = Date(), calendar: Calendar = .current) -> Date {
        let minute = startMinute(data)
        let today = calendar.startOfDay(for: now).addingTimeInterval(TimeInterval(minute * 60))
        return today <= now ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)
    }

    /// The planned start, when it has passed without a fast being started and the planned fast isn't over yet,
    /// so Today can offer to start the fast from then.
    static func missedStart(_ data: AppData, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard current(data) == nil else { return nil }
        let start = lastPlannedStart(data, now: now, calendar: calendar)
        let since = now.timeIntervalSince(start)
        let lastEnd = finished(data).compactMap(\.end).max() ?? .distantPast
        guard since >= shortest, since < goal(data) * 3600, lastEnd <= start else { return nil }
        return start
    }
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
            && (data.fastFrom.map { (0..<minutesInDay).contains($0) } ?? true)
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

    // MARK: What each plan length is good for

    /// What the trials found for fasts of about this length, shown under the plan when it's picked.
    struct PlanNote: Equatable, Sendable {
        let title: String
        let goodFor: String
        let evidence: [String]
    }

    static func note(hours: Double) -> PlanNote {
        switch Int(hours.rounded()) {
        case ..<13:
            PlanNote(title: String(localized: "A gentle start"),
                     goodFor: String(localized: "Building the habit and cutting out late-night snacks."),
                     evidence: [
                        String(localized: "Few trials test a 12 hour fast on its own, so expect small changes. Many adults spread their eating over 15 hours or more a day, so even this can shorten it (Cell Metabolism 2015)."),
                        String(localized: "Around 12 hours is when most people's liver glycogen runs low and the body starts using more fat for energy (Obesity 2018)."),
                     ])
        case 13...15:
            PlanNote(title: String(localized: "A 10 hour eating window"),
                     goodFor: String(localized: "Blood sugar, blood pressure and cholesterol, especially with metabolic syndrome."),
                     evidence: [
                        String(localized: "In 19 adults with metabolic syndrome, 12 weeks of a 10 hour window lowered weight, belly fat, blood pressure and cholesterol. There was no comparison group (Cell Metabolism 2020)."),
                        String(localized: "In a randomised trial of 108 adults with metabolic syndrome, an 8 to 10 hour window on top of usual care gave a small drop in HbA1c (long-term blood sugar) and a little more weight loss over 3 months (Annals of Internal Medicine 2024)."),
                     ])
        case 16...17:
            PlanNote(title: String(localized: "16:8, the most studied plan"),
                     goodFor: String(localized: "Eating a bit less without counting, and blood pressure."),
                     evidence: [
                        String(localized: "Eating only from 10 am to 6 pm, 23 adults with obesity ate about 340 Cal a day less, lost about 2.6% of their weight in 12 weeks and lowered systolic blood pressure by 7 mmHg (Nutrition and Healthy Aging 2018)."),
                        String(localized: "With calories cut too, eating from 7 am to 3 pm led to 2.3 kg more weight loss than a 12 hour window over 14 weeks, and lower diastolic blood pressure (JAMA Internal Medicine 2022)."),
                        String(localized: "On its own, with no other changes, 16:8 did no better for weight than three meals a day, and a little more lean mass was lost (JAMA Internal Medicine 2020)."),
                     ])
        case 18...19:
            PlanNote(title: String(localized: "A 6 hour eating window"),
                     goodFor: String(localized: "Insulin sensitivity, and eating less."),
                     evidence: [
                        String(localized: "Adults with obesity who ate only from 1 pm to 7 pm ate about 550 Cal a day less, lost about 3% of their weight in 8 weeks and had less insulin resistance (Cell Metabolism 2020)."),
                        String(localized: "Men with prediabetes who ate within 6 hours and finished before 3 pm had better insulin sensitivity and blood pressure after 5 weeks, without losing weight (Cell Metabolism 2018)."),
                     ])
        default:
            PlanNote(title: String(localized: "A 4 hour window or longer"),
                     goodFor: String(localized: "The same as a 6 hour window in trials so far, but harder to keep up."),
                     evidence: [
                        String(localized: "Eating only from 3 pm to 7 pm gave the same weight loss and insulin results as a 6 hour window over 8 weeks, with no extra benefit (Cell Metabolism 2020)."),
                        String(localized: "Fasting a whole day is closer to alternate-day fasting, which did only slightly better than cutting calories every day in short trials (BMJ 2025)."),
                        String(localized: "It's harder to reach your protein target in a short window. Talk to your doctor first if you take daily medicine."),
                     ])
        }
    }

    /// A line on when the eating window ends, since earlier windows did better for blood sugar in trials.
    static func timingNote(startMinute: Int) -> String {
        if startMinute <= 15 * 60 && startMinute >= 11 * 60 {
            return String(localized: "Your eating window ends by 3 pm, like the early windows that did best for blood sugar and blood pressure in trials (Cell Metabolism 2018, JAMA Internal Medicine 2022).")
        } else if startMinute > 20 * 60 || startMinute < 5 * 60 {
            return String(localized: "Your eating window ends late. Most trials stopped eating by 7 pm, and one ended it at least 3 hours before bed (Annals of Internal Medicine 2024).")
        }
        return String(localized: "Most trials ended eating between 3 pm and 7 pm. Windows that end earlier did a little better for blood sugar (Cell Metabolism 2018, JAMA Internal Medicine 2022).")
    }

    /// The research in a few lines, shown above the details.
    static var summary: [String] {
        [
            String(localized: "Fasting mostly works by making it easier to eat less. With the same calories, it does about as well as an ordinary diet (BMJ 2025, NEJM 2022)."),
            String(localized: "Eating windows of 6 to 10 hours improved blood sugar, insulin or blood pressure in small trials, mostly in people with prediabetes or metabolic syndrome."),
            String(localized: "Windows that end in the afternoon did better for blood sugar than ones that run late."),
            String(localized: "Going below 6 hours added nothing in trials so far. Keep your protein up, since one 16:8 trial saw more lean mass lost."),
            String(localized: "Most trials were small and lasted weeks or months, so the long-term effects aren't known yet."),
        ]
    }

    // MARK: Sources

    static let sources: [(title: String, url: URL)] = [
        (String(localized: "Semnani-Azad et al., BMJ 2025: intermittent fasting vs other diets, 99 trials"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC12175170/")!),
        (String(localized: "Liu et al., NEJM 2022: calorie restriction with or without time-restricted eating"), URL(string: "https://pubmed.ncbi.nlm.nih.gov/35443107/")!),
        (String(localized: "Lowe et al., JAMA Internal Medicine 2020: 16:8 eating and weight loss"), URL(string: "https://pubmed.ncbi.nlm.nih.gov/32986097/")!),
        (String(localized: "Sutton et al., Cell Metabolism 2018: early time-restricted eating in prediabetes"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5990470/")!),
        (String(localized: "Anton et al., Obesity 2018: flipping the metabolic switch"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5783752/")!),
        (String(localized: "Cienfuegos et al., Cell Metabolism 2020: 4 and 6 hour eating windows"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC9407646/")!),
        (String(localized: "Wilkinson et al., Cell Metabolism 2020: a 10 hour eating window in metabolic syndrome"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC6953486/")!),
        (String(localized: "Manoogian et al., Annals of Internal Medicine 2024: an 8 to 10 hour window in metabolic syndrome"), URL(string: "https://pubmed.ncbi.nlm.nih.gov/39348690/")!),
        (String(localized: "Gabel et al., Nutrition and Healthy Aging 2018: an 8 hour eating window"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC6004924/")!),
        (String(localized: "Jamshed et al., JAMA Internal Medicine 2022: eating from 7 am to 3 pm"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC9361187/")!),
        (String(localized: "Gill and Panda, Cell Metabolism 2015: how long people really eat each day"), URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC4635036/")!),
        (String(localized: "Johns Hopkins Medicine: de Cabo and Mattson's NEJM 2019 fasting review"), URL(string: "https://www.hopkinsmedicine.org/news/newsroom/news-releases/2019/12/intermittent-fasting-live-fast-live-longer")!),
        (String(localized: "healthdirect (Australian Government): intermittent fasting"), URL(string: "https://www.healthdirect.gov.au/intermittent-fasting")!),
    ]
}
