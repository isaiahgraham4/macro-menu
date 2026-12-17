import Foundation

/// The calorie bank (Even Leanrrr): eat a bit under your target on some days and save the difference for a bigger meal
/// out later in the week. Kept free of SwiftUI so the rules can be checked on their own.
///
/// - The week runs Monday to Sunday, and the bank starts empty every Monday.
/// - Each day before today that has something logged adds what was left under its calorie target, at most `daySave`,
///   so one barely-logged day can't fill the bank. A day over its target takes the difference back out.
/// - The bank never holds more than the weekly limit, or less than nothing.
/// - Nothing is spent until the bank is used on a day. Opened ("Use today"), that day's target becomes target + balance.
///   Not opened, it still covers a day that goes over its own target, but only by what the day went over (up to the
///   balance), so the target never jumps past what was eaten. What you don't eat of it stays banked; what you go over
///   comes off the next day's balance, like any other day.
/// - Days without anything logged don't count either way, and nor do days logged under `fullDay` of their target: those
///   are far more likely a forgotten meal than eating that little, so forgetting to log doesn't bank calories.
/// - A day that saved `checkAbove` or more is named on Today, so a meal missed there can be logged.
enum CalorieBank {
    struct Settings: Codable, Equatable, Sendable {
        /// The most the bank holds in one week.
        var limit: Double = CalorieBank.defaultLimit
        /// Days the bank was opened on ("2026-12-18"), kept for the last few weeks.
        var opened: [String] = []
    }

    static let defaultLimit = 1000.0
    static let limits: [Double] = [500, 750, 1000, 1500]
    /// The most one day can add.
    static let daySave = 500.0
    /// A day logged under this share of its calorie target doesn't count: it's probably missing a meal.
    static let fullDay = 0.6
    /// A day that saved this much or more is worth checking for a missed meal.
    static let checkAbove = 400.0
    /// Days the bank was opened on are kept this long, then dropped.
    static let keepDays = 35

    static func isOn(_ data: AppData) -> Bool { data.calorieBank != nil }

    /// Monday-first Gregorian calendar in the given time zone, so the week is the same everywhere.
    static func weekCalendar(_ calendar: Calendar = .current) -> Calendar {
        var week = Calendar(identifier: .gregorian)
        week.timeZone = calendar.timeZone
        week.firstWeekday = 2
        week.minimumDaysInFirstWeek = 4
        return week
    }

    /// The days of `date`'s week before `date`, Monday first. Empty on a Monday.
    static func earlierDays(before date: Date, calendar: Calendar = .current) -> [String] {
        let week = weekCalendar(calendar)
        let today = week.startOfDay(for: date)
        guard let monday = week.dateInterval(of: .weekOfYear, for: today)?.start else { return [] }
        var days: [String] = []
        var day = monday
        while day < today {
            days.append(key(day, calendar: week))
            guard let next = week.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }

    /// One earlier day's part in the balance: what it added (or, when negative, took away).
    struct Day: Equatable, Sendable {
        var day: String
        var saved: Double
    }

    /// What's banked going into `date`, the running total over the earlier days of its week, and what each counted day
    /// added or took. Zero and no days when the bank is off.
    static func ledger(_ data: AppData, goals: Goals, before date: Date, calendar: Calendar = .current) -> (balance: Double, days: [Day]) {
        guard let settings = data.calorieBank else { return (0, []) }
        var balance = 0.0, days: [Day] = []
        for day in earlierDays(before: date, calendar: calendar) {
            let items = (data.logs[day] ?? []).flatMap(\.items)
            guard !items.isEmpty, let target = (data.dayGoals[day] ?? goals).values["cal"] else { continue }
            let eaten = Nutrition(items).cal
            guard eaten >= target * fullDay else { continue }
            // The same on a day the bank was open: its target was target + balance, so what's left of that is
            // balance + (target - eaten), and going over takes from the balance.
            let next = min(settings.limit, max(0, balance + min(target - eaten, daySave)))
            days.append(Day(day: day, saved: next - balance))
            balance = next
        }
        return (balance, days)
    }

    static func balance(_ data: AppData, goals: Goals, before date: Date, calendar: Calendar = .current) -> Double {
        ledger(data, goals: goals, before: date, calendar: calendar).balance
    }

    /// The day that saved the most, when it saved `checkAbove` or more, to check for a meal that wasn't logged.
    static func dayToCheck(_ data: AppData, goals: Goals, before date: Date, calendar: Calendar = .current) -> Day? {
        ledger(data, goals: goals, before: date, calendar: calendar).days.filter { $0.saved >= checkAbove }.max { $0.saved < $1.saved }
    }

    static func isOpen(_ data: AppData, on day: String) -> Bool { data.calorieBank?.opened.contains(day) == true }

    /// How far `date` went over its own calorie target (`goals`, the targets for that day), with the bank on. Zero when
    /// it didn't, or nothing is logged.
    static func overBy(_ data: AppData, goals: Goals, on date: Date, calendar: Calendar = .current) -> Double {
        guard isOn(data), let target = goals.values["cal"] else { return 0 }
        let items = (data.logs[key(date, calendar: calendar)] ?? []).flatMap(\.items)
        return items.isEmpty ? 0 : max(0, Nutrition(items).cal - target)
    }

    static func isOver(_ data: AppData, goals: Goals, on date: Date, calendar: Calendar = .current) -> Bool {
        overBy(data, goals: goals, on: date, calendar: calendar) > 0
    }

    /// The calories the bank adds to `date`'s target: all of its balance when the bank was opened that day; otherwise
    /// what the day went over, up to the balance; otherwise nothing.
    static func extra(_ data: AppData, goals: Goals, on date: Date, calendar: Calendar = .current) -> Double {
        let over = overBy(data, goals: goals, on: date, calendar: calendar)
        let opened = isOpen(data, on: key(date, calendar: calendar))
        guard opened || over > 0 else { return 0 }
        let balance = balance(data, goals: goals, before: date, calendar: calendar)
        return opened ? balance : min(over, balance)
    }

    /// Opens or closes the bank for a day, and drops days older than `keepDays`.
    static func setting(open: Bool, on date: Date, in data: inout AppData, calendar: Calendar = .current) {
        guard var settings = data.calorieBank else { return }
        let day = key(date, calendar: calendar)
        settings.opened.removeAll { $0 == day }
        if open { settings.opened.append(day) }
        if let cutoff = calendar.date(byAdding: .day, value: -keepDays, to: date) {
            let oldest = key(cutoff, calendar: calendar)
            settings.opened.removeAll { $0 < oldest }
        }
        settings.opened.sort()
        data.calorieBank = settings
    }

    /// The most days kept as opened: far more than `keepDays`, since a merge joins two devices' lists before either drops old ones.
    static let maxOpened = 366
    /// How far ahead of today a day may be opened: the bank only opens on today, and two days covers time zones apart.
    static let daysAhead = 2

    static func isValid(_ data: AppData, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let settings = data.calorieBank else { return true }
        let latest = calendar.date(byAdding: .day, value: daysAhead, to: now).map { key($0, calendar: calendar) } ?? ""
        return settings.limit.isFinite && limits.contains(settings.limit) && settings.opened.count <= maxOpened
            && settings.opened.allSatisfy { Water.isDayKey($0) && $0 <= latest }
    }

    /// The settings with days opened too far ahead closed and only the latest `maxOpened` kept, so saved data that was
    /// fine before these limits still loads.
    static func withinLimits(_ settings: Settings?, now: Date = Date(), calendar: Calendar = .current) -> Settings? {
        guard var settings else { return nil }
        let latest = calendar.date(byAdding: .day, value: daysAhead, to: now).map { key($0, calendar: calendar) } ?? ""
        settings.opened = Array(settings.opened.filter { $0 <= latest }.sorted().suffix(maxOpened))
        return settings
    }

    /// What a backup or another device's copy may change without Even Leanrrr: it can turn the bank off or close days, but not
    /// turn it on or open days. A bank already on here stays on, as it does when a subscription lapses.
    static func withoutPremium(_ incoming: Settings?, over current: Settings?) -> Settings? {
        guard var incoming, let current else { return nil }
        incoming.opened = incoming.opened.filter(current.opened.contains)
        return incoming
    }

    /// Both copies' open days, for a sync merge. A copy with the bank off takes the other's settings.
    static func merged(_ current: Settings?, _ incoming: Settings?) -> Settings? {
        guard var current else { return incoming }
        guard let incoming else { return current }
        current.opened = Array(Set(current.opened).union(incoming.opened)).sorted()
        return current
    }

    static func key(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
