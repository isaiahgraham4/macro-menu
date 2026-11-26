import Foundation

/// Something worth stopping to mark, shown over the app for a few seconds. The goal weight gets the whole screen.
enum Moment: Hashable, Sendable {
    struct Hit: Hashable, Sendable {
        var name: String
        var value: Double
        var target: Double
        var unit: String
        /// `name` is also part of the `celebrated` marks, so it stays as stored; this is for showing.
        var displayName: String { name == "Water" ? String(localized: "Water") : name }
    }
    case targets([Hit])
    /// Every tracked target on target in one day; `Int` is how many.
    case allTargets(Int)
    case streak(Int)
    /// A missed day that didn't end the streak, now that logging has picked up again.
    case streakSaved(Int)
    case meals(Int)
    /// Different restaurants with something logged.
    case restaurants(Int)
    /// Different restaurant menu items logged.
    case menuItems(Int)
    /// Separate days with something from one restaurant logged.
    case regular(name: String, visits: Int)
    case steps(Double, goal: Double)
    /// How far the trend has moved towards a goal weight since it was set.
    case weighIn(moved: Double, losing: Bool, progress: Double, remaining: Double, goal: Double)
    case goalReached(WeightGoal)
    /// Last week, on the first open of a new one.
    case week(logged: Int, onTarget: Int, protein: Int)
    /// The year's review, once it's ready in December.
    case year(Int)
}

extension Moment: Identifiable {
    var id: Self { self }
}

extension Moment {
    /// What a moment says, on its card and on the image it shares.
    struct Copy {
        var icon: String
        var title: String
        /// A number that counts up on the card: its value, the step it counts in, and its unit.
        var figure: (value: Double, step: Double, unit: String)?
        var detail: String
        var progress: Double?
        /// Worth a picture for a story.
        var shareable: Bool
    }

    var copy: Copy {
        switch self {
        case .targets(let hits):
            Copy(icon: "target", title: hits.count == 1 ? String(localized: "\(hits[0].displayName) target hit") : String(localized: "\(hits.count) targets hit"),
                 detail: hits.count == 1 ? String(localized: "\(hits[0].value.number) of \(hits[0].target.number) \(hits[0].unit)") : hits.map(\.displayName).formatted(),
                 shareable: false)
        case .allTargets(let count):
            Copy(icon: "checkmark.seal.fill", title: String(localized: "Every target hit"), detail: String(localized: "All \(count) for the day. That's the whole job."), shareable: true)
        case .streak(let days):
            Copy(icon: "flame.fill", title: String(localized: "\(days) days in a row"), detail: String(localized: "Logging is becoming a habit. Keep it going."), shareable: true)
        case .streakSaved(let days):
            Copy(icon: "shield.fill", title: String(localized: "Streak saved"), detail: String(localized: "One missed day didn't end your \(days) days."), shareable: false)
        case .meals(let count):
            Copy(icon: "fork.knife", title: count == 1 ? String(localized: "First meal logged") : String(localized: "\(count.formatted()) meals logged"),
                 detail: count == 1 ? String(localized: "That's the hard part done.") : String(localized: "It all adds up."), shareable: count > 1)
        case .restaurants(let count):
            Copy(icon: "storefront.fill", title: String(localized: "\(count) restaurants tried"), detail: String(localized: "Every menu in one place, and you're working through them."),
                 shareable: true)
        case .menuItems(let count):
            Copy(icon: "menucard.fill", title: String(localized: "\(count.formatted()) menu items tried"), detail: String(localized: "Different restaurant items logged. Plenty still to try."),
                 shareable: true)
        case .regular(let name, let visits):
            Copy(icon: "fork.knife.circle.fill", title: String(localized: "\(visits) visits to \(name)"),
                 detail: visits >= 25 ? String(localized: "They should know your order by now.") : String(localized: "Logged on \(visits) different days. A regular."), shareable: true)
        case .steps(let steps, let goal):
            Copy(icon: "figure.walk", title: String(localized: "Step goal hit"), detail: String(localized: "\(Steps.text(steps)) steps today, past your \(Steps.text(goal))."), shareable: true)
        case .weighIn(let moved, let losing, let progress, let remaining, let goal):
            Copy(icon: "scalemass.fill", title: losing ? String(localized: "You've lost") : String(localized: "You've gained"), figure: (moved, 0.1, String(localized: "kg", comment: "Kilograms")),
                 detail: String(localized: "\(remaining.number) kg to go until \(goal.number) kg"), progress: progress, shareable: true)
        case .goalReached(let goal):
            Copy(icon: "party.popper.fill", title: String(localized: "Goal reached"), figure: (abs(goal.startKg - goal.kg), 0.1, String(localized: "kg", comment: "Kilograms")),
                 detail: goal.kg < goal.startKg
                    ? String(localized: "lost since you started at \(goal.startKg.number) kg. You're at \(goal.kg.number) kg.", comment: "Follows a figure in kg, e.g. 5 kg / lost since you started…")
                    : String(localized: "gained since you started at \(goal.startKg.number) kg. You're at \(goal.kg.number) kg.", comment: "Follows a figure in kg, e.g. 5 kg / gained since you started…"),
                 shareable: true)
        case .week(let logged, let onTarget, let protein):
            Copy(icon: "calendar", title: String(localized: "\(logged) of 7 days logged"),
                 detail: String(localized: "On or under calories \(onTarget) days, protein hit \(protein).") + " " + String(localized: "Tap for your review."), shareable: true)
        case .year(let year):
            Copy(icon: "sparkles", title: String(localized: "Your \(String(year)) is ready"), detail: String(localized: "Tap to see your year in Leanrrr."), shareable: false)
        }
    }
    /// Tapping the card opens a review rather than closing it.
    var opensReview: Bool {
        switch self {
        case .week, .year: true
        default: false
        }
    }
}

extension Moment {
    /// Days in a row of logging that are worth marking.
    static let streaks = [3, 7, 14, 30, 60, 100, 180, 365]
    /// Meals logged in all that are worth marking.
    static let mealCounts = [1, 10, 25, 50, 100, 250, 500, 1000, 2500]
    /// Different restaurants tried that are worth marking.
    static let restaurantCounts = [3, 5, 10, 15, 25, 40]
    /// Different restaurant menu items tried that are worth marking.
    static let menuItemCounts = [10, 25, 50, 100, 250]
    /// Days at one restaurant that are worth marking.
    static let visitCounts = [5, 10, 25, 50, 100]
    /// More new entries than this at once is a restored backup, not a meal.
    static let mostNewEntries = 12
    /// An at-most target counts as hit from this share of it, up to the target itself.
    private static let closeToLimit = 0.95

    /// Whether a daily figure is on target: at or past an at-least target, or close under an at-most one.
    static func onTarget(_ value: Double, target: Double, minimum: Bool) -> Bool {
        minimum ? value >= target : value >= target * closeToLimit && value <= target
    }
    /// A week with fewer logged days than this isn't worth a card.
    static let fewestWeekDays = 3

    /// Steps that have just passed the goal today, as new counts come in from Health. Only while Leanr is running: a count
    /// that was already past the goal when it first arrived was passed some time before.
    static func stepsReached(before: [String: Double], after: [String: Double], goal: Double, day: String) -> Moment? {
        guard let now = after[day], now >= goal, let earlier = before[day], earlier < goal else { return nil }
        return .steps(now, goal: goal)
    }
}

extension AppData {
    var mealsLogged: Int { logs.values.reduce(0) { $0 + $1.count } }

    /// What's been logged from restaurants: the different ones tried, the different menu items, and the days at each.
    /// `chainNames` puts one brand's menus together (McDonald's in Australia and the US), and names the regulars;
    /// a restaurant without a name still counts as tried.
    struct RestaurantLog: Equatable {
        var tried = 0
        var menuItems = 0
        var visits: [String: Int] = [:]
    }
    func restaurantLog(chainNames: [String: String]) -> RestaurantLog {
        var brands = Set<String>(), items = Set<String>(), days: [String: Set<String>] = [:]
        for (day, entries) in logs {
            for item in entries.flatMap(\.items) where item.food.isRestaurant {
                let name = chainNames[item.food.chain]
                brands.insert(name ?? item.food.chain)
                items.insert("\(name ?? item.food.chain)|\(item.food.name.lowercased())")
                if let name { days[name, default: []].insert(day) }
            }
        }
        return RestaurantLog(tried: brands.count, menuItems: items.count, visits: days.mapValues(\.count))
    }

    /// What this change has just earned, biggest first. Each is marked in `celebrated`, so nothing is earned twice.
    mutating func earnMoments(comparedTo old: AppData, now: Date = Date(), chainNames: [String: String] = [:]) -> [Moment] {
        var earned: [Moment] = []
        if markGoalReached(comparedTo: old), let goal = weightGoal { earned.append(.goalReached(goal)) }
        var marked = celebrated ?? []
        let today = dayKey(now), todayMark = "day:\(today):"
        let hits = targetHits(comparedTo: old, day: today).filter { marked.insert(todayMark + $0.name).inserted }
        // The last target of the day gets the bigger card instead of its own.
        if let count = allTargetsHit(day: today), !hits.isEmpty, marked.insert(todayMark + "All").inserted {
            earned.append(.allTargets(count))
        } else if !hits.isEmpty {
            earned.append(.targets(hits))
        }
        let before = old.mealsLogged, after = mealsLogged
        if after > before, after - before <= Moment.mostNewEntries {
            let streak = widgetCalories.streak(on: now), streakBefore = old.widgetCalories.streak(on: now)
            // The first log today after a missed day is what shows the streak survived it.
            let yesterday = Calendar(identifier: .gregorian).date(byAdding: .day, value: -1, to: now).map { dayKey($0) } ?? ""
            if (old.logs[today] ?? []).isEmpty, widgetCalories.protectedDays(on: now).contains(yesterday), streak >= Moment.streaks[0],
               marked.insert(todayMark + "Saved").inserted {
                earned.append(.streakSaved(streak))
            }
            if let days = Moment.streaks.last(where: { streakBefore < $0 && streak >= $0 }), marked.insert("streak:\(days)").inserted {
                earned.append(.streak(days))
            }
            if let count = Moment.mealCounts.last(where: { before < $0 && after >= $0 }), marked.insert("meals:\(count)").inserted {
                earned.append(.meals(count))
            }
            let places = restaurantLog(chainNames: chainNames), placesBefore = old.restaurantLog(chainNames: chainNames)
            if let count = Moment.restaurantCounts.last(where: { placesBefore.tried < $0 && places.tried >= $0 }), marked.insert("restaurants:\(count)").inserted {
                earned.append(.restaurants(count))
            }
            if let count = Moment.menuItemCounts.last(where: { placesBefore.menuItems < $0 && places.menuItems >= $0 }), marked.insert("items:\(count)").inserted {
                earned.append(.menuItems(count))
            }
            for (name, visits) in places.visits.sorted(by: { $0.key < $1.key }) {
                let before = placesBefore.visits[name] ?? 0
                if let count = Moment.visitCounts.last(where: { before < $0 && visits >= $0 }), marked.insert("regular:\(name):\(count)").inserted {
                    earned.append(.regular(name: name, visits: count))
                }
            }
        }
        // Yesterday's targets no longer matter, so only milestones are kept for good.
        marked = marked.filter { !$0.hasPrefix("day:") || $0.hasPrefix(todayMark) }
        if !marked.isEmpty || celebrated != nil { celebrated = marked }
        return earned
    }

    /// Last week's card, the first time Leanr opens in a new week, when enough of it was logged. Nil otherwise or once shown.
    mutating func offerWeek(now: Date = Date(), calendar: Calendar = .current) -> Moment? {
        guard let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
              let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else { return nil }
        let mark = "week:\(dayKey(weekStart))"
        guard !(celebrated ?? []).contains(mark) else { return nil }
        let goals = goalSets.first { $0.id == activeGoal } ?? goalSets[0]
        let review = WeeklyReview.make(self, goals: goals, ending: yesterday, calendar: calendar)
        guard review.loggedDays >= Moment.fewestWeekDays else { return nil }
        celebrated = (celebrated ?? []).union([mark])
        return .week(logged: review.loggedDays, onTarget: review.calorieDays, protein: review.proteinDays)
    }

    /// This year's review card, the first open once it's ready, with enough of the year logged. Nil otherwise or once shown.
    mutating func offerYear(now: Date = Date(), calendar: Calendar = .current) -> Moment? {
        guard let year = YearReview.showing(on: now, calendar: calendar) else { return nil }
        let mark = "year:\(year)"
        guard !(celebrated ?? []).contains(mark),
              YearReview.make(self, year: year).days >= YearReview.fewestDays else { return nil }
        celebrated = (celebrated ?? []).union([mark])
        return .year(year)
    }

    /// The keys of the daily targets that are tracked: the macros, and anything else with an at-least target.
    private func trackedTargets(_ goals: Goals) -> [(key: String, target: Double, minimum: Bool)] {
        nutrientNames.compactMap { nutrient in
            let minimum = goals.minimums.contains(nutrient.key)
            guard nutrient.key != "cal", ["p", "c", "f"].contains(nutrient.key) || minimum, let target = goals.values[nutrient.key] else { return nil }
            return (nutrient.key, target, minimum)
        }
    }

    /// How many targets there are when every one of them is on target today, with at least two to hit. Nil otherwise.
    private func allTargetsHit(day: String) -> Int? {
        let goals = goalSets.first { $0.id == activeGoal } ?? goalSets[0]
        let tracked = trackedTargets(goals), total = Nutrition((logs[day] ?? []).flatMap(\.items))
        guard tracked.count >= 2, tracked.allSatisfy({ Moment.onTarget(total.value($0.key), target: $0.target, minimum: $0.minimum) }) else { return nil }
        return tracked.count
    }

    /// Macro targets, other at-least targets and water that this change has brought onto target today.
    private func targetHits(comparedTo old: AppData, day: String) -> [Moment.Hit] {
        let goals = goalSets.first { $0.id == activeGoal } ?? goalSets[0]
        let total = Nutrition((logs[day] ?? []).flatMap(\.items)), earlier = Nutrition((old.logs[day] ?? []).flatMap(\.items))
        var hits = trackedTargets(goals).compactMap { key, target, minimum -> Moment.Hit? in
            guard total.value(key) > earlier.value(key), Moment.onTarget(total.value(key), target: target, minimum: minimum),
                  !Moment.onTarget(earlier.value(key), target: target, minimum: minimum),
                  let nutrient = nutrientNames.first(where: { $0.key == key }) else { return nil }
            return Moment.Hit(name: nutrient.label, value: total.value(key), target: target, unit: nutrient.unit)
        }
        let water = Water.total(self, on: day), waterBefore = Water.total(old, on: day), waterTarget = Water.target(self)
        if water >= waterTarget, waterBefore < waterTarget {
            hits.append(Moment.Hit(name: "Water", value: water, target: waterTarget, unit: String(localized: "mL", comment: "Millilitres")))
        }
        return hits
    }

    /// How a new weigh-in stands against the goal weight. Nil with no goal, once there, or with nothing gained on it yet.
    var weighInMoment: Moment? {
        guard let goal = weightGoal, let status = WeightTrend.goalStatus(goal, points: WeightTrend.points(weightLog)),
              status.direction != .reached else { return nil }
        let losing = goal.kg < goal.startKg
        let moved = ((goal.startKg - status.current) * (losing ? 1 : -1)).tenth
        guard moved > 0 else { return nil }
        return .weighIn(moved: moved, losing: losing, progress: status.progress, remaining: status.remaining, goal: goal.kg)
    }
}

/// A milestone on the achievements shelf: earned, or the next one to reach.
struct Achievement: Identifiable, Equatable, Sendable {
    enum Group: String, CaseIterable, Sendable {
        case streaks = "Streaks", meals = "Meals logged", restaurants = "Restaurants", regulars = "Regulars", weight = "Weight"
    }
    var group: Group
    var moment: Moment
    var earned: Bool
    /// How far there is to go, for one not earned yet.
    var left: String?
    var progress: Double?
    var id: Moment { moment }
}

extension AppData {
    /// Everything earned so far and the next of each kind, worked out from what's logged so that it covers milestones
    /// reached before the shelf existed.
    func achievements(now: Date = Date(), chainNames: [String: String] = [:]) -> [Achievement] {
        let snapshot = widgetCalories
        let best = TrackingStreak.best(days: snapshot.trackingDays), current = snapshot.streak(on: now), meals = mealsLogged
        func ladder(_ group: Achievement.Group, _ steps: [Int], reached: Int, towards: Int, toGo: (Int) -> String, moment: (Int) -> Moment) -> [Achievement] {
            var shelf = steps.filter { reached >= $0 }.map { Achievement(group: group, moment: moment($0), earned: true) }
            if let next = steps.first(where: { reached < $0 && towards < $0 }) {
                let gap = next - towards
                shelf.append(Achievement(group: group, moment: moment(next), earned: false, left: toGo(gap),
                                         progress: Double(towards) / Double(next)))
            }
            return shelf
        }
        var all = ladder(.streaks, Moment.streaks, reached: best, towards: current, toGo: { String(localized: "\($0) days to go") }, moment: Moment.streak)
            + ladder(.meals, Moment.mealCounts, reached: meals, towards: meals, toGo: { String(localized: "\($0) meals to go") }, moment: Moment.meals)
        let places = restaurantLog(chainNames: chainNames)
        if places.tried > 0 {
            all += ladder(.restaurants, Moment.restaurantCounts, reached: places.tried, towards: places.tried, toGo: { String(localized: "\($0) restaurants to go") }, moment: Moment.restaurants)
                + ladder(.restaurants, Moment.menuItemCounts, reached: places.menuItems, towards: places.menuItems, toGo: { String(localized: "\($0) items to go") }, moment: Moment.menuItems)
        }
        // The highest each restaurant has reached, most visited first, and the next one up at the favourite.
        let regulars = places.visits.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        for (name, visits) in regulars {
            if let top = Moment.visitCounts.last(where: { visits >= $0 }) {
                all.append(Achievement(group: .regulars, moment: .regular(name: name, visits: top), earned: true))
            }
        }
        if let (name, visits) = regulars.first, let next = Moment.visitCounts.first(where: { visits < $0 }) {
            all.append(Achievement(group: .regulars, moment: .regular(name: name, visits: next), earned: false,
                                   left: String(localized: "\(next - visits) more visits to go"), progress: Double(visits) / Double(next)))
        }
        if let goal = weightGoal, let status = WeightTrend.goalStatus(goal, points: WeightTrend.points(weightLog)) {
            let reached = goal.reached != nil || status.direction == .reached
            all.append(Achievement(group: .weight, moment: .goalReached(goal), earned: reached,
                                   left: reached ? nil : String(localized: "\(status.remaining.number) kg to go"), progress: reached ? nil : status.progress))
        }
        return all
    }
}
