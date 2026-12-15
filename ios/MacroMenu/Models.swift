import Foundation

struct Chain: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    var url: String?
    var src: String?
    var psrc: String?
    /// How the nutrition figures were collected, e.g. "Official nutrition guide".
    var how: String?
    /// Something to know about this chain's figures, shown once on this device before the first of its items is logged
    /// (Sushi Jiro: its macros are the middle of the ranges it publishes). See `LogNote`.
    var logNote: String?
    /// The source page, when it's an http or https link with a host. Http stays as it is, since some sites (Menchie's
    /// Canada) have no working https; any other scheme is refused.
    var link: URL? {
        guard let url = url.flatMap({ URL(string: $0) }), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host?.isEmpty == false else { return nil }
        return url
    }
}

struct Modifier: Codable, Identifiable, Hashable, Sendable {
    var key: String
    var id: String
    var kind: String
    var name: String
    var kj: Double
    var p: Double
    var c: Double?
    var f: Double?
    var nut: [String: Double]?
    var price: Double?
    /// True when protein, carbs and fat are estimated (McDonald's publishes only each ingredient's energy).
    var est: Bool?
    /// Meal swaps (see `ComboSlot`): the first swap of each slot names it ("Side 1") and what comes in the meal ("Chips (regular)").
    var slot: String?
    var from: String?
    /// What a meal swap changes to, when its name isn't "Swap to …".
    var to: String?
    /// Finite figures no bigger than `Food.maxFigure` either way (removals take energy off, so theirs are negative).
    var isValid: Bool {
        [kj, p, c, f, price].compactMap { $0 }.allSatisfy { $0.isFinite && abs($0) <= Food.maxFigure } &&
        (nut ?? [:]).values.allSatisfy { $0.isFinite && abs($0) <= Food.maxFigure }
    }
    var group: String? {
        guard kind == "r" || kind == "s" else { return nil }
        // Grill'd: one bun and one patty at a time.
        if key.hasPrefix("s:bun-") { return "bun" }
        if key.hasPrefix("s:patty-") { return "patty" }
        return ["rice", "beans", "cheese", "caesar-dressing", "fries", "sour-cream", "guacamole", "pico", "lettuce", "tomatillo", "corn-chips", "jalapeno"].first { id.contains($0) } ?? id
    }
}

struct Food: Codable, Identifiable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var chain = "mine"
    var name: String
    var cat = "main"
    var kj: Double
    var cal: Double
    var p: Double
    var c: Double?
    var f: Double?
    var serve = "1 serving"
    var nut: [String: Double]?
    var price: Double?
    var pf: Bool?
    var modifiers: [Modifier]?
    var ingredients: [Portion]?
    var recipeYield: Double?
    var note: String?
    /// The product barcode, so scanning it again finds this food.
    var barcode: String?
    /// The meats and allergens in it: for restaurant items, where the restaurant's own words say; for everyday foods, curated in `Scripts/generic-foods.py` (see `DietInfo`).
    var diet: DietInfo?
    /// One of your own foods that you chose to share with other Leanrrr users (see `CommunityFoods`).
    var shared: Bool?
    /// For a food someone else shared: their anonymous iCloud ID for Leanrrr, so you can hide their foods.
    var contributor: String?
    var isAnchor: Bool { chain == "mine" || cat == "main" || cat == "breakfast" }
    /// Everyday foods such as bananas and chicken breast, from USDA FoodData Central. Searchable everywhere, but not a restaurant.
    static let everyday = "generic"
    var isEveryday: Bool { chain == Food.everyday }
    /// One of the thousands of USDA survey foods (`SurveyFoods.json`): searchable, but ranked after Leanr's own and never suggested.
    var isSurvey: Bool { isEveryday && diet?.src == "usda" }
    /// The USDA page for an everyday food.
    var everydaySource: URL? {
        guard isEveryday, id.hasPrefix("usda-") else { return nil }
        return URL(string: "https://fdc.nal.usda.gov/food-details/\(id.dropFirst(5))/nutrients")
    }
    /// Ready meals and snacks from the supermarket files (`MenuRegion.supermarketIDs`). Searchable, part of Find's supermarket mode
    /// and found by barcode, but not a restaurant.
    static let supermarkets: Set<String> = Set(MenuRegion.allCases.flatMap(\.supermarketIDs))
    var isSupermarket: Bool { Food.supermarkets.contains(chain) }
    /// Foods other Leanrrr users shared, from iCloud. Searchable and found by barcode, but never suggested or matched from photos.
    static let community = "community"
    var isCommunity: Bool { chain == Food.community }
    /// From a restaurant menu: not your own, everyday, supermarket or community food.
    var isRestaurant: Bool { chain != "mine" && !isEveryday && !isSupermarket && !isCommunity }
    /// The Open Food Facts page for a supermarket product; its ID ends in the barcode.
    var productSource: URL? {
        guard isSupermarket, let code = id.split(separator: ":").last else { return nil }
        return URL(string: "https://world.openfoodfacts.org/product/\(code)")
    }
    /// The most any figure on a food, modifier or target may be. Far above every real item (the largest bundled ones are a
    /// 30,315 kJ cake and a 1,094,000 mg sodium listing) and far below where totals stop fitting in an `Int`.
    static let maxFigure = 10_000_000.0
    /// How many recipes deep an ingredient may sit. The recipe editor breaks recipes up, so real ones are one level deep.
    static let maxNesting = 8
    var isValid: Bool { isValid(depth: 0) }
    func isValid(depth: Int) -> Bool {
        guard depth <= Food.maxNesting else { return false }
        let mods = modifiers ?? []
        return !id.isEmpty && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        [kj, cal, p, c, f, price].compactMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= Food.maxFigure } &&
        (nut ?? [:]).values.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= Food.maxFigure } &&
        // Each modifier once per kind: custom orders look them up by key.
        mods.allSatisfy(\.isValid) && Set(mods.map { [$0.kind, $0.key] }).count == mods.count &&
        (ingredients ?? []).allSatisfy { $0.isValid(depth: depth + 1) } &&
        (recipeYield.map { $0.isFinite && $0 > 0 && $0 <= 10000 } ?? true)
    }
    var mismatch: Bool {
        // Everyday foods are lab averages; beer and wine get most of their energy from alcohol, which isn't a macro.
        guard !isEveryday, let c, let f, cal > 40 else { return false }
        return abs(p * 4 + c * 4 + f * 9 - cal) > max(25, cal * 0.15)
    }
    /// How much of a serving line is searched for its weight: more than the longest on any menu (a 365-character meal),
    /// so a huge line from a file or a scan can't hold up the screen.
    static let serveScanLimit = 400
    /// The longest serving line a barcode lookup keeps.
    static let serveImportLimit = 120
    var servingWeight: (Double, String)? {
        let serve = String(self.serve.prefix(Food.serveScanLimit))
        guard let regex = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*(ml|mL|kg|g|L|l)\b"#),
              let match = regex.matches(in: serve, range: NSRange(serve.startIndex..., in: serve)).last,
              let numberRange = Range(match.range(at: 1), in: serve),
              let unitRange = Range(match.range(at: 2), in: serve),
              let amount = Double(serve[numberRange]), amount > 0 else { return nil }
        let unit = String(serve[unitRange]).lowercased()
        return (amount * ((unit == "kg" || unit == "l") ? 1000 : 1), unit == "g" || unit == "kg" ? "g" : "mL")
    }
    static func legacy(_ value: SavedFood) -> Food {
        Food(id: value.id.uuidString, name: value.name, kj: value.calories * 4.184, cal: value.calories,
             p: value.protein, c: value.carbs, f: value.fat, serve: value.serving)
    }
}

extension Food {
    /// This food with modifiers applied (how many of each, by key) and optionally something else added or taken off.
    /// Energy and macros change by each part's figures, and it's renamed "Big Mac · No Big Mac Sauce".
    /// Unchanged when nothing is selected.
    func customised(_ changes: [String: Double], adding own: Food? = nil, subtract: Bool = false, name custom: String = "") -> Food {
        var result = self
        let selected = (modifiers ?? []).filter { (changes[$0.key] ?? 0) > 0 }
        var names: [String] = []
        for mod in selected {
            let q = changes[mod.key] ?? 0
            result.kj += mod.kj * q; result.p += mod.p * q
            if let c = result.c, let delta = mod.c { result.c = c + delta * q } else { result.c = nil }
            if let f = result.f, let delta = mod.f { result.f = f + delta * q } else { result.f = nil }
            for key in Array((result.nut ?? [:]).keys) {
                if let delta = mod.nut?[key] { result.nut?[key, default: 0] += delta * q }
                // Estimated removals leave other nutrients as listed rather than hiding them.
                else if mod.est != true { result.nut?.removeValue(forKey: key) }
            }
            if let price = result.price, let delta = mod.price { result.price = max(0, price + delta * q) } else { result.price = nil }
            names.append("\(q > 1 ? q.number + " × " : "")\(mod.name)")
            // A meal swap also changes the parts line: "… + Coleslaw (regular) + …" instead of the chips.
            if mod.kind == "s", mod.id.hasPrefix("meal-"),
               let from = modifiers?.first(where: { $0.id == mod.id && $0.from != nil })?.from {
                result.serve = Food.swappingPart(in: result.serve, from: from, to: mod.choiceName)
            }
        }
        if let ownAdjustment = own {
            let sign = subtract ? -1.0 : 1.0
            result.kj += ownAdjustment.kj * sign; result.p += ownAdjustment.p * sign
            if let c = result.c, let delta = ownAdjustment.c { result.c = c + delta * sign } else { result.c = nil }
            if let f = result.f, let delta = ownAdjustment.f { result.f = f + delta * sign } else { result.f = nil }
            for key in Array((result.nut ?? [:]).keys) {
                if let delta = ownAdjustment.nut?[key] { result.nut?[key, default: 0] += delta * sign }
                else { result.nut?.removeValue(forKey: key) }
            }
            if let price = result.price, let delta = ownAdjustment.price { result.price = max(0,price + delta * sign) } else { result.price = nil }
            names.append(subtract ? String(localized: "Without \(ownAdjustment.name)", comment: "A food with another food taken off") : String(localized: "Extra \(ownAdjustment.name)", comment: "A food with another food added"))
        }
        if !names.isEmpty {
            result.kj = max(0,result.kj); result.cal = (result.kj / 4.184).rounded(); result.p = max(0,result.p)
            result.c = result.c.map { max(0,$0) }; result.f = result.f.map { max(0,$0) }
            result.nut = result.nut?.mapValues { max(0,$0) }
            result.name = custom.isEmpty ? name + " · " + names.joined(separator: ", ") : custom
            result.note = String(localized: "Based on \(name). \(names.joined(separator: ", "))", comment: "Note on a customised food: the original item, then the changes")
            result.modifiers = nil
        }
        return result
    }
}

extension Food {
    /// A meal's parts line ("Zinger Burger + Chips (regular) + Pepsi Max (regular) · 886 g") with one part swapped.
    /// The weight is left as listed. Unchanged when the part isn't in the line.
    static func swappingPart(in serve: String, from: String, to: String) -> String {
        let split = serve.range(of: " · ", options: .backwards)
        let partsText = split.map { String(serve[..<$0.lowerBound]) } ?? serve
        let rest = split.map { String(serve[$0.lowerBound...]) } ?? ""
        var parts = partsText.components(separatedBy: " + ")
        guard let i = parts.firstIndex(of: from) ?? parts.firstIndex(where: { $0.hasSuffix(from) }) else { return serve }
        parts[i] = parts[i] == from ? to : String(parts[i].dropLast(from.count)) + to
        return parts.joined(separator: " + ") + rest
    }
}

/// How a portion was set up on the food screen, so tapping it in a meal reopens it with the same choices.
struct PortionSetup: Codable, Hashable, Sendable {
    /// The menu item it was customised from. A custom order gets an ID of its own.
    var baseID: String
    var changes: [String: Double] = [:]
    var own: Food?
    var subtract = false
    var name = ""
    /// Measured in grams or mL rather than servings.
    var byWeight = false
}

struct Portion: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var food: Food
    var quantity: Double = 1
    /// Nil for a portion added straight from a list, or one saved before this was kept.
    var setup: PortionSetup?
    var isValid: Bool { isValid(depth: 0) }
    func isValid(depth: Int) -> Bool { food.isValid(depth: depth) && quantity.isFinite && quantity > 0 && quantity <= 10000 }

    /// For a recipe, its ingredients scaled to this portion: half a serving of a recipe that makes two is a quarter of each.
    /// Nil for anything that isn't a recipe.
    var ingredientPortions: [Portion]? {
        guard let ingredients = food.ingredients, !ingredients.isEmpty else { return nil }
        let share = quantity / max(food.recipeYield ?? 1, 0.001)
        return ingredients.map { var scaled = $0; scaled.quantity = $0.quantity * share; return scaled }
    }
}

/// What a meal is made of, for listing: a recipe's ingredients in place of the recipe, anything else as it is.
func mealLines(_ items: [Portion]) -> [Portion] {
    items.flatMap { $0.ingredientPortions.map(mealLines) ?? [$0] }
}

/// A list of foods with any recipe in it swapped for its ingredients, and a food that then appears twice made into one line.
func recipesBrokenUp(_ items: [Portion]) -> [Portion] {
    guard items.contains(where: { $0.ingredientPortions != nil }) else { return items }
    var lines: [Portion] = []
    for line in QuickLog.copies(mealLines(items)) {
        if let i = lines.firstIndex(where: { $0.food == line.food }) { lines[i].quantity += line.quantity } else { lines.append(line) }
    }
    return lines
}

/// Foods put together in one meal, listing every ingredient rather than a recipe they started from. A recipe on its own stays a recipe.
func combined(_ items: [Portion]) -> [Portion] {
    items.count > 1 ? recipesBrokenUp(items) : items
}

extension Food {
    /// This recipe with any recipe among its ingredients swapped for that recipe's own. Its figures stay as they are.
    var brokenIntoIngredients: Food {
        guard let ingredients else { return self }
        var value = self
        value.ingredients = recipesBrokenUp(ingredients)
        return value
    }
}

struct Nutrition: Sendable {
    var cal = 0.0, kj = 0.0, p = 0.0, c = 0.0, f = 0.0, price = 0.0
    var missingCarbs = false, missingFat = false, missingPrice = false, fromPrice = false
    var nut: [String: Double] = [:]
    var partial: Set<String> = []
    init(_ portions: [Portion]) {
        let keys = Set(portions.flatMap { ($0.food.nut ?? [:]).keys })
        for portion in portions {
            let food = portion.food, q = portion.quantity
            cal += food.cal * q; kj += food.kj * q; p += food.p * q
            c += (food.c ?? 0) * q; f += (food.f ?? 0) * q; price += (food.price ?? 0) * q
            missingCarbs = missingCarbs || food.c == nil
            missingFat = missingFat || food.f == nil
            missingPrice = missingPrice || food.price == nil
            fromPrice = fromPrice || food.pf == true
            for key in keys {
                if let value = food.nut?[key] { nut[key, default: 0] += value * q }
                else { partial.insert(key) }
            }
        }
    }
    func value(_ key: String) -> Double { ["cal":cal,"p":p,"c":c,"f":f][key] ?? nut[key] ?? 0 }
    func isPartial(_ key: String) -> Bool { key == "c" ? missingCarbs : key == "f" ? missingFat : partial.contains(key) }
    var text: String {
        let carbsMark = missingCarbs ? "+" : "", fatMark = missingFat ? "+" : ""
        return String(localized: "\(cal.number) Cal (\(kj.number) kJ) · Protein \(p.number) g · Carbs \(c.number)\(carbsMark) g · Fat \(f.number)\(fatMark) g", comment: "A food's energy and macros; + marks a total missing some foods' figures")
    }
    var priceText: String {
        if price == 0 && missingPrice { return String(localized: "Price unavailable") }
        let amount = price.formatted(.currency(code: "AUD"))
        switch (fromPrice, missingPrice) {
        case (true, true): return String(localized: "From \(amount)+ (partial)", comment: "Price of a meal")
        case (true, false): return String(localized: "From \(amount)", comment: "Price of a meal")
        case (false, true): return String(localized: "\(amount)+ (partial)", comment: "Price of a meal")
        case (false, false): return amount
        }
    }
    func food(name: String, servings: Double, ingredients: [Portion]? = nil) -> Food {
        Food(name: name, kj: kj / servings, cal: cal / servings, p: p / servings,
             c: missingCarbs ? nil : c / servings, f: missingFat ? nil : f / servings,
             nut: nut.filter { !partial.contains($0.key) }.mapValues { $0 / servings },
             price: missingPrice ? nil : price / servings, pf: fromPrice,
             ingredients: ingredients, recipeYield: ingredients == nil ? nil : servings)
    }
}

struct SavedMeal: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var items: [Portion]
    var isValid: Bool { !name.isEmpty && !items.isEmpty && items.allSatisfy(\.isValid) }
}
enum MealTime: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast, lunch, dinner, snacks
    var id: Self { self }
    var title: String {
        switch self {
        case .breakfast: String(localized: "Breakfast", comment: "Meal time")
        case .lunch: String(localized: "Lunch", comment: "Meal time")
        case .dinner: String(localized: "Dinner", comment: "Meal time")
        case .snacks: String(localized: "Snacks", comment: "Meal time")
        }
    }
    /// By the clock, using the same hours as the Log again widget.
    static func suggested(at date: Date = Date()) -> MealTime { MealTime(rawValue: MealSlot.at(date)) ?? .snacks }
}

struct LogEntry: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var items: [Portion]
    var time = Date()
    // Optional keeps logs and backups created before meal times readable.
    var mealTime: MealTime? = nil
    var isValid: Bool { !name.isEmpty && !items.isEmpty && items.allSatisfy(\.isValid) }
}
struct Goals: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name = "Every day"
    var values: [String: Double] = ["cal":2200,"p":150]
    var minimums: Set<String> = ["p", "fibre"]
    var mealCal = 500.0
    var mealProtein = 40.0
    var isValid: Bool {
        !name.isEmpty && values.values.allSatisfy { $0.isFinite && $0 > 0 && $0 <= Food.maxFigure }
            && mealCal.isFinite && mealCal > 0 && mealCal <= Food.maxFigure && mealProtein.isFinite && mealProtein >= 0 && mealProtein <= Food.maxFigure
    }
    /// The name as shown: the two names Leanrrr gives a set itself are stored in English and shown in the app's language.
    var displayName: String {
        switch name {
        case "Every day": String(localized: "Every day", comment: "Name of the default target set")
        case "New targets": String(localized: "New targets", comment: "Name given to a new target set")
        default: name
        }
    }
}
struct AppData: Codable, Sendable {
    var version = 2
    var foods: [Food] = []
    var meals: [SavedMeal] = []
    var tray: [Portion] = []
    var logs: [String: [LogEntry]] = [:]
    var goalSets: [Goals] = [Goals()]
    var activeGoal: UUID?
    var dayGoals: [String: Goals] = [:]
    /// Optional so saved data and backups from before the weight log still load.
    var weights: [WeightEntry]? = nil
    var weightLog: [WeightEntry] { weights ?? [] }
    /// The weight being aimed for. Optional so saved data and backups from before goals still load.
    var weightGoal: WeightGoal? = nil
    /// Tape measurements. Optional so saved data and backups from before measurements still load.
    var measurements: [BodyMeasurement]? = nil
    var measurementLog: [BodyMeasurement] { measurements ?? [] }
    /// Millilitres of water by day, with the daily target and glass size (see `Water`). All optional for the same reason.
    var water: [String: Double]? = nil
    var waterTarget: Double? = nil
    var waterGlass: Double? = nil
    /// When the last two days' water was drunk (see `WaterWeight`), for telling how much of a weigh-in is water. Optional for the same reason.
    var waterSips: [WaterSip]? = nil
    /// The daily step goal (see `Steps`). The step counts themselves stay in Apple Health.
    var stepGoal: Double? = nil
    /// Fasts and the fasting goal in hours (see `Fasting`). Optional so saved data and backups from before fasting still load.
    /// `fastingOn` was the switch that put fasting on Today (Builds 189-190); fasting now lives only in Settings, so it's
    /// kept for decoding and no longer read.
    var fasts: [Fast]? = nil
    var fastGoal: Double? = nil
    var fastingOn: Bool? = nil
    /// When the daily fast is planned to start, in minutes after midnight (see `Fasting.startMinute`).
    var fastFrom: Int? = nil
    /// Weekly check-ins and the pace they aim for (see `CheckIn`). Optional so saved data and backups from before check-ins still load.
    var checkIns: [CheckInRecord]? = nil
    var checkInPace: Double? = nil
    /// Meals planned ahead, by day (see `MealPlan`). They count towards nothing until they're logged.
    var plans: [String: [LogEntry]]? = nil
    /// Foods pinned to the top of the "+" menu and the Log again widget. Copies, so a pin still works if the item leaves the menu.
    /// Optional so saved data and backups from before pinning still load.
    var pinned: [Food]? = nil
    /// Milestones already marked, and targets marked today (see `Moment`). Optional so saved data and backups from before them still load.
    var celebrated: Set<String>? = nil
    /// The calorie bank's weekly limit and the days it was opened (see `CalorieBank`). Nil while it's off, and in saved data
    /// and backups from before it existed.
    var calorieBank: CalorieBank.Settings? = nil
    var isValid: Bool {
        guard version == 2, !goalSets.isEmpty else { return false }
        let contents = foods.allSatisfy(\.isValid) && meals.allSatisfy(\.isValid) && tray.allSatisfy(\.isValid) && (pinned ?? []).allSatisfy(\.isValid)
        let history = logs.values.flatMap { $0 }.allSatisfy(\.isValid)
            && logs.keys.allSatisfy { $0.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil }
        let targets = goalSets.allSatisfy(\.isValid) && dayGoals.values.allSatisfy(\.isValid)
        let body = weightLog.allSatisfy(\.isValid) && (weightGoal?.isValid ?? true)
            && measurementLog.allSatisfy(\.isValid) && Water.isValid(self) && Steps.isValid(self) && Fasting.isValid(self)
        let ahead = CheckIn.isValid(self) && MealPlan.isValid(self) && CalorieBank.isValid(self)
        let unique = Set(foods.map(\.id)).count == foods.count && Set(meals.map(\.id)).count == meals.count
            && Set(goalSets.map(\.id)).count == goalSets.count && Set(measurementLog.map(\.id)).count == measurementLog.count
        return contents && history && targets && body && ahead && unique
    }
}
extension AppData {
    /// This data with weigh-ins dated outside `WeightEntry.dates` and calorie bank days opened too far ahead left out,
    /// for saved data, backups and iCloud copies. One reading from a scale with a wrong clock is dropped on its own
    /// rather than making the whole file unreadable.
    func droppingOutOfRangeDates(now: Date = Date()) -> AppData {
        var copy = self
        let dates = WeightEntry.dates(now: now)
        copy.weights = weights?.filter { dates.contains($0.date) }
        copy.calorieBank = CalorieBank.withinLimits(calorieBank, now: now)
        return copy
    }
}
struct MenuCatalog: Codable, Sendable {
    /// Which layout this file uses, a fingerprint of its contents, and when it was published (ISO 8601).
    /// Optional so older menu files still load.
    var format: Int?
    var revision: String?
    var published: String?
    var chains: [Chain]
    var foods: [Food]
    init(format: Int? = nil, revision: String? = nil, published: String? = nil, chains: [Chain], foods: [Food]) {
        self.format = format; self.revision = revision; self.published = published; self.chains = chains; self.foods = foods
    }
}

let nutrientNames: [(key: String, label: String, unit: String)] = [
    ("cal",String(localized: "Calories"),"Cal"),("p",String(localized: "Protein"),"g"),("c",String(localized: "Carbs"),"g"),("f",String(localized: "Fat"),"g"),
    ("sat",String(localized: "Saturated fat"),"g"),("trans",String(localized: "Trans fat"),"g"),("sugar",String(localized: "Sugars"),"g"),("fibre",String(localized: "Fibre"),"g"),
    ("sodium",String(localized: "Sodium"),"mg"),("potassium",String(localized: "Potassium"),"mg"),("calcium",String(localized: "Calcium"),"mg"),
    ("iron",String(localized: "Iron"),"mg"),("chol",String(localized: "Cholesterol"),"mg"),("caffeine",String(localized: "Caffeine"),"mg")]
// The units stay as written: LabelParser compares them with the units printed on a label.

extension Double {
    var number: String { formatted(.number.precision(.fractionLength(0...1))) }
    /// Rounded to a whole number, held within what an `Int` can store (0 for not-a-number), so a huge figure from a file
    /// or a page can't stop the app when it's counted or shown.
    var roundedInt: Int {
        guard !isNaN else { return 0 }
        return Int(Swift.min(Swift.max(rounded(), -9e18), 9e18))
    }
    /// Rounded to one decimal place.
    var tenth: Double { (self * 10).rounded() / 10 }
    /// Rounded to two decimal places, for body weight from scales that read to 10 g.
    var hundredth: Double { (self * 100).rounded() / 100 }
    /// A weight in kg as typed: up to two decimal places, no trailing zeros ("81.75", "82.4", "82").
    var kgText: String { formatted(.number.precision(.fractionLength(0...2))) }
}
func dayKey(_ date: Date) -> String {
    let formatter = DateFormatter(); formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}
func mealText(_ name: String, _ items: [Portion]) -> String {
    name + "\n" + items.map { "\($0.quantity.number) × \($0.food.name)" }.joined(separator: "\n") + "\n" + Nutrition(items).text
}

/// Past meals to log again in one tap.
enum QuickLog {
    /// Copies of logged items with new IDs, so a new entry is independent of the old one.
    static func copies(_ items: [Portion]) -> [Portion] { items.map { var copy = $0; copy.id = UUID(); return copy } }

    /// What was logged to `mealTime` the day before `date`.
    static func previous(_ mealTime: MealTime, before date: Date, logs: [String: [LogEntry]], calendar: Calendar = .current) -> [LogEntry] {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: date) else { return [] }
        return (logs[dayKey(yesterday)] ?? []).filter { $0.mealTime == mealTime }
    }

    /// How many servings of a food were logged most recently, if it's been logged at all.
    static func lastQuantity(of foodID: String, logs: [String: [LogEntry]]) -> Double? {
        for day in logs.keys.sorted(by: >) {
            for entry in (logs[day] ?? []).sorted(by: { $0.time > $1.time }) {
                if let item = entry.items.first(where: { $0.food.id == foodID }) { return item.quantity }
            }
        }
        return nil
    }

    /// Foods logged in the last `days` days, newest first, each listed once.
    static func recentFoods(logs: [String: [LogEntry]], now: Date = Date(), days: Int = 30, limit: Int = 8, calendar: Calendar = .current) -> [Food] {
        guard let start = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) else { return [] }
        let startKey = dayKey(start)
        var seen = Set<String>(), foods: [Food] = []
        for day in logs.keys.filter({ $0 >= startKey }).sorted(by: >) {
            for entry in (logs[day] ?? []).sorted(by: { $0.time > $1.time }) {
                for item in entry.items where seen.insert(item.food.chain + "|" + item.food.name.lowercased()).inserted {
                    foods.append(item.food)
                    if foods.count == limit { return foods }
                }
            }
        }
        return foods
    }

    /// Meals logged most often in the last `days` days, newest copy of each; ties go to the most recent.
    static func frequent(logs: [String: [LogEntry]], now: Date = Date(), days: Int = 30, limit: Int = 6, calendar: Calendar = .current) -> [LogEntry] {
        guard let start = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) else { return [] }
        let startKey = dayKey(start)
        var groups: [String: (count: Int, latest: LogEntry)] = [:]
        for (day, entries) in logs where day >= startKey {
            for entry in entries where !entry.items.isEmpty {
                let key = entry.name.lowercased() + "|" + entry.items.map { "\($0.food.id)×\($0.quantity)" }.sorted().joined(separator: ",")
                let current = groups[key]
                let latest = current.map { $0.latest.time > entry.time ? $0.latest : entry } ?? entry
                groups[key] = ((current?.count ?? 0) + 1, latest)
            }
        }
        return groups.values.sorted { ($0.count, $0.latest.time) > ($1.count, $1.latest.time) }.prefix(limit).map(\.latest)
    }
}

/// "iPad" or "iPhone", for text that names the device Leanrrr is running on. Read from the hardware model so it can be
/// used from any thread; the simulator reports its model through the environment.
enum DeviceName {
    static let current: String = {
        var model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? ""
        if model.isEmpty {
            var info = utsname()
            uname(&info)
            model = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        return model.hasPrefix("iPad") ? "iPad" : "iPhone"
    }()
}

/// A chain's `logNote`, waiting to be read before something from that chain is logged or added. OK carries on.
struct LogNote: Identifiable {
    let chain: String
    let title: String
    let message: String
    let proceed: () -> Void
    var id: String { chain }
}

extension AppStore {
    static let logNotesSeenKey = "leanr.logNotes.seen"
    /// The note to show first when these are about to be logged: one of their chains has a `logNote` this device hasn't shown yet.
    /// Nil means go ahead. `proceed` is what OK does.
    func logNote(for items: [Portion], defaults: UserDefaults = .standard, then proceed: @escaping () -> Void) -> LogNote? {
        let seen = Set(defaults.stringArray(forKey: Self.logNotesSeenKey) ?? [])
        for id in items.map(\.food.chain) where !seen.contains(id) {
            guard let chain = chain(id), let note = chain.logNote, !note.isEmpty else { continue }
            return LogNote(chain: id, title: chain.name, message: note, proceed: proceed)
        }
        return nil
    }
    func markLogNoteSeen(_ chain: String, defaults: UserDefaults = .standard) {
        var seen = defaults.stringArray(forKey: Self.logNotesSeenKey) ?? []
        if !seen.contains(chain) { seen.append(chain); defaults.set(seen, forKey: Self.logNotesSeenKey) }
    }
}
