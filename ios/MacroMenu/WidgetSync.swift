import Foundation
#if os(iOS)
import WidgetKit
import OSLog
#endif

extension AppData {
    var widgetCalories: WidgetCalories {
        let goal = goalSets.first { $0.id == activeGoal } ?? goalSets.first
        var snapshot = WidgetCalories(target: goal?.values["cal"], dailyCalories: logs.mapValues {
            Nutrition($0.flatMap(\.items)).cal
        })
        let targets = nutrientNames.compactMap { nutrient -> WidgetNutrientTarget? in
            guard nutrient.key != "cal", let target = goal?.values[nutrient.key] else { return nil }
            return WidgetNutrientTarget(id: nutrient.key, name: nutrient.label, unit: nutrient.unit,
                                        target: target, minimum: goal?.minimums.contains(nutrient.key) == true)
        }
        snapshot.nutrientTargets = targets
        if let goal {
            let now = Date(), banked = CalorieBank.extra(self, goals: goal, on: now)
            if banked > 0 { snapshot.bankExtra = [dayKey(now): banked] }
        }
        snapshot.trackedDays = logs.filter { !$0.value.flatMap(\.items).isEmpty }.keys.sorted()
        snapshot.dailyNutrients = logs.mapValues { entries in
            let total = Nutrition(entries.flatMap(\.items))
            let keys = Set(targets.map(\.id)).union(["p", "c", "f"])
            return Dictionary(uniqueKeysWithValues: keys.map { ($0, total.value($0)) })
        }
        snapshot.dailyPartialNutrients = logs.mapValues { entries in
            let total = Nutrition(entries.flatMap(\.items))
            let keys = Set(targets.map(\.id)).union(["p", "c", "f"])
            return keys.filter { key in
                !entries.isEmpty && (total.isPartial(key) || (!["p", "c", "f"].contains(key) && total.nut[key] == nil))
            }.sorted()
        }
        return snapshot
    }
}

extension AppStore {
    /// What the Log again widget can log: the usual meal for each meal time, then pinned foods.
    /// With `nutrients`, each also carries those nutrients, for the widgets that total them.
    func quickLogOptions(now: Date = Date(), nutrients keys: [String] = []) -> [WidgetQuickLog] {
        func nutrients(_ items: [Portion]) -> [String: Double]? {
            guard !keys.isEmpty else { return nil }
            let total = Nutrition(items)
            return Dictionary(uniqueKeysWithValues: keys.map { ($0, total.value($0)) })
        }
        let today = data.logs[dayKey(now)] ?? []
        var options: [WidgetQuickLog] = MealTime.allCases.compactMap { meal in
            guard let usual = Assistant.usual(meal, logs: data.logs, now: now) else { return nil }
            let logged = today.contains { $0.mealTime == meal && $0.name == usual.name }
            return WidgetQuickLog(id: "usual:\(meal.rawValue)", name: usual.name, calories: Nutrition(usual.items).cal,
                                  mealTime: meal.rawValue, lastLogged: logged ? dayKey(now) : nil, nutrients: nutrients(usual.items))
        }
        options += pinnedFoods.map { food in
            let logged = today.contains { $0.items.contains { $0.food.id == food.id } }
            return WidgetQuickLog(id: "pin:\(food.id)", name: food.name, calories: food.cal, lastLogged: logged ? dayKey(now) : nil,
                                  nutrients: nutrients([Portion(food: food)]))
        }
        return options
    }

    /// The planned meals still to log on `now`'s day, breakfast first, for the Planned widget.
    func plannedOptions(now: Date = Date(), nutrients keys: [String] = []) -> [WidgetQuickLog] {
        let planned = MealPlan.entries(data, on: dayKey(now))
        let order = MealTime.allCases
        return planned.sorted { (order.firstIndex(of: $0.mealTime ?? .snacks) ?? 9) < (order.firstIndex(of: $1.mealTime ?? .snacks) ?? 9) }
            .map { entry in
                let total = Nutrition(entry.items)
                return WidgetQuickLog(id: "plan:\(entry.id.uuidString)", name: entry.name, calories: total.cal, mealTime: (entry.mealTime ?? .snacks).rawValue,
                                      nutrients: keys.isEmpty ? nil : Dictionary(uniqueKeysWithValues: keys.map { ($0, total.value($0)) }))
            }
    }

    /// Today for Apple Watch: calories, protein and water against their targets, and the Log again widget's options.
    func watchSnapshot(now: Date = Date()) -> WatchSnapshot {
        let key = dayKey(now), eaten = Nutrition((data.logs[key] ?? []).flatMap(\.items))
        let target = data.dayGoals[key] ?? goals
        let options = quickLogOptions(now: now).map { option -> WatchSnapshot.Option in
            var protein = 0.0
            if option.isUsual, let meal = option.mealTime.flatMap(MealTime.init(rawValue:)), let usual = Assistant.usual(meal, logs: data.logs, now: now) {
                protein = Nutrition(usual.items).p
            } else if let food = pinnedFoods.first(where: { "pin:\($0.id)" == option.id }) {
                protein = food.p
            }
            return WatchSnapshot.Option(id: option.id, name: option.name, calories: option.calories, protein: protein, loggedToday: option.lastLogged == key)
        }
        let banked = CalorieBank.extra(data, goals: goals, on: now)
        return WatchSnapshot(day: key, calories: eaten.cal, calorieTarget: target.values["cal"].map { $0 + banked }, protein: eaten.p, proteinTarget: target.values["p"],
                             water: Water.total(data, on: key), waterTarget: Water.target(data), glass: Water.glass(data), options: options,
                             energy: widgetEnergy[key].flatMap { $0 > 0 ? $0 : nil })
    }

    /// Logs one of the widget's options: a usual meal to its own meal time, or a serving of a pinned food to the meal time it is at `date`.
    /// The same thing logged in the last 10 seconds is taken as a double tap, since the widget can take a moment to show its tick.
    /// Each entry keeps the time of its tap, so queued taps are compared with each other rather than with when they were logged.
    @discardableResult func logAgain(_ option: String, at date: Date = Date()) -> Bool {
        func justLogged(_ name: String) -> Bool {
            (data.logs[dayKey(date)] ?? []).contains { $0.name == name && abs($0.time.timeIntervalSince(date)) < 10 }
        }
        if option.hasPrefix("usual:"), let meal = MealTime(rawValue: String(option.dropFirst(6))),
           let usual = Assistant.usual(meal, logs: data.logs, now: date) {
            guard !justLogged(usual.name) else { return false }
            return log(QuickLog.copies(usual.items), name: usual.name, date: date, mealTime: meal, time: date)
        }
        // A planned meal for today: logged now, which takes it off the plan, so a second tap finds nothing.
        if option.hasPrefix("plan:"), let id = UUID(uuidString: String(option.dropFirst(5))),
           MealPlan.entries(data, on: dayKey(date)).contains(where: { $0.id == id }) {
            return logPlanned([id], on: date)
        }
        if let amount = WidgetCalories.waterAmount(option) {
            return addWater(amount, on: date, at: date)
        }
        // The Fasting widget's buttons. Starting needs no fast going, and ending needs one, so a double tap does nothing.
        if let start = WidgetCalories.fastStartTime(option, tappedAt: date) {
            return Fasting.allowed && startFast(at: start)
        }
        if option == WidgetCalories.fastEndOption {
            return endFast(at: date)
        }
        if option.hasPrefix("pin:"), let food = pinnedFoods.first(where: { "pin:\($0.id)" == option }) {
            guard !justLogged(food.name) else { return false }
            return log([Portion(food: food)], name: food.name, date: date, mealTime: .suggested(at: date), time: date)
        }
        return false
    }

    /// Logs requests the widget had to queue, then clears them. Returns how many were logged.
    @discardableResult func applyQueuedQuickLogs(_ requests: [QuickLogQueue.Request]) -> Int {
        requests.filter { logAgain($0.option, at: $0.date) }.count
    }

    func refreshWidgets() {
        widgetsRefreshed?()
        #if os(iOS)
        guard let url = WidgetCalories.fileURL else { return }
        do {
            if loadError != nil {
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                    WidgetCalories.allKinds.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0) }
                }
                return
            }
            var snapshot = data.widgetCalories
            snapshot.accent = AppAccent.resolvedRaw(UserDefaults.standard.string(forKey: AppAccent.storageKey) ?? AppAccent.standard.rawValue)
            snapshot.premiumUnlocked = Premium.isUnlocked
            // The nutrients the widgets total, so a tap on a widget can be shown in them before Leanr runs.
            let nutrientKeys = Set((snapshot.nutrientTargets ?? []).map(\.id)).union(["p", "c", "f"]).sorted()
            snapshot.quickLogOptions = quickLogOptions(nutrients: nutrientKeys)
            snapshot.planned = plannedOptions(nutrients: nutrientKeys)
            snapshot.plannedDay = dayKey(Date())
            // Tomorrow's too, for the widget's midnight entry.
            if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) {
                snapshot.plannedNext = plannedOptions(now: tomorrow, nutrients: nutrientKeys)
                snapshot.plannedNextDay = dayKey(tomorrow)
            }
            snapshot.steps = widgetSteps.isEmpty ? nil : widgetSteps
            snapshot.activeEnergy = widgetEnergy.isEmpty ? nil : widgetEnergy
            snapshot.stepGoal = data.stepGoal ?? Steps.defaultGoal
            let week = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()) }.map(dayKey)
            snapshot.water = Dictionary(uniqueKeysWithValues: week.compactMap { day in data.water?[day].map { (day, $0) } })
            snapshot.waterTarget = Water.target(data)
            let fast = Fasting.current(data)
            snapshot.fastStart = fast?.start
            snapshot.fastGoalHours = fast?.goalHours
            snapshot.fastGoal = Fasting.goal(data)
            snapshot.fastFrom = Fasting.startMinute(data)
            snapshot.fastLastEnd = Fasting.finished(data).compactMap(\.end).max()
            snapshot.fastingAllowed = Fasting.allowed
            snapshot.fastAlert = FastingAlert.isOn
            snapshot.macroColours = Premium.macroChoices(
                UserDefaults.standard.string(forKey: MacroColours.proteinKey) ?? "blue",
                UserDefaults.standard.string(forKey: MacroColours.carbsKey) ?? "orange",
                UserDefaults.standard.string(forKey: MacroColours.fatKey) ?? "red")
            let previous = WidgetCalories.read()
            guard snapshot.isValid, snapshot != previous else { return }
            try JSONEncoder().encode(snapshot).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            // Only the widgets this changed, the ones people tap first at the front: each reload takes a moment, so a tap on
            // the water or planned widget shows its result without waiting for the calorie widgets.
            for kind in snapshot.kindsChanged(from: previous) { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
        } catch {
            Logger(subsystem: "com.isaiahgraham.MacroMenu", category: "Widgets")
                .error("Couldn't share calorie totals: \(error.localizedDescription)")
        }
        #endif
    }
}
