import Foundation

// The rules behind three Even Leanrrr features, kept free of SwiftUI, CoreLocation and notifications so they can be
// checked on their own. AppServices and ContentView do the side effects.

/// The lowest daily calorie target Leanrrr will work out for anyone, by the calculator or by adaptive targets.
enum CalorieFloor {
    static let value = 1200.0

    /// Maintenance plus the goal's adjustment, held at the floor when a deficit would take it lower. A maintenance
    /// already under the floor is left alone rather than raised, since that's what the person burns.
    static func target(maintenance: Double, adjustment: Double) -> Double {
        let target = maintenance + adjustment
        return adjustment < 0 ? max(target, min(value, maintenance)) : target
    }

    /// True when the floor, not the chosen pace, decided the target.
    static func holds(maintenance: Double, adjustment: Double) -> Bool {
        target(maintenance: maintenance, adjustment: adjustment) > maintenance + adjustment
    }
}

/// Adaptive targets: once a week, nudge the daily calorie target toward measured maintenance plus the chosen pace
/// (the calculator's Goal, saved as `calc.adjustment`). Needs the weight trend and enough logging to measure maintenance.
enum AdaptiveTargets {
    static let onKey = "leanr.adaptive.on"
    static let lastCheckKey = "leanr.adaptive.lastCheck"
    /// The last change made, "2,050 → 1,950 Cal on 3 Dec", for Settings.
    static let lastChangeKey = "leanr.adaptive.lastChange"
    /// The pace taken from a hand-set target, for people who never chose one in Calculate my macros.
    static let paceKey = "leanr.adaptive.pace"
    /// Where Calculate my macros saves its Goal.
    static let calculatorKey = "calc.adjustment"
    static let interval: TimeInterval = 7 * 24 * 3600
    /// At most this much in one week, so a noisy fortnight of weigh-ins can't swing the target.
    static let maxStep = 150.0
    /// Smaller differences are left alone.
    static let minChange = 50.0
    /// Never set a target below this.
    static let floor = CalorieFloor.value
    /// The fastest pace Leanrrr offers, about 1 kg a week either way.
    static let maxPace = 1100.0

    /// The pace to aim for: the calculator's Goal when one was chosen there, otherwise the pace already worked out from
    /// a hand-set target, otherwise the gap the current target has from measured maintenance (so a deficit someone typed
    /// in themselves is kept, not walked back up to maintenance). `derived` is set when a new pace was worked out and
    /// should be saved.
    static func pace(calculator: Double?, saved: Double?, current: Double, maintenance: Double) -> (pace: Double, derived: Bool) {
        if let calculator { return (calculator, false) }
        if let saved { return (saved, false) }
        guard current.isFinite, maintenance.isFinite, current > 0, maintenance > 0 else { return (0, false) }
        return (min(max(((current - maintenance) / 25).rounded() * 25, -maxPace), maxPace), true)
    }

    static func isDue(lastCheck: Date?, now: Date) -> Bool {
        lastCheck.map { now.timeIntervalSince($0) >= interval } ?? true
    }

    /// The new calorie target, or nil when the current one is close enough.
    static func proposal(current: Double, maintenance: Double, adjustment: Double) -> Double? {
        guard current.isFinite, maintenance.isFinite, adjustment.isFinite, current > 0, maintenance > 0 else { return nil }
        let goal = CalorieFloor.target(maintenance: maintenance, adjustment: adjustment)
        let gap = goal - current
        guard abs(gap) >= minChange else { return nil }
        let new = max(((current + min(max(gap, -maxStep), maxStep)) / 10).rounded() * 10, min(floor, goal))
        return new == current ? nil : new
    }

    /// The target values with the new calories. Protein and fat stay put; carbs take the difference (4 Cal a gram).
    static func values(_ values: [String: Double], calories: Double) -> [String: Double] {
        var updated = values
        if let old = values["cal"], let carbs = values["c"] {
            updated["c"] = max(0, (carbs + (calories - old) / 4).rounded())
        }
        updated["cal"] = calories
        return updated
    }
}

/// Menu change alerts: when a menu update lands, say which of your pinned foods or saved-meal items changed or left the menu.
enum MenuChangeAlerts {
    static let onKey = "leanr.menuAlerts.on"
    static let idPrefix = "menu.change."
    /// Smaller changes (rounding, a relabelled serve) aren't worth a notification.
    static let calorieThreshold = 20.0
    static let proteinThreshold = 3.0

    struct Change: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case removed, changed(oldCal: Double, newCal: Double) }
        var name: String
        var kind: Kind
    }

    /// Changes to the watched foods between two versions of a menu. Foods that weren't on the old menu are ignored.
    static func changes(watched: [Food], old: MenuCatalog, new: MenuCatalog) -> [Change] {
        let before = Dictionary(old.foods.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let after = Dictionary(new.foods.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>(), found: [Change] = []
        for food in watched where seen.insert(food.id).inserted {
            guard let was = before[food.id] else { continue }
            if let now = after[food.id] {
                if abs(now.cal - was.cal) >= calorieThreshold || abs(now.p - was.p) >= proteinThreshold {
                    found.append(Change(name: was.name, kind: .changed(oldCal: was.cal, newCal: now.cal)))
                }
            } else {
                found.append(Change(name: was.name, kind: .removed))
            }
        }
        return found
    }

    /// The notification: one change spelled out, or a count.
    static func message(_ changes: [Change]) -> (title: String, body: String)? {
        guard let first = changes.first else { return nil }
        if changes.count > 1 {
            let names = changes.prefix(3).map(\.name).joined(separator: ", ")
            return (String(localized: "\(changes.count) of your foods changed"),
                    String(localized: "\(names) changed on the latest menus. Open Leanrrr to see the new numbers."))
        }
        switch first.kind {
        case .removed:
            return (String(localized: "\(first.name) is off the menu"),
                    String(localized: "It’s gone from the latest menu. What you’ve logged keeps its numbers."))
        case .changed(let old, let new):
            return (String(localized: "\(first.name) changed"),
                    String(localized: "Now \(Int(new.rounded())) Cal, was \(Int(old.rounded())). Leanrrr has the new numbers."))
        }
    }
}

/// Travel mode: switch to the menus of the country you're in, and back again when you're home.
enum TravelMode {
    static let onKey = "leanr.travel.on"
    /// The country you were using before travel mode switched, so it can switch back.
    static let homeKey = "leanr.travel.home"
    /// The country the phone was last found in. Travel mode only acts when this changes, so choosing another
    /// country's menus by hand (browsing US menus from home) isn't undone.
    static let lastCountryKey = "leanr.travel.lastCountry"

    enum Action: Equatable, Sendable { case none, switchTo(MenuRegion), returnHome(MenuRegion) }

    /// What to do on finding yourself in `country` (an ISO code from the location). `deviceCountry` is the phone's own
    /// region setting: on the first check after travel mode is switched on there's no last country, and being in the
    /// phone's own country means you're home, so menus chosen by hand (US menus browsed from Australia) are kept.
    static func action(current: MenuRegion, country: String?, lastCountry: String?, home: MenuRegion?,
                       deviceCountry: String? = nil) -> Action {
        guard let code = country?.uppercased(), code != lastCountry?.uppercased() else { return .none }
        if lastCountry == nil, home == nil, code == deviceCountry?.uppercased() { return .none }
        let here = MenuRegion(rawValue: code)
        if let home, home != current, code == home.rawValue { return .returnHome(home) }
        // A country Leanrrr has no menus for leaves things as they are.
        guard let here, here != current else { return .none }
        return .switchTo(here)
    }
}
