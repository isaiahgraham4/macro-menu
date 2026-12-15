import Foundation

struct WeightEntry: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var date: Date
    var kg: Double
    /// Set when the weight came from Apple Health, so it isn't imported twice or written back.
    var healthID: UUID?
    /// Kilograms of this reading estimated to be water drunk in the hours before and not yet passed (see `WaterWeight`),
    /// worked out when it's logged. Optional so weigh-ins from before the estimate still load.
    var waterKG: Double? = nil
    /// The reading less that water, which is what the trend follows.
    var adjustedKG: Double { kg - (waterKG ?? 0) }
    var isValid: Bool {
        kg.isFinite && (20...400).contains(kg) && (waterKG.map { $0.isFinite && (0...5).contains($0) } ?? true)
            && WeightEntry.dates().contains(date)
    }
    /// When a weigh-in can be dated: from 1 Jan 2000 to a day from now. A reading outside that (a scale with a wrong clock,
    /// say) is left out rather than stretching the trend across decades.
    static let earliest = Date(timeIntervalSince1970: 946_684_800)
    static func dates(now: Date = Date()) -> ClosedRange<Date> { earliest...now.addingTimeInterval(24 * 3600) }
}

/// A weight to aim for, and where you started so progress can be shown.
struct WeightGoal: Codable, Hashable, Sendable {
    var kg: Double
    /// Your trend weight when the goal was set.
    var startKg: Double
    var set: Date
    /// When a weigh-in first took the trend here, so reaching it is only celebrated once.
    var reached: Date?
    var isValid: Bool { (20...400).contains(kg) && (20...400).contains(startKg) }
}

extension AppData {
    /// Marks the goal weight as reached when new weigh-ins are what took the trend there. True the first time only,
    /// and not for a goal set at the weight you're already at.
    mutating func markGoalReached(comparedTo old: AppData) -> Bool {
        guard weightLog != old.weightLog, let goal = weightGoal, goal.reached == nil,
              abs(goal.startKg - goal.kg) > WeightTrend.reachedWithin,
              WeightTrend.goalStatus(goal, points: WeightTrend.points(weightLog))?.direction == .reached,
              WeightTrend.goalStatus(goal, points: WeightTrend.points(old.weightLog))?.direction != .reached else { return false }
        weightGoal?.reached = Date()
        return true
    }
}

/// A smoothed weight trend that looks past day-to-day water swings, and what it says about maintenance calories.
enum WeightTrend {
    struct Point: Hashable, Sendable {
        var date: Date
        /// What the scale said.
        var kg: Double
        var trend: Double
        /// Kilograms of the reading estimated to be recent water, left out of the trend.
        var water: Double = 0
        /// The reading the trend moves towards: the scale less recent water.
        var adjusted: Double { kg - water }
    }

    /// Kilocalories in a kilogram of body weight change, the usual rule of thumb.
    static let caloriesPerKG = 7700.0

    /// How far each day moves the trend towards that day's weight: enough to follow a real change within about a week,
    /// little enough that one salty or dehydrated day doesn't swing it.
    static let dailyWeight = 0.2
    /// The most days filled in between two weigh-ins. Long before this the trend has reached the new reading.
    static let maxGap = 3650

    /// One point per day with a weigh-in (the day's last), smoothed so each day moves the trend a fifth of the way to the scale
    /// (less any water drunk just before, which the scale shows but isn't real weight).
    /// Days between weigh-ins are filled in along a straight line from one reading to the next, so after a gap the trend
    /// moves towards where your weight was heading rather than jumping as if every missing day had weighed the new amount.
    static func points(_ entries: [WeightEntry], calendar: Calendar = .current) -> [Point] {
        let byDay = Dictionary(grouping: entries.filter(\.isValid)) { calendar.startOfDay(for: $0.date) }
        var result: [Point] = []
        for day in byDay.keys.sorted() {
            let entry = byDay[day]!.max { $0.date < $1.date }!
            let kg = entry.kg, water = entry.waterKG ?? 0, adjusted = entry.adjustedKG
            guard let last = result.last else { result.append(Point(date: day, kg: kg, trend: adjusted, water: water)); continue }
            // At most ten years of days are filled in, however far apart the readings are.
            let gap = min(maxGap, max(1, calendar.dateComponents([.day], from: last.date, to: day).day ?? 1))
            var trend = last.trend
            for step in 1...gap {
                let scale = last.adjusted + (adjusted - last.adjusted) * Double(step) / Double(gap)
                trend += dailyWeight * (scale - trend)
            }
            result.append(Point(date: day, kg: kg, trend: trend, water: water))
        }
        return result
    }

    /// Days of staying at `kg` before a trend at `trend` comes within `within` kg of it.
    static func daysToCatchUp(from trend: Double, to kg: Double, within: Double = 0.2) -> Int {
        let gap = abs(kg - trend)
        guard gap > within else { return 0 }
        return Int((log(within / gap) / log(1 - dailyWeight)).rounded(.up))
    }

    /// Why the trend isn't the last weigh-in, when they're 0.1 kg or more apart.
    static func gapText(_ point: Point) -> String? {
        let gap = point.trend - point.adjusted
        guard abs(gap) >= 0.1 else { return nil }
        let days = daysToCatchUp(from: point.trend, to: point.adjusted)
        let amount = abs(gap).number, target = point.adjusted.kgText
        // Whole sentences, so each can be translated as one.
        switch (gap > 0, point.water > 0) {
        case (true, true):
            return String(localized: "Your trend is \(amount) kg above your last weigh-in less recent water, because each day moves it only a fifth of the way to the scale, so one reading doesn't swing it. If you stay around \(target) kg, it catches up in about \(days) days.")
        case (true, false):
            return String(localized: "Your trend is \(amount) kg above your last weigh-in, because each day moves it only a fifth of the way to the scale, so one reading doesn't swing it. If you stay around \(target) kg, it catches up in about \(days) days.")
        case (false, true):
            return String(localized: "Your trend is \(amount) kg below your last weigh-in less recent water, because each day moves it only a fifth of the way to the scale, so one reading doesn't swing it. If you stay around \(target) kg, it catches up in about \(days) days.")
        case (false, false):
            return String(localized: "Your trend is \(amount) kg below your last weigh-in, because each day moves it only a fifth of the way to the scale, so one reading doesn't swing it. If you stay around \(target) kg, it catches up in about \(days) days.")
        }
    }

    /// Trend change per week over the last `days` days, once weigh-ins span at least a week.
    static func weeklyChange(_ points: [Point], days: Int = 28, now: Date = Date(), calendar: Calendar = .current) -> Double? {
        guard let start = calendar.date(byAdding: .day, value: -days, to: now) else { return nil }
        let recent = points.filter { $0.date >= start }
        guard let first = recent.first, let last = recent.last,
              let span = calendar.dateComponents([.day], from: first.date, to: last.date).day, span >= 7 else { return nil }
        return (last.trend - first.trend) / Double(span) * 7
    }

    /// How far you are from a goal weight, and when you'd get there.
    struct GoalStatus: Equatable, Sendable {
        enum Direction: Sendable { case lose, gain, reached }
        /// What the recent trend says about reaching the goal.
        enum Pace: Equatable, Sendable {
            /// Not enough weigh-ins over a week or more to measure a pace.
            case unknown
            /// Moving towards the goal, so `projected` is set.
            case towards
            /// Moving away from the goal.
            case away
            /// Barely moving.
            case flat
            /// Moving towards it, but slowly enough that it's more than five years off.
            case tooFar
        }
        var goal: Double
        /// Today's trend weight.
        var current: Double
        var direction: Direction
        /// Kilograms still to go, never negative.
        var remaining: Double
        /// 0...1, how much of the way from the starting weight you've come.
        var progress: Double
        /// Trend change per week over the last four weeks, signed.
        var weeklyChange: Double?
        var pace: Pace
        /// When the goal is reached if the trend keeps going at its current pace.
        var projected: Date?
    }

    /// Within this many kilograms of the goal counts as there.
    static let reachedWithin = 0.1
    /// A trend that moves less than this per week is treated as flat.
    static let flatPace = 0.05
    static let longestProjectionDays = 5 * 365

    /// Where you stand against a goal weight, from the smoothed trend. Nil until there's a weigh-in.
    static func goalStatus(_ goal: WeightGoal, points: [Point], now: Date = Date(), calendar: Calendar = .current) -> GoalStatus? {
        guard let current = points.last?.trend else { return nil }
        let difference = goal.kg - current
        let remaining = max(0, abs(difference))
        let direction: GoalStatus.Direction = remaining <= reachedWithin ? .reached : (difference < 0 ? .lose : .gain)
        let journey = abs(goal.startKg - goal.kg)
        var progress = 1.0
        if direction != .reached {
            let travelled = (goal.startKg - current) * (goal.startKg > goal.kg ? 1 : -1)
            progress = journey > 0 ? min(1, max(0, travelled / journey)) : 0
        }
        let weekly = weeklyChange(points, now: now, calendar: calendar)
        var status = GoalStatus(goal: goal.kg, current: current, direction: direction, remaining: remaining, progress: progress,
                                weeklyChange: weekly, pace: .unknown, projected: nil)
        guard direction != .reached, let weekly else { return status }
        let towards = difference < 0 ? -weekly : weekly
        if abs(weekly) < flatPace { status.pace = .flat; return status }
        guard towards > 0 else { status.pace = .away; return status }
        if let date = date(toCover: remaining, kgPerWeek: towards, now: now, calendar: calendar) {
            status.pace = .towards; status.projected = date
        } else {
            status.pace = .tooFar
        }
        return status
    }

    /// The date `kg` kilograms are covered at `kgPerWeek`, or nil when that's more than five years away.
    static func date(toCover kg: Double, kgPerWeek: Double, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard kg >= 0, kgPerWeek > 0 else { return nil }
        let days = (kg / kgPerWeek * 7).rounded(.up)
        guard days.isFinite, days <= Double(longestProjectionDays) else { return nil }
        return calendar.date(byAdding: .day, value: Int(days), to: now)
    }

    /// Calories a day below (losing) or above (gaining) what holds your weight steady, for a pace in kg a week.
    static func dailyCalorieDifference(kgPerWeek: Double) -> Double { kgPerWeek * caloriesPerKG / 7 }

    struct Maintenance: Hashable, Sendable {
        var calories: Double
        var loggedDays: Int
        var weighInDays: Int
    }

    /// Calories that would hold your weight steady: average logged intake, less the energy that went into weight change.
    /// Needs at least 10 logged days and two weeks of weigh-ins in the last `days` days (today isn't counted; it's unfinished).
    static func maintenance(logs: [String: [LogEntry]], points: [Point], days: Int = 28, now: Date = Date(), calendar: Calendar = .current) -> Maintenance? {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -days, to: today) else { return nil }
        let dayKeys = (0..<days).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.map(dayKey)
        let intakes = dayKeys.compactMap { key -> Double? in
            guard let entries = logs[key], !entries.isEmpty else { return nil }
            return Nutrition(entries.flatMap(\.items)).cal
        }
        let window = points.filter { $0.date >= start && $0.date < today }
        guard intakes.count >= 10, let first = window.first, let last = window.last,
              let span = calendar.dateComponents([.day], from: first.date, to: last.date).day, span >= 14 else { return nil }
        let intake = intakes.reduce(0, +) / Double(intakes.count)
        let calories = intake - (last.trend - first.trend) * caloriesPerKG / Double(span)
        guard (1000...6000).contains(calories) else { return nil }
        return Maintenance(calories: calories, loggedDays: intakes.count, weighInDays: window.count)
    }
}

extension AppData {
    /// What goes to iCloud: everything except weights read from Apple Health, because Apple doesn't allow health data
    /// from HealthKit to be stored in iCloud. Weights entered in Leanr still sync.
    var forICloud: AppData {
        var copy = self
        if copy.weights != nil { copy.weights = copy.weightLog.filter { $0.healthID == nil } }
        return copy
    }

    /// A copy from iCloud with this device's weights from Apple Health put back, since iCloud never has them.
    func keepingHealthWeights(from local: AppData) -> AppData {
        let fromHealth = local.weightLog.filter { $0.healthID != nil }
        guard !fromHealth.isEmpty else { return self }
        var copy = self
        copy.weights = weightLog.filter { $0.healthID == nil } + fromHealth
        return copy
    }
}

/// Height and weight in the other unit system, for the target calculator. Leanr stores centimetres and kilograms;
/// imperial is only how they're shown and typed.
enum BodyUnits {
    static let cmPerInch = 2.54
    static let lbPerKG = 2.204_622_621_8

    /// Feet and inches to the nearest tenth of an inch, never "5 ft 12 in".
    static func feetInches(cm: Double) -> (feet: Int, inches: Double) {
        let total = (cm / cmPerInch).tenth
        let feet = Int((total / 12).rounded(.down))
        return (feet, (total - Double(feet) * 12).tenth)
    }
    static func cm(feet: Double, inches: Double) -> Double { (feet * 12 + inches) * cmPerInch }
    static func pounds(kg: Double) -> Double { (kg * lbPerKG).tenth }
    static func kg(pounds: Double) -> Double { pounds / lbPerKG }

    static func heightText(cm: Double, imperial: Bool) -> String {
        if imperial { let h = feetInches(cm: cm); return String(localized: "\(h.feet) ft \(h.inches.number) in", comment: "Height in feet and inches") }
        return String(localized: "\(cm.rounded().number) cm")
    }
    static func weightText(kg: Double, imperial: Bool) -> String {
        imperial ? String(localized: "\(pounds(kg: kg).number) lb") : String(localized: "\(kg.tenth.number) kg")
    }
}
