import Foundation
import Observation

@MainActor @Observable
final class AppStore {
    private(set) var data = AppData()
    private(set) var catalog = MenuCatalog(chains: [], foods: [])
    /// Everyday foods (bananas, chicken breast, rice...), bundled with the app.
    private(set) var everyday: [Food] = []
    /// Thousands more foods as people eat them, from USDA's survey foods (`Scripts/survey-foods.py`). Searchable and
    /// matched from photos, but never suggested, and their meats and allergens are unknown, so dietary needs leave them out.
    private(set) var survey: [Food] = []
    /// The country's supermarket ready meals and snacks (`Scripts/supermarket-foods.py`), e.g. Coles and Woolworths. Kept apart from the restaurant menus, so search
    /// and Find's supermarket mode see them but the Map, roulette, suggestions and restaurant lists don't.
    private(set) var supermarket: [Food] = []
    private(set) var supermarketChains: [Chain] = []
    /// Revision and date of the everyday, survey and supermarket foods in use, by dataset id, so updates know what they'd replace.
    private(set) var listVersions: [String: FoodListVersion] = [:]
    /// The same for the copies built into the app (`FoodLists.json`).
    private let bundledListVersions: [String: FoodListVersion]
    /// Foods other people shared (`CommunityFoods`), already filtered for reports and hidden people.
    private(set) var community: [Food] = []
    /// Goes up whenever `community` changes, so lists can redo their search cheaply.
    private(set) var communityRevision = 0
    func useCommunity(_ foods: [Food]) { if foods != community { community = foods; communityRevision += 1 } }
    private(set) var loadError: String?
    var errorMessage: String?
    var notice: String?
    /// What's waiting to be shown over the app, first in line first.
    var moments: [Moment] = []
    /// Goes up with every meal logged, for the tap that confirms it.
    var mealsLoggedPulse = 0
    /// Goes up with every refusal, for the tap that goes with it.
    var refusedPulse = 0
    /// The day the step goal was last marked, so a count that wavers around the goal only marks it once.
    private var stepsMarkedDay: String?

    /// A notice that says no: shown like any other, with the error tap.
    func refuse(_ message: String) {
        notice = message
        refusedPulse += 1
    }
    /// Set once the launch animation has gone, so a card isn't shown underneath it.
    var launchSettled = false
    /// Shows last week's card on the first open of a new week, and the year's in December, when enough was logged.
    func offerReviews() {
        guard launchSettled else { return }
        var updated = data
        let offered = [updated.offerYear(), updated.offerWeek()].compactMap { $0 }
        guard !offered.isEmpty, change({ $0 = updated }) else { return }
        moments += offered
    }
    /// The state before the last undoable change, offered briefly as "Undo".
    struct UndoStep: Identifiable { let id = UUID(); var label: String; var snapshot: AppData }
    private(set) var undo: UndoStep?
    /// The last week of steps from Apple Health, kept in memory and shared with the Steps widget. Not part of `AppData`.
    private(set) var widgetSteps: [String: Double] = [:]
    /// The same for calories burnt, shared with the Calories burnt widget and Apple Watch.
    private(set) var widgetEnergy: [String: Double] = [:]
    /// Called after local changes (not iCloud updates) so Apple Health can follow the log and weights.
    var logsChanged: ((_ old: AppData, _ new: AppData) -> Void)?
    /// Called after every local save, so iCloud sync knows there's something to upload.
    var saved: (() -> Void)?
    /// Called after data from another device is taken in.
    var synced: (() -> Void)?
    /// Called whenever the widgets are brought up to date, so Apple Watch can be too.
    var widgetsRefreshed: (() -> Void)?
    private let url: URL
    /// Whose restaurant menus are loaded (`MenuRegion`). Changed with `useRegion`.
    private(set) var region: MenuRegion
    init(url: URL = URL.applicationSupportDirectory.appending(path: "MacroMenu/app-state.json"), region: MenuRegion = .saved, catalogURL: URL? = MenuRegion.saved.menuURL, legacyURL: URL? = URL.applicationSupportDirectory.appending(path: "MacroMenu/foods.json"),
         everydayURL: URL? = Bundle.main.url(forResource: "GenericFoods", withExtension: "json"),
         surveyURL: URL? = Bundle.main.url(forResource: "SurveyFoods", withExtension: "json"),
         supermarketURL: URL? = MenuRegion.saved.supermarketURL,
         foodListsURL: URL? = Bundle.main.url(forResource: "FoodLists", withExtension: "json")) {
        self.url = url
        self.region = region
        bundledListVersions = FoodListVersion.bundled(foodListsURL)
        listVersions = bundledListVersions
        if let everydayURL, let foods = try? JSONDecoder().decode([Food].self, from: Data(contentsOf: everydayURL)) {
            everyday = foods.filter { $0.isValid && $0.isEveryday }
        }
        if let surveyURL, let foods = try? JSONDecoder().decode([Food].self, from: Data(contentsOf: surveyURL)) {
            survey = foods.filter { $0.isValid && $0.isEveryday }
        }
        if let supermarketURL, let shops = try? JSONDecoder().decode(MenuCatalog.self, from: Data(contentsOf: supermarketURL)) {
            supermarket = shops.foods.filter { $0.isValid && $0.isSupermarket }
            supermarketChains = shops.chains
            let id = FoodDataset.supermarket(region).id
            if listVersions[id]?.published == nil { listVersions[id, default: FoodListVersion()].published = shops.published }
        }
        if let catalogURL {
            do { catalog = try JSONDecoder().decode(MenuCatalog.self, from: Data(contentsOf: catalogURL)) }
            catch { errorMessage = String(localized: "Could not load restaurant menu: \(error.localizedDescription)") }
        }
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                let loaded = try JSONDecoder().decode(AppData.self, from: Data(contentsOf: url)).droppingOutOfRangeDates()
                guard loaded.isValid else { throw CocoaError(.fileReadCorruptFile) }
                data = loaded
            } else if let legacyURL, FileManager.default.fileExists(atPath: legacyURL.path) {
                data.foods = try FoodBackup.decode(Data(contentsOf: legacyURL)).foods.map(Food.legacy)
                try write(data)
            }
        } catch { loadError = String(localized: "Saved data could not be read. The original file has been preserved. \(error.localizedDescription)") }
        refreshWidgets()
    }
    /// Search, photos and the food lists see every food; suggestions keep to the curated everyday foods.
    var foods: [Food] { catalog.foods + everyday + survey + data.foods }
    /// Foods the search lists show: all of the above and the supermarket shelves, which stay out of photo and text matching.
    var searchFoods: [Food] { foods + supermarket + community }
    /// Foods that make up an order: restaurant menus and your own foods, without everyday foods.
    var orderFoods: [Food] { catalog.foods + data.foods }
    /// The foods one order search needs. A question can name a supermarket and a restaurant together.
    func orderFoods(for query: FindQuery) -> [Food] {
        guard query.usesSupermarkets else { return orderFoods }
        return query.chains.isEmpty ? supermarket : supermarket + orderFoods
    }
    /// Menu items and everyday foods that fit the dietary needs set on Find, for suggestions.
    var suggestibleRestaurantFoods: [Food] { let diet = DietFilter.saved; return diet.isEmpty ? catalog.foods : catalog.foods.filter(diet.allows) }
    var suggestibleEveryday: [Food] { let diet = DietFilter.saved; return diet.isEmpty ? everyday : everyday.filter(diet.allows) }
    /// Switches to a newer restaurant menu. Logged meals keep the figures they were logged with.
    func useMenu(_ menu: MenuCatalog) { catalog = menu }
    /// Switches to newer foods downloaded for a dataset (`MenuUpdates`). Logged meals keep the figures they were logged with.
    func useFoods(_ list: MenuCatalog, for dataset: FoodDataset) {
        switch dataset {
        case .menu(let menuRegion):
            if menuRegion == region { catalog = list }
            return
        case .everyday: everyday = list.foods.filter { $0.isValid && $0.isEveryday }
        case .survey: survey = list.foods.filter { $0.isValid && $0.isEveryday }
        case .supermarket(let shopsRegion):
            guard shopsRegion == region else { return }
            supermarket = list.foods.filter { $0.isValid && $0.isSupermarket }
            supermarketChains = list.chains
        }
        listVersions[dataset.id] = FoodListVersion(revision: list.revision, published: list.published)
    }
    /// The foods in use for a dataset, as an update would replace them, or nil when it isn't in use (another country's menu).
    func foodsInUse(_ dataset: FoodDataset) -> MenuCatalog? {
        let version = listVersions[dataset.id]
        switch dataset {
        case .menu(let menuRegion): return menuRegion == region ? catalog : nil
        case .everyday: return MenuCatalog(format: MenuUpdates.format, revision: version?.revision, published: version?.published, chains: [], foods: everyday)
        case .survey: return MenuCatalog(format: MenuUpdates.format, revision: version?.revision, published: version?.published, chains: [], foods: survey)
        case .supermarket(let shopsRegion):
            guard shopsRegion == region, !supermarketChains.isEmpty else { return nil }
            return MenuCatalog(format: MenuUpdates.format, revision: version?.revision, published: version?.published, chains: supermarketChains, foods: supermarket)
        }
    }
    /// Switches to another country's bundled menus and saves the choice. Logs, meals and your own foods stay as they are.
    @discardableResult func useRegion(_ new: MenuRegion, menuURL: URL? = nil, supermarketURL: URL? = nil) -> Bool {
        let menuURL = menuURL ?? new.menuURL
        guard let menuURL, let menu = try? JSONDecoder().decode(MenuCatalog.self, from: Data(contentsOf: menuURL)) else { return false }
        var shops: MenuCatalog?
        if new.hasSupermarkets, let shopsURL = supermarketURL ?? new.supermarketURL {
            shops = try? JSONDecoder().decode(MenuCatalog.self, from: Data(contentsOf: shopsURL))
        }
        UserDefaults.standard.set(new.rawValue, forKey: MenuRegion.key)
        region = new
        catalog = menu
        supermarket = shops?.foods.filter { $0.isValid && $0.isSupermarket } ?? []
        supermarketChains = shops?.chains ?? []
        let id = FoodDataset.supermarket(new).id
        listVersions[id] = shops.map { FoodListVersion(revision: bundledListVersions[id]?.revision, published: bundledListVersions[id]?.published ?? $0.published) }
        return true
    }
    var goals: Goals { data.goalSets.first { $0.id == data.activeGoal } ?? data.goalSets[0] }
    @discardableResult func applyEstimatedTargets(_ values: [String: Double]) -> Bool {
        let activeID = goals.id
        return change { state in
            guard let index = state.goalSets.firstIndex(where: { $0.id == activeID }) else { return }
            state.goalSets[index].values.merge(values) { _, new in new }
            state.activeGoal = activeID
            state.dayGoals[dayKey(Date())] = state.goalSets[index]
        }
    }
    /// Saves a new or edited target set. Today's snapshot follows it only when it's the set in use.
    @discardableResult func saveGoals(_ goal: Goals) -> Bool {
        let activeID = goals.id
        return change { state in
            if let i = state.goalSets.firstIndex(where: { $0.id == goal.id }) { state.goalSets[i] = goal } else { state.goalSets.append(goal) }
            if goal.id == activeID { state.dayGoals[dayKey(Date())] = goal }
        }
    }
    /// Deletes a target set (never the last one). Deleting the set in use switches today to the first one left.
    @discardableResult func deleteGoals(_ goal: Goals) -> Bool {
        guard data.goalSets.count > 1 else { return false }
        let wasActive = goal.id == goals.id
        return change(undo: String(localized: "Deleted \(goal.name)")) { state in
            state.goalSets.removeAll { $0.id == goal.id }
            guard wasActive else { return }
            state.activeGoal = state.goalSets[0].id
            state.dayGoals[dayKey(Date())] = state.goalSets[0]
        }
    }
    func chain(_ id: String) -> Chain? { catalog.chains.first { $0.id == id } }
    /// When the restaurant menu in use was published.
    var menuDate: Date? {
        let precise = ISO8601DateFormatter(); precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let text = catalog.published else { return nil }
        return precise.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
    func chainName(_ id: String) -> String {
        if id == Food.everyday { return "Everyday foods" }
        if id == Food.community { return "Community" }
        return (catalog.chains + supermarketChains).first { $0.id == id }?.name ?? "My foods"
    }
    /// Restaurants, supermarkets and everyday foods by ID, for search and questions.
    var searchChainNames: [String: String] {
        Dictionary((catalog.chains + supermarketChains).map { ($0.id, $0.name) }) { a, _ in a }
            .merging([Food.everyday: chainName(Food.everyday), Food.community: chainName(Food.community)]) { a, _ in a }
    }
    /// Restaurant names from every country's menu this device has used, saved so achievements keep them after a country switch.
    @ObservationIgnored private var seenChainNames: [String: String]?
    static let seenChainNamesKey = "leanr.seenChainNames"
    /// Chain names for restaurant achievements (`restaurantLog`): this country's, any seen in an earlier country, and for a chain
    /// logged in another country, the same chain's name here ("mcd" in Australia is "us-mcd" in the US). Naming them puts one
    /// brand's menus together and keeps its Regular badges whichever country is chosen.
    var restaurantChainNames: [String: String] {
        let current = searchChainNames
        var known = seenChainNames ?? (UserDefaults.standard.dictionary(forKey: Self.seenChainNamesKey) as? [String: String] ?? [:])
        if catalog.chains.contains(where: { known[$0.id] != $0.name }) {
            for chain in catalog.chains { known[chain.id] = chain.name }
            UserDefaults.standard.set(known, forKey: Self.seenChainNamesKey)
        }
        seenChainNames = known
        var names = known.merging(current) { _, new in new }
        let prefixes = MenuRegion.allCases.map(\.chainPrefix).filter { !$0.isEmpty }
        for id in Set(data.logs.values.joined().flatMap(\.items).map(\.food.chain)) where names[id] == nil {
            // "mcd" ↔ "us-mcd" (and Hungry Jack's ↔ Burger King); Australia's ids have no prefix, so try the bare id too.
            let bare = prefixes.first { id.hasPrefix($0) }.map { String(id.dropFirst($0.count)) } ?? id
            if let here = MenuRegion.chain(id, in: current) ?? (current[bare] != nil ? bare : nil), let name = current[here] { names[id] = name }
        }
        return names
    }
    /// The restaurant the newest item in a meal comes from, so the next search opens on its menu.
    /// Nil when that item is a supermarket, everyday, community or your own food.
    func restaurant(of items: [Portion]) -> String? {
        guard let id = items.last?.food.chain, catalog.chains.contains(where: { $0.id == id }) else { return nil }
        return id
    }
    private func write(_ updated: AppData) throws {
        guard loadError == nil, updated.isValid else { throw CocoaError(.fileReadCorruptFile) }
        let bytes = try JSONEncoder().encode(updated)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }
    /// Saves a change. With `undo`, the banner offers to reverse it; any other change clears that offer.
    @discardableResult func change(undo label: String? = nil, _ action: (inout AppData) -> Void) -> Bool {
        var updated = data; action(&updated)
        let earned = updated.earnMoments(comparedTo: data, chainNames: restaurantChainNames)
        let old = data
        do { try write(updated) } catch { errorMessage = String(localized: "Couldn’t save: \(error.localizedDescription)"); return false }
        data = updated
        undo = label.map { UndoStep(label: $0, snapshot: old) }
        moments += earned
        refreshWidgets()
        logsChanged?(old, updated)
        saved?()
        return true
    }
    func undoLast() {
        guard let step = undo else { return }
        let old = data
        do { try write(step.snapshot) } catch { errorMessage = String(localized: "Couldn’t undo: \(error.localizedDescription)"); return }
        data = step.snapshot; undo = nil; notice = nil; moments = []
        refreshWidgets()
        logsChanged?(old, data)
        saved?()
    }
    /// Starts again with nothing saved: no foods, log, weights, targets or meal. Can't be undone.
    /// iCloud and Apple Health aren't touched here (see `DataDeletion`).
    @discardableResult func eraseEverything() -> Bool {
        let fresh = AppData()
        // Also works when the saved file couldn't be read: that file is replaced too.
        loadError = nil
        do { try write(fresh) } catch { errorMessage = String(localized: "Couldn’t delete your data: \(error.localizedDescription)"); return false }
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent().appending(path: "foods.json"))
        data = fresh; undo = nil; notice = nil
        refreshWidgets()
        return true
    }
    /// Takes the latest step counts from Apple Health, keeping the last seven days for the widget.
    func updateSteps(_ steps: [String: Double], now: Date = Date()) {
        let calendar = Calendar.current
        let keep = Set((0..<7).compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }.map(dayKey))
        let recent = steps.filter { keep.contains($0.key) }
        guard recent != widgetSteps else { return }
        let today = dayKey(now)
        if stepsMarkedDay != today, let moment = Moment.stepsReached(before: widgetSteps, after: recent, goal: Steps.goal(data), day: today) {
            stepsMarkedDay = today
            moments.append(moment)
        }
        widgetSteps = recent
        refreshWidgets()
    }
    /// Takes the latest active energy from Apple Health, keeping the last seven days for the widget and Apple Watch.
    func updateActiveEnergy(_ energy: [String: Double], now: Date = Date()) {
        let calendar = Calendar.current
        let keep = Set((0..<7).compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }.map(dayKey))
        let recent = energy.filter { keep.contains($0.key) }
        guard recent != widgetEnergy else { return }
        widgetEnergy = recent
        refreshWidgets()
    }
    func dismissUndo(_ id: UndoStep.ID) { if undo?.id == id { undo = nil } }
    /// Takes data synced from another device. Doesn't touch Apple Health or trigger another upload.
    @discardableResult func applySynced(_ incoming: AppData) -> Bool {
        let incoming = incoming.droppingOutOfRangeDates()
        guard incoming.isValid else { return false }
        do { try write(incoming) } catch { return false }
        data = incoming; undo = nil; refreshWidgets()
        synced?()
        return true
    }
    @discardableResult func saveFood(_ food: Food) -> Bool {
        change { state in
            if let i = state.foods.firstIndex(where: { $0.id == food.id }) { state.foods[i] = food }
            else { state.foods.append(food) }
        }
    }
    /// Keeps a logged food (usually a scanned product) in My foods, so the "+" there or scanning it again logs it straight away.
    /// A food that already has this barcode is updated rather than added twice. Returns the saved food.
    @discardableResult func saveToMyFoods(_ food: Food) -> Food? {
        var value = food; value.chain = "mine"; value.modifiers = nil
        // A shared food becomes your own copy: its own ID, nobody else's, and not shared on again unless you choose to.
        if food.isCommunity { value.id = UUID().uuidString; value.contributor = nil; value.shared = nil }
        // One decimal place, like foods saved from the editor.
        value.cal = value.cal.tenth; value.kj = value.cal * 4.184; value.p = value.p.tenth
        value.c = value.c?.tenth; value.f = value.f?.tenth; value.nut = value.nut?.mapValues(\.tenth)
        if let code = food.barcode, let existing = BarcodeLookup.match(code, in: data.foods) { value.id = existing.id }
        return saveFood(value) ? value : nil
    }
    static let pinLimit = 8
    /// Pinned foods with today's figures where the item is still on the menu or in My foods.
    var pinnedFoods: [Food] {
        let pins = data.pinned ?? []
        guard !pins.isEmpty else { return [] }
        let ids = Set(pins.map(\.id))
        let current = Dictionary(foods.filter { ids.contains($0.id) }.map { ($0.id, $0) }) { a, _ in a }
        return pins.map { current[$0.id] ?? $0 }
    }
    func isPinned(_ food: Food) -> Bool { (data.pinned ?? []).contains { $0.id == food.id } }
    /// Pins or unpins a food. Pins past the limit are refused with a notice rather than pushing an older one out.
    func togglePin(_ food: Food) {
        if isPinned(food) {
            if change({ $0.pinned?.removeAll { $0.id == food.id } }) { notice = String(localized: "Unpinned \(food.name)") }
        } else if (data.pinned ?? []).count >= Self.pinLimit {
            refuse(String(localized: "You can pin up to \(Self.pinLimit) foods. Unpin one first."))
        } else {
            var copy = food; copy.modifiers = nil
            if change({ $0.pinned = ($0.pinned ?? []) + [copy] }) { notice = String(localized: "Pinned \(food.name)") }
        }
    }
    /// Saves an edited logged meal, moving it to `newDay` when its date changed. Undo puts the old version back.
    @discardableResult func updateLog(_ entry: LogEntry, day: String, to newDay: String) -> Bool {
        guard entry.isValid, data.logs[day]?.contains(where: { $0.id == entry.id }) == true else { return false }
        let currentGoals = goals
        return change(undo: String(localized: "Edited \(entry.name)")) { state in
            if day == newDay, let i = state.logs[day]?.firstIndex(where: { $0.id == entry.id }) {
                state.logs[day]?[i] = entry
            } else {
                state.logs[day]?.removeAll { $0.id == entry.id }
                state.logs[newDay, default: []].append(entry)
                if state.dayGoals[newDay] == nil { state.dayGoals[newDay] = currentGoals }
            }
        }
    }
    /// Saves changes to a saved meal (its name and items). Undo puts the old version back.
    @discardableResult func updateMeal(_ meal: SavedMeal) -> Bool {
        guard meal.isValid, data.meals.contains(where: { $0.id == meal.id }) else { return false }
        return change(undo: String(localized: "Edited \(meal.name)")) { state in
            if let i = state.meals.firstIndex(where: { $0.id == meal.id }) { state.meals[i] = meal }
        }
    }
    @discardableResult func add(_ items: [Portion]) -> Bool {
        let added = change { state in
            for item in items {
                if let i = state.tray.firstIndex(where: { $0.food == item.food }) { state.tray[i].quantity += item.quantity }
                else { var fresh = item; fresh.id = UUID(); state.tray.append(fresh) }
            }
            state.tray = combined(state.tray)
        }
        if added { notice = String(localized: "Added to your meal") }
        return added
    }
    /// `time` stamps the entry with when it was asked for (a queued widget tap) rather than now.
    @discardableResult func log(_ items: [Portion], name: String, date: Date, clearTray: Bool = false, mealTime: MealTime? = nil, time: Date? = nil) -> Bool {
        let key = dayKey(date), currentGoals = goals
        let logged = change(undo: String(localized: "Logged \(name)")) {
            $0.logs[key, default: []].append(LogEntry(name: name, items: combined(items), time: time ?? Date(), mealTime: mealTime))
            if $0.dayGoals[key] == nil { $0.dayGoals[key] = currentGoals }
            if clearTray { $0.tray = [] }
        }
        if logged { mealsLoggedPulse += 1 }
        return logged
    }
    /// Saves a weigh-in, and shows how far it's come towards the goal weight unless reaching the goal is already being marked.
    /// Logs a weigh-in, with an estimate of how much of it is water drunk in the hours before (see `WaterWeight`).
    @discardableResult func logWeight(_ entry: WeightEntry) -> Bool {
        var entry = entry
        if entry.waterKG == nil { let water = WaterWeight.kilograms(at: entry.date, in: data); entry.waterKG = water > 0 ? water : nil }
        guard change(undo: String(localized: "Logged \(entry.kg.kgText) kg"), { $0.weights = $0.weightLog + [entry] }) else { return false }
        if !moments.contains(where: { if case .goalReached = $0 { true } else { false } }), let moment = data.weighInMoment { moments.append(moment) }
        return true
    }
    /// Logs straight to today, under the meal time that fits the clock unless one is given.
    /// With `yesterday`, it goes to the day before instead, for a meal that was forgotten.
    @discardableResult func logNow(_ items: [Portion], name: String, mealTime: MealTime = .suggested(), yesterday: Bool = false) -> Bool {
        let date = yesterday ? Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date() : Date()
        guard log(QuickLog.copies(items), name: name, date: date, mealTime: mealTime) else { return false }
        notice = yesterday ? String(localized: "Logged to yesterday’s \(mealTime.title.lowercased())") : String(localized: "Logged to \(mealTime.title.lowercased())")
        return true
    }
    /// Adds water to a day (or takes some off with a negative amount). Returns false if it couldn't be saved.
    /// With `undoable`, the toast offers Undo ("Added 500 mL of water"). Water added to today is also noted with the time it was
    /// drunk, `at` (now, unless a widget tap was queued earlier), so a weigh-in soon after can allow for it.
    @discardableResult func addWater(_ millilitres: Double, on date: Date = Date(), at time: Date = Date(), undoable: Bool = false) -> Bool {
        let key = dayKey(date)
        guard millilitres.isFinite, millilitres != 0, millilitres.magnitude <= Water.dayLimit else { return false }
        let label = undoable ? (millilitres > 0 ? String(localized: "Added \(Water.text(millilitres)) of water") : String(localized: "Took off \(Water.text(-millilitres)) of water")) : nil
        return change(undo: label) { state in
            Water.adding(millilitres, on: key, to: &state)
            WaterWeight.record(millilitres, on: key, at: time, in: &state)
        }
    }
    /// Saves the daily water target and glass size, each only if it's within range.
    @discardableResult func setWater(target: Double, glass: Double) -> Bool {
        guard Water.targetRange.contains(target), Water.glassRange.contains(glass) else { return false }
        return change { $0.waterTarget = target; $0.waterGlass = glass }
    }
    /// Starts a fast, from now or an earlier time such as the last food logged.
    @discardableResult func startFast(at time: Date = Date()) -> Bool {
        guard Fasting.current(data) == nil else { return false }
        return change { Fasting.starting(at: time, goal: Fasting.goal($0), in: &$0) }
    }
    /// Ends the running fast. The banner offers to undo it, so a mis-tap doesn't lose the fast.
    @discardableResult func endFast(at time: Date = Date()) -> Bool {
        guard let fast = Fasting.current(data) else { return false }
        let label = String(localized: "Ended your fast after \(Fasting.text(time.timeIntervalSince(fast.start)))")
        return change(undo: label) { Fasting.ending(at: time, in: &$0) }
    }
    @discardableResult func editFast(_ id: UUID, start: Date, end: Date?, goal: Double? = nil) -> Bool {
        var check = data
        guard Fasting.editing(id, start: start, end: end, goal: goal, in: &check) else { return false }
        return change { Fasting.editing(id, start: start, end: end, goal: goal, in: &$0) }
    }
    /// Logs a fast that has already ended, such as one kept before using Leanrrr.
    @discardableResult func addFast(start: Date, end: Date, goal: Double) -> Bool {
        var check = data
        guard Fasting.adding(start: start, end: end, goal: goal, in: &check) else { return false }
        return change { Fasting.adding(start: start, end: end, goal: goal, in: &$0) }
    }
    @discardableResult func deleteFast(_ id: UUID) -> Bool {
        change(undo: String(localized: "Deleted a fast")) { Fasting.deleting(id, in: &$0) }
    }
    /// Turns the calorie bank on (with the default weekly limit) or off. Off forgets which days it was opened.
    @discardableResult func setCalorieBank(_ on: Bool) -> Bool {
        guard on != CalorieBank.isOn(data) else { return true }
        return change { $0.calorieBank = on ? CalorieBank.Settings() : nil }
    }
    @discardableResult func setCalorieBankLimit(_ limit: Double) -> Bool {
        guard CalorieBank.limits.contains(limit), data.calorieBank != nil else { return false }
        return change { $0.calorieBank?.limit = limit }
    }
    /// Adds what's banked to today's target, or takes it back off.
    @discardableResult func openCalorieBank(_ open: Bool, on date: Date = Date()) -> Bool {
        guard CalorieBank.isOn(data), CalorieBank.isOpen(data, on: dayKey(date)) != open else { return false }
        return change(undo: open ? String(localized: "Used banked calories") : nil) { CalorieBank.setting(open: open, on: date, in: &$0) }
    }
    /// Saves the fasting goal. A fast already going keeps the goal it started with unless `current` is set.
    @discardableResult func setFastGoal(_ hours: Double, current: Bool = true) -> Bool {
        let hours = hours.rounded()
        guard Fasting.goalRange.contains(hours) else { return false }
        return change { state in
            state.fastGoal = hours
            if current, let index = state.fasts?.lastIndex(where: { $0.end == nil }) { state.fasts?[index].goalHours = hours }
        }
    }
    /// Saves when the daily fast usually starts, in minutes after midnight, to the nearest 15 minutes.
    @discardableResult func setFastStart(_ minute: Int) -> Bool {
        let rounded = ((Int((Double(minute) / 15).rounded()) * 15) % Fasting.minutesInDay + Fasting.minutesInDay) % Fasting.minutesInDay
        return change { $0.fastFrom = rounded }
    }
    /// Saves the daily step goal if it's within range.
    @discardableResult func setStepGoal(_ goal: Double) -> Bool {
        guard Steps.goalRange.contains(goal) else { return false }
        return change { $0.stepGoal = goal }
    }
    /// Uses a check-in's targets, or keeps the current ones, and notes the check-in either way.
    @discardableResult func finishCheckIn(_ suggestion: CheckIn.Suggestion, accept: Bool) -> Bool {
        let activeID = goals.id
        return change(undo: accept ? String(localized: "Updated your targets") : nil) { state in
            CheckIn.record(suggestion, accepted: accept, into: &state)
            state.checkInPace = suggestion.pace
            guard accept, let index = state.goalSets.firstIndex(where: { $0.id == activeID }) else { return }
            state.goalSets[index].values.merge(suggestion.values) { _, new in new }
            state.activeGoal = activeID
            state.dayGoals[dayKey(Date())] = state.goalSets[index]
        }
    }
    @discardableResult func setCheckInPace(_ pace: Double) -> Bool {
        guard CheckIn.paceRange.contains(pace) else { return false }
        return change { $0.checkInPace = pace }
    }
    /// Adds a meal to a day's plan.
    @discardableResult func plan(_ items: [Portion], name: String, mealTime: MealTime, on date: Date) -> Bool {
        change { state in
            MealPlan.pruned(&state)
            MealPlan.add(items, name: name, mealTime: mealTime, on: dayKey(date), to: &state)
        }
    }
    @discardableResult func removePlanned(_ id: LogEntry.ID, on date: Date) -> Bool {
        change(undo: String(localized: "Removed from your plan")) { MealPlan.remove(id, on: dayKey(date), from: &$0) }
    }
    /// Logs planned meals for a day: now if it's today, otherwise at the time each was planned for.
    @discardableResult func logPlanned(_ ids: Set<LogEntry.ID>, on date: Date) -> Bool {
        let key = dayKey(date), currentGoals = goals
        let time = Calendar.current.isDateInToday(date) ? Date() : Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        return change(undo: ids.count == 1 ? String(localized: "Logged from your plan") : String(localized: "Logged your plan")) {
            MealPlan.log(ids, on: key, at: time, goals: currentGoals, into: &$0)
        }
    }
    func export() throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(data)
    }
    func decodeBackup(_ bytes: Data) throws -> AppData {
        if let decoded = try? JSONDecoder().decode(AppData.self, from: bytes) {
            let current = decoded.droppingOutOfRangeDates()
            if current.isValid { return current }
        }
        if let legacy = try? FoodBackup.decode(bytes) { var result = AppData(); result.foods = legacy.foods.map(Food.legacy); result.goalSets = data.goalSets; return result }
        return try WebBackup.decode(bytes, catalog: catalog)
    }
    /// `premium`: whether Even Leanrrr is on, without which the backup can't turn on or open the calorie bank.
    func merge(_ backup: AppData, premium: Bool) -> Bool {
        guard backup.isValid else { errorMessage = String(localized: "This backup is invalid."); return false }
        return change { state in state = Self.merged(state, Self.withoutNewSharing(backup, over: state), premium: premium) }
    }
    /// An imported file can't turn sharing on: that takes the switch in the food editor, after the sharing agreement.
    /// A food already shared on this device stays as it is here, so an import never changes what others see.
    /// iCloud sync between your own devices doesn't go through this.
    static func withoutNewSharing(_ backup: AppData, over current: AppData) -> AppData {
        let sharedHere = Set(current.foods.filter { $0.shared == true }.map(\.id))
        var backup = backup
        backup.foods.removeAll { sharedHere.contains($0.id) }
        for i in backup.foods.indices where backup.foods[i].shared == true { backup.foods[i].shared = nil }
        return backup
    }
    /// Everything in `current` plus `incoming`; entries with the same ID take the incoming version.
    /// Without `premium` (Even Leanrrr), the calorie bank can't be turned on or have days opened by the merge.
    static func merged(_ current: AppData, _ backup: AppData, premium: Bool = false) -> AppData {
        var state = current
        for food in backup.foods {
            if let i = state.foods.firstIndex(where: { $0.id == food.id }) { state.foods[i] = food }
            else { state.foods.append(food) }
        }
        for meal in backup.meals {
            if let i = state.meals.firstIndex(where: { $0.id == meal.id }) { state.meals[i] = meal }
            else { state.meals.append(meal) }
        }
        for (day, entries) in backup.logs {
            for entry in entries {
                if let i = state.logs[day]?.firstIndex(where: { $0.id == entry.id }) { state.logs[day]?[i] = entry }
                else { state.logs[day, default: []].append(entry) }
            }
        }
        for goal in backup.goalSets {
            if let i = state.goalSets.firstIndex(where: { $0.id == goal.id }) { state.goalSets[i] = goal }
            else { state.goalSets.append(goal) }
        }
        state.dayGoals.merge(backup.dayGoals) { _, incoming in incoming }
        if let pins = backup.pinned {
            var merged = state.pinned ?? []
            for pin in pins where !merged.contains(where: { $0.id == pin.id }) { merged.append(pin) }
            state.pinned = Array(merged.prefix(pinLimit))
        }
        // The goal set most recently wins.
        if let goal = backup.weightGoal, goal.set > (state.weightGoal?.set ?? .distantPast) { state.weightGoal = goal }
        // Water totals only go up in a merge, so a day logged on two devices isn't lost; the target and glass fill a gap.
        if let incoming = backup.water {
            var water = state.water ?? [:]
            for (day, millilitres) in incoming { water[day] = max(water[day] ?? 0, millilitres) }
            state.water = water
        }
        state.waterSips = WaterWeight.merged(state.waterSips, backup.waterSips)
        WaterWeight.tidy(&state)
        if state.waterTarget == nil { state.waterTarget = backup.waterTarget }
        if state.waterGlass == nil { state.waterGlass = backup.waterGlass }
        if state.stepGoal == nil { state.stepGoal = backup.stepGoal }
        // Check-ins are kept by ID and the pace fills a gap; planned meals merge like the log.
        if let incoming = backup.checkIns {
            var records = state.checkIns ?? []
            for record in incoming where !records.contains(where: { $0.id == record.id }) { records.append(record) }
            state.checkIns = Array(records.sorted { $0.date < $1.date }.suffix(52))
        }
        if state.checkInPace == nil { state.checkInPace = backup.checkInPace }
        state.calorieBank = CalorieBank.merged(state.calorieBank, premium ? backup.calorieBank : CalorieBank.withoutPremium(backup.calorieBank, over: state.calorieBank))
        if let incoming = backup.plans {
            var plans = state.plans ?? [:]
            for (day, entries) in incoming {
                for entry in entries {
                    if let i = plans[day]?.firstIndex(where: { $0.id == entry.id }) { plans[day]?[i] = entry }
                    else { plans[day, default: []].append(entry) }
                }
            }
            state.plans = plans.isEmpty ? nil : plans
        }
        if !backup.measurementLog.isEmpty {
            var measurements = state.measurementLog
            for entry in backup.measurementLog {
                if let i = measurements.firstIndex(where: { $0.id == entry.id }) { measurements[i] = entry } else { measurements.append(entry) }
            }
            state.measurements = measurements
        }
        if state.tray.isEmpty { state.tray = backup.tray }
        if !backup.weightLog.isEmpty {
            var weights = state.weightLog
            for weight in backup.weightLog {
                if let i = weights.firstIndex(where: { $0.id == weight.id }) { weights[i] = weight } else { weights.append(weight) }
            }
            state.weights = weights
        }
        return state
    }

    /// `merged` (where the other device's copy won each item both had) with this device's own changes put back. Anything that
    /// differs here from `base`, the copy both devices last agreed on, was changed on this device since, so its version wins:
    /// an edited meal, food, target set, weight or measurement, a logged meal moved to another day, or water added or taken off.
    static func keepingLocalEdits(_ merged: AppData, local: AppData, base: AppData) -> AppData {
        var state = merged
        func keep<T: Identifiable & Equatable>(_ items: inout [T], local: [T], base: [T]) {
            let before = Dictionary(base.map { ($0.id, $0) }) { a, _ in a }
            for item in local where before[item.id] != item {
                if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item } else { items.append(item) }
            }
        }
        func keep(_ days: inout [String: [LogEntry]], local: [String: [LogEntry]], base: [String: [LogEntry]]) {
            var before: [UUID: (day: String, entry: LogEntry)] = [:]
            for (day, entries) in base { for entry in entries { before[entry.id] = (day, entry) } }
            for (day, entries) in local {
                for entry in entries {
                    if let old = before[entry.id], old.day == day, old.entry == entry { continue }
                    // Moved to this day here: out of any day the other copy still has it on.
                    for other in Array(days.keys) where other != day && days[other]?.contains(where: { $0.id == entry.id }) == true {
                        days[other]?.removeAll { $0.id == entry.id }
                        if days[other]?.isEmpty == true { days[other] = nil }
                    }
                    if let i = days[day]?.firstIndex(where: { $0.id == entry.id }) { days[day]?[i] = entry }
                    else { days[day, default: []].append(entry) }
                }
            }
        }
        keep(&state.foods, local: local.foods, base: base.foods)
        keep(&state.meals, local: local.meals, base: base.meals)
        keep(&state.goalSets, local: local.goalSets, base: base.goalSets)
        for (day, goal) in local.dayGoals where base.dayGoals[day] != goal { state.dayGoals[day] = goal }
        keep(&state.logs, local: local.logs, base: base.logs)
        if local.plans != nil || base.plans != nil {
            var plans = state.plans ?? [:]
            keep(&plans, local: local.plans ?? [:], base: base.plans ?? [:])
            state.plans = plans.isEmpty ? nil : plans
        }
        if !local.weightLog.isEmpty {
            var weights = state.weightLog
            keep(&weights, local: local.weightLog, base: base.weightLog)
            state.weights = weights
        }
        if !local.measurementLog.isEmpty {
            var measurements = state.measurementLog
            keep(&measurements, local: local.measurementLog, base: base.measurementLog)
            state.measurements = measurements
        }
        // A day's water changed here (added, or taken off) beats the merge's higher total.
        let waterHere = local.water ?? [:], waterBefore = base.water ?? [:]
        var water = state.water ?? [:]
        for day in Set(waterHere.keys).union(waterBefore.keys) where waterHere[day] != waterBefore[day] { water[day] = waterHere[day] }
        state.water = water.isEmpty ? nil : water
        state.waterSips = WaterWeight.keepingLocal(state.waterSips, local: local.waterSips, base: base.waterSips)
        WaterWeight.tidy(&state)
        // The bank switched, its limit changed or a day opened or closed here wins over the merge's union of open days.
        if local.calorieBank != base.calorieBank { state.calorieBank = local.calorieBank }
        return state
    }
}
