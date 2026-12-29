import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main struct AppChecks {
    /// Coles and Woolworths: their own file, found by the order finder and search, and kept out of the restaurant lists.
    @MainActor static func supermarketChecks(_ catalogURL: URL) throws {
        let url = catalogURL.deletingLastPathComponent().appending(path: "SupermarketFoods.json")
        let shops = try JSONDecoder().decode(MenuCatalog.self, from: Data(contentsOf: url))
        assert(Set(shops.chains.map(\.id)) == Set(MenuRegion.australia.supermarketIDs) && shops.foods.count > 500)
        assert(shops.foods.allSatisfy { $0.isValid && $0.isSupermarket && ["main", "snack"].contains($0.cat) && !$0.mismatch })
        assert(Set(shops.foods.map(\.id)).count == shops.foods.count)
        assert(shops.foods.allSatisfy { $0.diet == nil && $0.productSource != nil })   // unknown stays unknown
        for chain in MenuRegion.australia.supermarketIDs {
            assert(shops.foods.contains { $0.chain == chain && $0.cat == "main" } && shops.foods.contains { $0.chain == chain && $0.cat == "snack" })
        }
        // Every other country's shelf file: its own shops only, the same checks as Australia's, and its barcodes found by a scan.
        for region in MenuRegion.allCases where region != .australia && region.hasSupermarkets {
            let file = catalogURL.deletingLastPathComponent().appending(path: region.supermarketFile + ".json")
            let list = try JSONDecoder().decode(MenuCatalog.self, from: Data(contentsOf: file))
            assert(Set(list.chains.map(\.id)).isSubset(of: region.supermarketIDs) && list.foods.count > 150, "\(region)")
            assert(list.foods.allSatisfy { $0.isValid && $0.isSupermarket && list.chains.map(\.id).contains($0.chain) && ["main", "snack"].contains($0.cat) && !$0.mismatch && $0.diet == nil && $0.productSource != nil }, "\(region)")
            assert(Set(list.foods.map(\.id)).count == list.foods.count && list.foods.allSatisfy { $0.chain.hasPrefix(region.chainPrefix) })
            let item = list.foods[list.foods.count / 2]
            assert(BarcodeLookup.shelf(String(item.id.split(separator: ":").last!), in: list.foods)?.food.chain.hasPrefix(region.chainPrefix) == true)
        }
        // Scanning a listed product's barcode finds it without going online, keeping the barcode; a 12-digit UPC matches its EAN.
        let listed = shops.foods[0]
        let code = String(listed.id.split(separator: ":").last!)
        let scanned = BarcodeLookup.shelf(code, in: shops.foods)!
        assert(scanned.food.id == listed.id && scanned.food.barcode == code && !scanned.per100 && scanned.sourceURL == listed.productSource)
        assert(BarcodeLookup.shelf("0" + code, in: shops.foods)?.food.id == listed.id && BarcodeLookup.shelf("9300000000000", in: shops.foods) == nil)
        assert(BarcodeLookup.shelf(code, in: shops.foods.map { var f = $0; f.chain = "kfc"; return f }) == nil)
        let started = ContinuousClock.now
        let meals = MealFinder.find(shops.foods, query: FindQuery(chains: ["woolworths"], calories: 600, protein: 30, supermarket: true))
        assert(ContinuousClock.now - started < .seconds(4))
        assert(!meals.isEmpty && meals.allSatisfy { $0.chain == "woolworths" && $0.total.cal <= 600 })
        // Too few calories for a meal still finds a snack.
        let snacks = MealFinder.find(shops.foods, query: FindQuery(calories: 200, protein: 15, maxItems: 1, supermarket: true))
        assert(snacks.allSatisfy { $0.items.count == 1 } && snacks.contains { $0.items[0].food.cat == "snack" })
        // Neither shop says what's in a product here, so dietary needs leave them out rather than guess.
        var strict = FindQuery(calories: 600, protein: 30, supermarket: true)
        strict.diet = DietFilter(options: [.peanut])
        assert(MealFinder.find(shops.foods, query: strict).isEmpty)
        // "Woolies" and "supermarket" in a question.
        let names = ["woolworths": "Woolworths", "coles": "Coles", "kfc": "KFC"]
        let asked = AskLeanr.parse("40 g protein at woolies", chainNames: names, defaults: FindQuery())
        assert(asked.query.chains == ["woolworths"] && asked.query.usesSupermarkets)
        let general = AskLeanr.parse("ready meal under 500 calories", chainNames: names, defaults: FindQuery())
        assert(general.query.chains.isEmpty && general.query.usesSupermarkets && general.understood.contains("Coles and Woolworths"))
        assert(!AskLeanr.parse("40 g protein at KFC", chainNames: names, defaults: FindQuery()).query.usesSupermarkets)
        assert(AskLeanr.parse("coleslaw at KFC under 300 calories", chainNames: names, defaults: FindQuery()).query.chains == ["kfc"])
        assert(AskLeanr.parse("40 g protein at KFC's", chainNames: names, defaults: FindQuery()).query.chains == ["kfc"])
        assert(AskLeanr.parse("coles chicken", chainNames: names, defaults: FindQuery()).query.chains == ["coles"])
        // The store shows them to search and supermarket mode only.
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = AppStore(url: root.appending(path: "state.json"), catalogURL: catalogURL, legacyURL: nil, supermarketURL: url)
        assert(store.supermarket.count == shops.foods.count && store.chainName("coles") == "Coles")
        assert(!store.foods.contains(where: \.isSupermarket) && !store.orderFoods.contains(where: \.isSupermarket))
        assert(store.searchFoods.contains(where: \.isSupermarket) && store.searchChainNames["woolworths"] == "Woolworths")
        assert(store.orderFoods(for: FindQuery(supermarket: true)).allSatisfy(\.isSupermarket))
        assert(store.orderFoods(for: FindQuery(chains: ["coles", "kfc"])).contains { $0.chain == "kfc" })
        assert(!store.orderFoods(for: FindQuery()).contains(where: \.isSupermarket))
        assert(!store.catalog.chains.contains { Food.supermarkets.contains($0.id) })
        let search = FoodSearch.browse(store.searchFoods, chainNames: store.searchChainNames, request: .init(search: "coles chicken", category: "main"))
        assert(!search.isEmpty && search.allSatisfy { $0.chain == "coles" || $0.name.lowercased().contains("coles") })
    }

    /// The day breakdown behind a tap on Today's targets: macro shares, micronutrient totals, which foods listed them, and sources.
    /// The US menu (`MenuRegion.unitedStates`): its own file with its own chain ids, switched to from setup or Settings.
    @MainActor static func usMenuChecks(_ catalogURL: URL, australia: MenuCatalog) throws {
        let usURL = catalogURL.deletingLastPathComponent().appending(path: "MenuData-US.json")
        let us = try JSONDecoder().decode(MenuCatalog.self, from: Data(contentsOf: usURL))
        assert(us.format == MenuUpdates.format && us.foods.count > 700)
        let chains = Set(us.chains.map(\.id))
        assert(chains.isSuperset(of: ["mine", "us-mcd", "us-cfa", "us-wendys", "us-tacobell", "us-panda", "us-bk", "us-popeyes", "us-arbys", "us-fiveguys",
                                      "us-deltaco", "us-epl", "us-jitb", "us-innout", "us-hardees", "us-carlsjr", "us-chipotle", "us-jimmyjohns", "us-firehouse",
                                      "us-krispykreme", "us-jacks", "us-culvers", "us-kfc", "us-pizzahut", "us-potbelly", "us-mcalisters", "us-marcos",
                                      "us-papamurphys", "us-blaze", "us-tacojohns", "us-jets", "us-sheetz", "us-ihop", "us-applebees", "us-chilis"]))
        // Nutritionix guides (10 Dec 2026): a pick-one item is one row per option; build-your-own parts are left out.
        let wing = us.foods.first { $0.id == "us-kfc:original-recipe-chicken-whole-wing" }!
        assert(wing.cal == 130 && wing.chain == "us-kfc" && !us.foods.contains { $0.chain == "us-blaze" && $0.name.hasPrefix("Build Your Own") })
        // Sit-down guides: an IHOP breakfast whose eggs the guide leaves as a choice counts scrambled eggs; placeholder rows are left out.
        let sampler = us.foods.first { $0.id == "us-ihop:breakfast-sampler-scrambled-eggs" }!
        assert(sampler.cal == 1170 && !us.foods.contains { $0.chain == "us-ihop" && $0.name.hasPrefix("Quick 2-Egg") })
        // Kids meals from the guide's own side and drink choices; a diet drink at 0 Cal stays on the menu.
        let kfcKids = us.foods.first { $0.id == "us-kfc:kentucky-fried-chicken-nuggets-kids-meal" }!
        assert(kfcKids.cal == 500 && kfcKids.modifiers!.contains { $0.group == "meal-drink" })
        assert(us.foods.first { $0.id == "us-tacojohns:diet-pepsi-large" }?.cal == 0 && us.foods.first { $0.id == "us-tacojohns:mug-root-beer-small" }?.cal == 220)
        assert(us.foods.allSatisfy { $0.isValid && chains.contains($0.chain) } && Set(us.foods.map(\.id)).count == us.foods.count)
        let cfaMeal = us.foods.first { $0.id == "us-cfa:chick-fil-a-chicken-sandwich-meal" }!
        assert(cfaMeal.kj == 4225 && cfaMeal.modifiers!.filter { $0.group == "meal-drink" }.count > 5)
        assert(Set(us.foods.map(\.id)).isDisjoint(with: australia.foods.map(\.id)))   // logs from either menu never collide
        for region in [MenuRegion.australia, .unitedStates] {
            assert(region.quiz.allSatisfy { item in (region == .australia ? australia : us).foods.contains { $0.id == item.id } })
        }
        // Nicknames are written with Australian ids; the US menu's chains carry "us-".
        let names = Dictionary(uniqueKeysWithValues: us.chains.map { ($0.id, $0.name) })
        assert(MenuRegion.chain("mcd", in: names) == "us-mcd" && MenuRegion.chain("oporto", in: names) == nil)
        for id in Set(Assistant.nicknames.values).union(MealPhoto.brandAliases.values) where id.hasPrefix("us-") { assert(chains.contains(id), "unknown chain \(id)") }
        // Hungry Jack's nicknames find Burger King, and Popeyes has its own.
        assert(MenuRegion.chain("hj", in: names) == "us-bk" && MealPhoto.chain(for: "Burger King", chainNames: names) == "us-bk")
        assert(AskLeanr.parse("40 g protein at popeyes", chainNames: names, defaults: FindQuery()).query.chains == ["us-popeyes"])
        assert(AskLeanr.parse("40 g protein at maccas", chainNames: names, defaults: FindQuery()).query.chains == ["us-mcd"])
        assert(AskLeanr.parse("high protein at chick fil a", chainNames: names, defaults: FindQuery()).query.chains == ["us-cfa"])
        assert(AskLeanr.parse("dinner at wendys under 700 calories", chainNames: names, defaults: FindQuery()).query.chains == ["us-wendys"])
        assert(MealPhoto.chain(for: "McDonald's", chainNames: names) == "us-mcd" && MealPhoto.chain(for: "Taco Bell", chainNames: names) == "us-tacobell")
        let meals = MealFinder.find(us.foods, query: FindQuery(chains: ["us-cfa"], calories: 600, protein: 40))
        assert(!meals.isEmpty && meals.allSatisfy { $0.chain == "us-cfa" && $0.total.cal <= 600 })
        // Switching keeps your data and drops the Australian supermarkets; switching back brings them back.
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let shopsURL = catalogURL.deletingLastPathComponent().appending(path: "SupermarketFoods.json")
        let store = AppStore(url: root.appending(path: "state.json"), region: .australia, catalogURL: catalogURL, legacyURL: nil, supermarketURL: shopsURL)
        assert(store.saveFood(Food(id: "mine-1", name: "Protein shake", kj: 800, cal: 190, p: 30)))
        assert(store.useRegion(.unitedStates, menuURL: usURL))
        assert(store.region == .unitedStates && MenuRegion.saved == .unitedStates && store.catalog.foods.count == us.foods.count)
        assert(store.supermarket.isEmpty && store.supermarketChains.isEmpty && store.data.foods.contains { $0.id == "mine-1" })
        assert(store.useRegion(.australia, menuURL: catalogURL, supermarketURL: shopsURL))
        assert(store.catalog.foods.count == australia.foods.count && !store.supermarket.isEmpty)
        assert(!store.useRegion(.unitedStates, menuURL: root.appending(path: "missing.json")) && store.region == .australia)
        // Sushi Jiro's note shows before the first of its rolls is logged, once; other chains have none.
        let noteDefaults = UserDefaults(suiteName: "lognote.checks")!; noteDefaults.removePersistentDomain(forName: "lognote.checks")
        let roll = Portion(food: store.catalog.foods.first { $0.id == "jiro:dragon-roll" }!), bigMac = Portion(food: store.catalog.foods.first { $0.chain == "mcd" }!)
        assert(store.logNote(for: [bigMac], defaults: noteDefaults) {} == nil)
        let note = store.logNote(for: [bigMac, roll], defaults: noteDefaults) {}
        assert(note?.chain == "jiro" && note?.title == "Sushi Jiro" && note?.message.contains("middle of each range") == true)
        store.markLogNoteSeen("jiro", defaults: noteDefaults)
        assert(store.logNote(for: [roll], defaults: noteDefaults) {} == nil)
        noteDefaults.removePersistentDomain(forName: "lognote.checks")
        UserDefaults.standard.removeObject(forKey: MenuRegion.key)
        try? FileManager.default.removeItem(at: root)
    }

    /// Canada, the UK, New Zealand, South Africa, India, Singapore and Egypt: each its own file and chain prefix, with nicknames, quiz meals and store links that resolve.
    @MainActor static func intlMenuChecks(_ catalogURL: URL, australia: MenuCatalog) throws {
        let expected: [MenuRegion: Set<String>] = [.canada: ["mine", "ca-mcd", "ca-bk", "ca-tims", "ca-aw", "ca-popeyes", "ca-sub", "ca-marybrowns", "ca-cora", "ca-boosterjuice", "ca-menchies", "ca-baskinrobbins"], .unitedKingdom: ["mine", "uk-mcd", "uk-greggs", "uk-kfc", "uk-nandos", "uk-pret", "uk-sub", "uk-fiveguys", "uk-leon", "uk-costa", "uk-itsu", "uk-wimpy", "uk-benscookies", "uk-auntieannes"],
                                                   .newZealand: ["mine", "nz-mcd", "nz-dominos", "nz-sub", "nz-bk", "nz-burgerfuel", "nz-stpierres", "nz-muffinbreak", "nz-krispykreme"],
                                                   .southAfrica: ["mine", "za-mcd", "za-nandos", "za-wimpy", "za-debonairs", "za-kauai", "za-simplyasia", "za-cinnabon", "za-milkylane"],
                                                   .india: ["mine", "in-mcd", "in-kfc", "in-pizzahut", "in-bbqnation", "in-theobroma", "in-bwc", "in-naturals"],
                                                   .singapore: ["mine", "sg-mcd", "sg-kfc", "sg-bk", "sg-saladstop", "sg-dailycut"],
                                                   .egypt: ["mine", "eg-kfc", "eg-mcd", "eg-calories"]]
        for (region, ids) in expected {
            let url = catalogURL.deletingLastPathComponent().appending(path: region.menuFile + ".json")
            let menu = try JSONDecoder().decode(MenuCatalog.self, from: Data(contentsOf: url))
            assert(menu.format == MenuUpdates.format && menu.foods.count > (region == .egypt ? 100 : 200), "\(region) menu")
            assert(Set(menu.chains.map(\.id)) == ids, "\(region) chains")
            assert(menu.foods.allSatisfy { $0.chain.hasPrefix(region.chainPrefix) && $0.isValid }, "\(region) foods")
            assert(region.quiz.allSatisfy { item in menu.foods.contains { $0.id == item.id } }, "\(region) quiz")
            let names = Dictionary(uniqueKeysWithValues: menu.chains.map { ($0.id, $0.name) })
            assert(MenuRegion.chain("mcd", in: names) == region.chainPrefix + "mcd" && MenuRegion.chain("oporto", in: names) == nil)
            let meals = MealFinder.find(menu.foods, query: FindQuery(chains: [region.chainPrefix + "mcd"], calories: 700, protein: 30))
            assert(!meals.isEmpty && meals.allSatisfy { $0.chain == region.chainPrefix + "mcd" && $0.total.cal <= 700 }, "\(region) finder")
            // Every region has meals (combos, value meals, kids meals) built from its parts, with swaps. Egypt has none yet: its chains
            // publish one size of fries and drink, so a combo's sizes aren't known.
            assert(region == .egypt || menu.foods.filter { $0.modifiers?.contains { $0.key.hasPrefix("s:meal-") } == true }.count > 20, "\(region) meals")
        }
        let canada = Dictionary(uniqueKeysWithValues: try JSONDecoder().decode(MenuCatalog.self, from: Data(contentsOf: catalogURL.deletingLastPathComponent().appending(path: "MenuData-CA.json"))).chains.map { ($0.id, $0.name) })
        assert(AskLeanr.parse("breakfast at timmies", chainNames: canada, defaults: FindQuery()).query.chains == ["ca-tims"])
        assert(MenuRegion.chain("hj", in: canada) == "ca-bk")
        // Egypt has a restaurant called Calories, which is also what people count.
        let egypt = ["eg-kfc": "KFC", "eg-mcd": "McDonald's", "eg-calories": "Calories"]
        let counted = AskLeanr.parse("40 g protein under 600 calories", chainNames: egypt, defaults: FindQuery()).query
        assert(counted.chains.isEmpty && counted.calories == 600)
        assert(AskLeanr.parse("under 600 calories at KFC", chainNames: egypt, defaults: FindQuery()).query.chains == ["eg-kfc"])
        assert(AskLeanr.parse("under 600 calories at Calories", chainNames: egypt, defaults: FindQuery()).query.chains == ["eg-calories"])
        // None of the linked delivery apps works in Egypt, and the map opens on the country chosen.
        assert(MenuRegion.allCases.filter { !$0.hasDeliveryApps } == [.egypt])
        assert(MenuRegion.egypt.mapArea.latitude == 28.5 && MenuRegion.egypt.mapArea.longitude == 31)
        for id in Set(Assistant.nicknames.values).union(MealPhoto.brandAliases.values) where id.hasPrefix("ca-") || id.hasPrefix("uk-") || id.hasPrefix("nz-") || id.hasPrefix("za-") || id.hasPrefix("in-") || id.hasPrefix("sg-") || id.hasPrefix("eg-") {
            assert(expected.values.contains { $0.contains(id) }, "unknown chain \(id)")
        }
        // Switching to another country and back keeps your foods.
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let shopsURL = catalogURL.deletingLastPathComponent().appending(path: "SupermarketFoods.json")
        let store = AppStore(url: root.appending(path: "state.json"), region: .australia, catalogURL: catalogURL, legacyURL: nil, supermarketURL: shopsURL)
        assert(store.saveFood(Food(id: "mine-1", name: "Protein shake", kj: 800, cal: 190, p: 30)))
        assert(store.useRegion(.unitedKingdom, menuURL: catalogURL.deletingLastPathComponent().appending(path: "MenuData-GB.json")))
        assert(store.region == .unitedKingdom && store.supermarket.isEmpty && store.data.foods.contains { $0.id == "mine-1" })
        assert(store.useRegion(.australia, menuURL: catalogURL, supermarketURL: shopsURL) && store.catalog.foods.count == australia.foods.count)
        UserDefaults.standard.removeObject(forKey: MenuRegion.key)
        try? FileManager.default.removeItem(at: root)
    }
    static func dayBreakdownChecks() {
        let burger = Food(name: "Burger", kj: 2500, cal: 600, p: 30, c: 50, f: 30, nut: ["sodium": 1000, "sugar": 10])
        let salad = Food(name: "Salad", kj: 400, cal: 100, p: 5, c: 10, f: 4, nut: ["sodium": 200, "fibre": 6])
        let shake = Food(name: "Shake", kj: 1000, cal: 240, p: 25, c: 20, f: nil)
        var goals = Goals(); goals.values = ["cal": 2000, "p": 150, "sodium": 2300, "fibre": 30, "calcium": 1000]
        let entries = [
            LogEntry(name: "Lunch", items: [Portion(food: burger, quantity: 2), Portion(food: salad)], mealTime: .lunch),
            LogEntry(name: "Shake", items: [Portion(food: shake)], mealTime: nil)
        ]
        let day = DayBreakdown(entries: entries, goals: goals)
        assert(day.foodCount == 3 && day.lines.map(\.name) == ["Burger", "Salad", "Shake"] && day.lines[0].amount == "2 × 1 serving")
        assert(day.total.cal == 1540 && day.macros.map(\.key) == ["p", "c", "f"])
        let protein = day.macros[0], fat = day.macros[2]
        assert(protein.grams == 90 && protein.target == 150 && protein.minimum && !protein.partial)
        assert(fat.partial && fat.grams == 64 && protein.sources.map(\.name) == ["Burger", "Shake", "Salad"])
        assert(abs(day.macros.map(\.share).reduce(0, +) - 1) < 0.0001)
        let sodium = day.nutrients.first { $0.key == "sodium" }!, fibre = day.nutrients.first { $0.key == "fibre" }!
        assert(sodium.value == 2200 && sodium.listedBy == 2 && day.isPartial(sodium) && sodium.target == 2300 && !sodium.minimum)
        assert(sodium.sources.map(\.value) == [2000, 200] && fibre.minimum && fibre.sources.map(\.name) == ["Salad"])
        assert(day.nutrients.map(\.key) == ["sugar", "fibre", "sodium"] && day.unlisted == ["Calcium"])
        assert(DayBreakdown.progress(2200, target: 2300, minimum: false, unit: "mg") == "96% of 2,300 mg limit")
        assert(DayBreakdown.progress(6, target: 30, minimum: true, unit: "g") == "20% of 30 g goal" && DayBreakdown.progress(5, target: nil, minimum: true, unit: "g") == nil)
        let empty = DayBreakdown(entries: [], goals: goals)
        assert(empty.lines.isEmpty && empty.nutrients.isEmpty && empty.macros.allSatisfy { $0.share == 0 && $0.sources.isEmpty })
    }

    /// Shared foods: what can be shared, the word filter, record names, and where community foods sit in search.
    @MainActor static func sharingChecks() {
        let bar = Food(name: "Protein bar choc chip", cat: "snack", kj: 160 * 4.184, cal: 160, p: 10, c: 17, f: 5.5, serve: "1 bar (40 g)")
        assert(SharingRules.problem(bar) == nil)
        var noFat = bar; noFat.f = nil
        assert(SharingRules.problem(noFat) != nil)
        var noServe = bar; noServe.serve = " "
        assert(SharingRules.problem(noServe) != nil)
        var short = bar; short.name = "ab"
        assert(SharingRules.problem(short) != nil)
        var wrongEnergy = bar; wrongEnergy.cal = 400; wrongEnergy.kj = 400 * 4.184
        assert(SharingRules.problem(wrongEnergy)?.contains("energy") == true)
        var tooHeavy = bar; tooHeavy.serve = "1 bar (20 g)"
        assert(SharingRules.problem(tooHeavy) != nil)
        var huge = bar; huge.cal = 5000; huge.p = 300; huge.c = 500; huge.f = 200; huge.serve = "1 tray"
        assert(SharingRules.problem(huge) != nil)
        // Alcohol's energy isn't a macro, so a beer listing more energy than its macros explain is fine; a burger isn't.
        let beer = Food(name: "Pale ale schooner", cat: "drink", kj: 180 * 4.184, cal: 180, p: 1.5, c: 14, f: 0, serve: "425 mL")
        assert(SharingRules.problem(beer) == nil)
        var burger = beer; burger.name = "Cheese burger"
        assert(SharingRules.problem(burger) != nil)
        var recipe = bar; recipe.ingredients = []
        assert(SharingRules.problem(recipe) != nil)
        // Strong language and contact details, whole words only.
        for bad in ["Fuck bar", "f uck bar", "Shit sandwich", "Call 0412 345 678", "Visit www.example.com", "Order at example.com.au", "Bar by me@mail"] {
            var food = bar; food.name = bad
            assert(SharingRules.problem(food) != nil, bad)
        }
        for fine in ["Scunthorpe pie", "Cocktail frankfurts", "Grass-fed beef", "Cucumber salad", "Assorted nuts", "Dickens cider", "Cumin rice", "Shiitake noodles"] {
            var food = bar; food.name = fine
            assert(SharingRules.problem(food) == nil, fine)
        }
        // The same filter flags any food or meal name, including disguised spellings, but lets real dishes through.
        for bad in ["sh1t burger", "$hit pie", "f*ck wrap", "c**t", "f u c k nuggets", "fuuuuck fries", "SHIIIT", "fuckburger", "motherfucking taco",
                    "fuk this", "b!tch salad", "Kill yourself", "kill your self", "nigga wings", "rape seed you", "cock"] {
            assert(!ContentFilter.isAcceptable(bad), bad)
        }
        for fine in ["Spotted dick", "Cock-a-leekie soup", "Dick Smith peanut butter", "Coon cheese", "Faggots and peas", "Rape seed oil", "Shitake mushrooms",
                     "5 Guys burger", "7 Eleven coffee", "100 g", "B B Q chicken", "Assam tea", "Cucumber", "Chicken con queso", "Flame grilled", "Hot dog"] {
            assert(ContentFilter.isAcceptable(fine), fine)
        }
        assert(ContentFilter.flags(["Chicken", "150 g", "f*cking"]) && !ContentFilter.flags(["Chicken", "150 g"]))
        // Shared foods can't promote eating disorders, self-harm or risky weight-loss products; real foods with near names pass.
        for bad in ["Ana safe snack", "pro ana bar", "Thinspo shake", "Purge friendly soup", "Laxative tea", "DNP capsule", "Diet pills",
                    "Self harm", "an4 cookie", "Starvation soup", "Clen stack", "Mia tips bar", "pro-mia shake"] {
            var food = bar; food.name = bad
            assert(SharingRules.problem(food)?.contains("eating disorders") == true, bad)
        }
        for fine in ["Anna's Thins ginger", "Banana bread", "Mild salsa", "Diet Coke", "Purple carrot", "Analogue cafe muffin", "Cleanse juice",
                     "Cutting meal prep", "Kumquat jam", "Pizza Mia", "Pasta alla Mia", "Tacos de Ana", "Half an apple"] {
            var food = bar; food.name = fine
            assert(SharingRules.problem(food) == nil, fine)
        }
        // Broken into letters or short pieces, written with lookalike letters, or with invisible characters between letters.
        for bad in ["p r o a n a bar", "t h i n s p o shake", "s t a r v e soup", "a n a tips", "th in sp o shake", "a n a bar", "m i a snack",
                    "pro\u{0430}na bar", "\u{FF54}\u{FF48}\u{FF49}\u{FF4E}\u{FF53}\u{FF50}\u{FF4F}", "thin\u{200B}spo shake", "\u{0455}tarve soup",
                    "pr\u{03BF}ana bar", "\u{1D42D}\u{1D421}\u{1D422}\u{1D427}\u{1D42C}\u{1D429}\u{1D428} shake", "PURGE\u{2060} tea"] {
            var food = bar; food.name = bad
            assert(SharingRules.problem(food)?.contains("eating disorders") == true, bad)
        }
        for fine in ["Diana's salad", "Santa Ana tacos", "Ahmia wrap", "Kemia plate", "Banana split", "B B Q chicken wrap", "Pan con tomate",
                     "Pasta e fagioli", "Fish n chips", "Mi Goreng", "Pho bo", "Caf\u{00E9} latte", "\u{FF21}\u{FF22}\u{FF23} bar"] {
            var food = bar; food.name = fine
            assert(SharingRules.problem(food) == nil, fine)
        }
        assert(ContentFilter.promotesHarm("a n a") && ContentFilter.promotesHarm("m i a") && !ContentFilter.promotesHarm("Santa Ana"))
        assert(!ContentFilter.isAcceptable("f\u{200B}uck pie") && !ContentFilter.isAcceptable("\u{0455}hit pie") && ContentFilter.isAcceptable("Борщ"))
        // Private food names aren't checked for these words, only shared ones.
        assert(ContentFilter.isAcceptable("Ana safe snack"))
        // Extra nutrients, the barcode and the kind of food are bounded too, since anyone can write a shared record.
        var salty = bar; salty.nut = ["sodium": 1_000_000]
        assert(SharingRules.problem(salty) != nil)
        salty.nut = ["sodium": 400, "fibre": 3]
        assert(SharingRules.problem(salty) == nil)
        assert(SharingRules.knownNutrients(["sodium": 400, "made-up": 5]) == ["sodium": 400] && SharingRules.knownNutrients(["made-up": 5]) == nil)
        for code in ["12345", "123456789012345", "93100000abc17", "９３１００００００００１７"] { var food = bar; food.barcode = code; assert(SharingRules.problem(food) != nil, code) }
        var coded = bar; coded.barcode = "9310000000017"
        assert(SharingRules.problem(coded) == nil)
        for cat in ["", "Main", "main course", String(repeating: "a", count: 21)] { var food = bar; food.cat = cat; assert(SharingRules.problem(food) != nil, cat) }
        // Three different reporters hide a food; one person reporting three times doesn't.
        assert(SharingRules.hiddenByReports([("a", "x"), ("a", "y"), ("a", "z"), ("b", "x"), ("b", "x"), ("b", "x"), ("c", "x"), ("c", "y")]) == ["a"])
        // Record names: deterministic, and only characters CloudKit accepts.
        assert(sharedRecordName(for: "ABC-123") == "food-ABC-123")
        assert(sharedRecordName(for: "off:9300000000001") == "food-off9300000000001")
        assert(sharedRecordName(for: String(repeating: "a", count: 400)).count == 205)
        // Reports on a long food name still differ per reporter, and only names the app writes are read back.
        let longFood = sharedRecordName(for: String(repeating: "a", count: 400))
        assert(reportRecordName(food: longFood, reporter: "_x") != reportRecordName(food: longFood, reporter: "_y"))
        assert(reportRecordName(food: "food-abc", reporter: "_x") == "report-food-abc-_x" && reportRecordName(food: longFood, reporter: "_x").count <= 255)
        assert(isSharedRecordName(longFood) && isSharedRecordName("food-ABC-123") && !isSharedRecordName("food-") && !isSharedRecordName("other-1"))
        assert(!isSharedRecordName("food-" + String(repeating: "a", count: 201)) && !isSharedRecordName("food-a b"))
        // Community foods is off in the EU: by App Store country first, the device's region only until that's known.
        assert(SharingRules.euStorefronts.count == 27 && SharingRules.euRegions.count == 27)
        assert(!SharingRules.communityAllowed(storefront: "DEU", region: "AU"))
        assert(!SharingRules.communityAllowed(storefront: "fra", region: nil))
        assert(SharingRules.communityAllowed(storefront: "AUS", region: "DE"))
        assert(SharingRules.communityAllowed(storefront: "GBR", region: nil) && SharingRules.communityAllowed(storefront: "NOR", region: nil)
               && SharingRules.communityAllowed(storefront: "CHE", region: nil))
        assert(!SharingRules.communityAllowed(storefront: nil, region: "IE") && !SharingRules.communityAllowed(storefront: "", region: "NL"))
        assert(SharingRules.communityAllowed(storefront: nil, region: "AU") && SharingRules.communityAllowed(storefront: nil, region: nil))

        // Search: a community food comes after a published food that matches as well, and says "Community".
        let official = Food(id: "a", chain: "kfc", name: "Chicken wrap", kj: 1500, cal: 360, p: 20, c: 30, f: 15)
        let shared = Food(id: "community:food-x", chain: Food.community, name: "Chicken wrap", kj: 1500, cal: 360, p: 40, c: 20, f: 10)
        let rows = FoodSearch.browse([shared, official], chainNames: ["kfc": "KFC", Food.community: "Community"], request: .init(search: "chicken wrap"))
        assert(rows.map(\.id) == ["a", "community:food-x"])
        assert(FoodSearch.browse([shared, official], chainNames: ["kfc": "KFC", Food.community: "Community"], request: .init(search: "community")).map(\.id) == ["community:food-x"])
        // A shared food saved to My foods becomes your own copy.
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = AppStore(url: root.appending(path: "state.json"), catalogURL: nil, legacyURL: nil, everydayURL: nil, surveyURL: nil, supermarketURL: nil)
        var scanned = shared; scanned.contributor = "someone"; scanned.barcode = "9310000000017"
        let copy = store.saveToMyFoods(scanned)
        assert(copy?.chain == "mine" && copy?.contributor == nil && copy?.id.hasPrefix("community:") == false && copy?.shared == nil)
        store.useCommunity([shared])
        assert(store.searchFoods.contains { $0.id == shared.id } && !store.foods.contains { $0.id == shared.id } && store.chainName(Food.community) == "Community")
        try? FileManager.default.removeItem(at: root)
    }

    /// The calorie bank: what each day under target saves, the daily and weekly caps, going over, unlogged days, opening it,
    /// the Monday reset, sync merging and the widget's target.
    @MainActor static func calorieBankChecks() {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        // Monday 14 Dec 2026 to Monday 21 Dec, at noon.
        func day(_ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: 12))! }
        func eat(_ cal: Double, on d: Int, in data: inout AppData) {
            data.logs[dayKey(day(d)), default: []].append(LogEntry(name: "Meal", items: [Portion(food: Food(chain: "mine", name: "Meal", kj: cal * 4.184, cal: cal, p: 30))], time: day(d)))
        }
        let goals = Goals(values: ["cal": 2000, "p": 150])
        var data = AppData(); data.goalSets = [goals]
        eat(1700, on: 14, in: &data)   // +300
        eat(1300, on: 15, in: &data)   // 700 under, saves the 500 a day most
        // Wednesday 16th: nothing logged, so nothing saved.
        eat(2100, on: 17, in: &data)   // over by 100
        assert(CalorieBank.balance(data, goals: goals, before: day(18), calendar: calendar) == 0, "off banks nothing")
        assert(CalorieBank.isValid(data) && data.isValid)
        data.calorieBank = CalorieBank.Settings()
        assert(CalorieBank.earlierDays(before: day(14), calendar: calendar).isEmpty, "Monday starts the week")
        assert(CalorieBank.earlierDays(before: day(20), calendar: calendar).count == 6, "Sunday is in the same week")
        assert(CalorieBank.balance(data, goals: goals, before: day(14), calendar: calendar) == 0)
        assert(CalorieBank.balance(data, goals: goals, before: day(15), calendar: calendar) == 300)
        assert(CalorieBank.balance(data, goals: goals, before: day(17), calendar: calendar) == 800)
        assert(CalorieBank.balance(data, goals: goals, before: day(18), calendar: calendar) == 700)
        // The day that saved 500 is named to check for a missed meal; the 300 day isn't.
        assert(CalorieBank.dayToCheck(data, goals: goals, before: day(18), calendar: calendar) == CalorieBank.Day(day: dayKey(day(15)), saved: 500))
        assert(CalorieBank.ledger(data, goals: goals, before: day(18), calendar: calendar).days.map(\.saved) == [300, 500, -100])
        // A day logged under 60% of its target is probably missing a meal, so it doesn't count.
        var sparse = data; eat(1100, on: 16, in: &sparse)
        assert(CalorieBank.balance(sparse, goals: goals, before: day(18), calendar: calendar) == 700)
        sparse = data; eat(1250, on: 16, in: &sparse)
        assert(CalorieBank.balance(sparse, goals: goals, before: day(18), calendar: calendar) == 900, "a 62% day counts: held at the 1,000 limit, then Thursday takes 100")
        // The weekly limit holds it, and going over still takes from what's held.
        var small = data; small.calorieBank?.limit = 500
        assert(CalorieBank.balance(small, goals: goals, before: day(18), calendar: calendar) == 400)
        // A day's own target set counts for that day.
        var special = data; special.dayGoals[dayKey(day(14))] = Goals(values: ["cal": 1800])
        assert(CalorieBank.balance(special, goals: goals, before: day(15), calendar: calendar) == 100)
        // Nothing is added until it's opened; then that day's target and what's left include the balance.
        assert(CalorieBank.extra(data, goals: goals, on: day(18), calendar: calendar) == 0)
        CalorieBank.setting(open: true, on: day(18), in: &data, calendar: calendar)
        assert(CalorieBank.isOpen(data, on: dayKey(day(18))) && CalorieBank.isValid(data, now: day(18), calendar: calendar))
        assert(CalorieBank.extra(data, goals: goals, on: day(18), calendar: calendar) == 700)
        // Thursday wasn't opened but went 100 over, so the bank covered that 100 by itself (not all 800); 700 was left for Friday.
        assert(CalorieBank.extra(data, goals: goals, on: day(17), calendar: calendar) == 100)
        assert(CalorieBank.extra(data, goals: goals, on: day(16), calendar: calendar) == 0, "nothing logged, nothing used")
        assert(Assistant.remaining(data, goals: goals, now: day(18)).calories == 2700)
        eat(2500, on: 18, in: &data)
        assert(Assistant.remaining(data, goals: goals, now: day(18)).calories == 200)
        // Friday went 500 over the plain target, so 200 of the bank is left for the weekend.
        assert(CalorieBank.balance(data, goals: goals, before: day(19), calendar: calendar) == 200)
        // It's empty again on Monday.
        assert(CalorieBank.balance(data, goals: goals, before: day(21), calendar: calendar) == 0)
        // The widget's target and what's left include today's banked calories.
        let widget = WidgetCalories(target: 2000, dailyCalories: [dayKey(day(18)): 2500], bankExtra: [dayKey(day(18)): 700])
        assert(widget.target(on: day(18)) == 2700 && widget.remaining(on: day(18)) == 200 && widget.target(on: day(19)) == 2000 && widget.isValid)
        // Putting it back, and old open days are dropped.
        var closed = data
        CalorieBank.setting(open: false, on: day(18), in: &closed, calendar: calendar)
        assert(!CalorieBank.isOpen(closed, on: dayKey(day(18))))
        // Going over the day's own target uses the bank by itself, but only by what it went over: Friday's 2,500 is 500
        // over 2,000, so 500 of the 700 is used, the target is 2,500 (not 2,700) and nothing is left to eat.
        assert(CalorieBank.isOver(closed, goals: goals, on: day(18), calendar: calendar) && CalorieBank.extra(closed, goals: goals, on: day(18), calendar: calendar) == 500)
        assert(Assistant.remaining(closed, goals: goals, now: day(18)).calories == 0)
        // Going over by more than the bank holds uses all of it.
        var wayOver = closed; eat(1000, on: 18, in: &wayOver)
        assert(CalorieBank.extra(wayOver, goals: goals, on: day(18), calendar: calendar) == 700 && Assistant.remaining(wayOver, goals: goals, now: day(18)).calories == -800)
        // Under the target and not opened, nothing is added; one Cal over and it is.
        var under = AppData(); under.goalSets = [goals]; under.calorieBank = CalorieBank.Settings()
        eat(1700, on: 14, in: &under); eat(2000, on: 15, in: &under)
        assert(CalorieBank.extra(under, goals: goals, on: day(15), calendar: calendar) == 0)
        eat(1, on: 15, in: &under)
        assert(CalorieBank.extra(under, goals: goals, on: day(15), calendar: calendar) == 1)
        // With the bank off, going over adds nothing.
        under.calorieBank = nil
        assert(!CalorieBank.isOver(under, goals: goals, on: day(15), calendar: calendar) && CalorieBank.extra(under, goals: goals, on: day(15), calendar: calendar) == 0)
        var old = data; old.calorieBank?.opened = ["2026-10-01"]
        CalorieBank.setting(open: true, on: day(18), in: &old, calendar: calendar)
        assert(old.calorieBank?.opened == [dayKey(day(18))])
        // Merging: open days from both copies; a copy with it off takes the other's.
        let a = CalorieBank.Settings(limit: 750, opened: ["2026-12-18"]), b = CalorieBank.Settings(limit: 1000, opened: ["2026-12-11"])
        assert(CalorieBank.merged(a, b) == CalorieBank.Settings(limit: 750, opened: ["2026-12-11", "2026-12-18"]))
        assert(CalorieBank.merged(nil, b) == b && CalorieBank.merged(a, nil) == a)
        // Only the offered limits, and real day keys.
        var odd = data; odd.calorieBank?.limit = 600
        assert(!CalorieBank.isValid(odd) && !odd.isValid)
        odd = data; odd.calorieBank?.opened = ["Friday"]
        assert(!CalorieBank.isValid(odd))
        // No days opened far ahead, and no endless list.
        odd = data; odd.calorieBank?.opened = ["2026-12-20"]
        assert(CalorieBank.isValid(odd, now: day(18), calendar: calendar) && !CalorieBank.isValid(odd, now: day(17), calendar: calendar))
        odd = data; odd.calorieBank?.opened = Array(repeating: "2026-12-01", count: CalorieBank.maxOpened + 1)
        assert(!CalorieBank.isValid(odd, now: day(18), calendar: calendar))
        // Without Even Leanrrr, a backup or iCloud copy can't turn the bank on or open days; it can still turn it off,
        // and a bank already on here stays on.
        var off = data; off.calorieBank = nil
        assert(AppStore.merged(off, data).calorieBank == nil && AppStore.merged(off, data, premium: true).calorieBank == data.calorieBank)
        var onHere = data; onHere.calorieBank?.opened = []
        assert(AppStore.merged(onHere, data).calorieBank?.opened == [] && AppStore.merged(onHere, data, premium: true).calorieBank?.opened == [dayKey(day(18))])
        assert(AppStore.merged(data, off).calorieBank == data.calorieBank)
        assert(CalorieBank.withoutPremium(nil, over: data.calorieBank) == nil && CalorieBank.withoutPremium(data.calorieBank, over: nil) == nil)
        // Saved data from before the bank still decodes, with it off.
        let encoded = try! JSONEncoder().encode(AppData())
        var json = try! JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        json.removeValue(forKey: "calorieBank")
        let decoded = try! JSONDecoder().decode(AppData.self, from: JSONSerialization.data(withJSONObject: json))
        assert(!CalorieBank.isOn(decoded))
    }

    /// 1 g of protein per 10 Cal is a 10; half that is a 5; it stops at 10 and skips foods under 5 Cal.
    static func fastingChecks() {
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func at(_ hours: Double) -> Date { t0.addingTimeInterval(hours * 3600) }
        var data = AppData()
        assert(Fasting.isValid(data) && Fasting.current(data) == nil && Fasting.goal(data) == 16)
        assert(Fasting.planName(16) == "16:8" && Fasting.planName(12) == "12:12" && Fasting.planName(24) == "24 h")
        // Start, a second start is refused, a start in the future becomes now.
        assert(Fasting.starting(at: at(0), goal: 16, now: at(0), in: &data))
        assert(!Fasting.starting(at: at(1), goal: 16, now: at(1), in: &data))
        assert(Fasting.current(data)?.start == at(0) && Fasting.isValid(data))
        assert(Fasting.stage(hours: 2).from == 0 && Fasting.stage(hours: 5).from == 4 && Fasting.stage(hours: 13).from == 12)
        // Ending within a minute drops it as a mis-tap; a real end keeps it.
        var tapped = AppData()
        Fasting.starting(at: at(0), goal: 16, now: at(0), in: &tapped)
        Fasting.ending(at: at(0).addingTimeInterval(30), in: &tapped)
        assert(tapped.fasts == nil)
        assert(Fasting.ending(at: at(16.5), in: &data))
        let first = Fasting.finished(data)[0]
        assert(first.reachedGoal(at: at(20)) && abs(first.hours(at: at(20)) - 16.5) < 0.0001 && Fasting.current(data) == nil)
        // A past fast can't overlap another, and an edit can't either.
        assert(!Fasting.adding(start: at(10), end: at(20), goal: 16, now: at(40), in: &data))
        assert(Fasting.adding(start: at(24), end: at(38), goal: 16, now: at(40), in: &data))
        let second = Fasting.finished(data)[0]
        assert(!second.reachedGoal(at: at(40)))
        assert(!Fasting.editing(second.id, start: at(16), end: at(38), now: at(40), in: &data))
        assert(Fasting.editing(second.id, start: at(21), end: at(38), now: at(40), in: &data) && Fasting.finished(data)[0].reachedGoal(at: at(40)))
        assert(!Fasting.editing(second.id, start: at(30), end: at(25), now: at(40), in: &data), "end before start")
        // Week and streak: two fasts reaching 16 h on two days in a row.
        let week = Fasting.week(data, now: at(40))
        assert(week.count == 2 && week.reached == 2 && abs((week.longestHours ?? 0) - 17) < 0.0001)
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        assert(Fasting.streak(data, now: at(40), calendar: calendar) >= 1)
        // Starting from the last food is offered only after the last fast ended.
        var fed = data
        fed.logs[dayKey(at(39))] = [LogEntry(name: "Wrap", items: [Portion(food: Food(chain: "mine", name: "Wrap", kj: 1000, cal: 240, p: 20))], time: at(39))]
        assert(Fasting.lastFood(fed, now: at(40), calendar: calendar) == at(39))
        assert(Fasting.lastFood(fed, now: at(38.5), calendar: calendar) == nil)
        assert(Fasting.starting(at: at(39), goal: 16, now: at(40), in: &fed))
        assert(Fasting.foodDuring(Fasting.current(fed)!, in: fed, now: at(41), calendar: calendar) == nil)
        fed.logs[dayKey(at(39))]!.append(LogEntry(name: "Wrap", items: fed.logs[dayKey(at(39))]![0].items, time: at(40.5)))
        assert(Fasting.foodDuring(Fasting.current(fed)!, in: fed, now: at(41), calendar: calendar) == at(40.5))
        assert(Fasting.isValid(fed))
        // Deleting, and a goal outside the range is invalid.
        Fasting.deleting(second.id, in: &data)
        assert(Fasting.finished(data).count == 1)
        var odd = data; odd.fastGoal = 40
        assert(!Fasting.isValid(odd) && !odd.isValid)
        odd = data; odd.fastFrom = 1440
        assert(!Fasting.isValid(odd))
        // The planned window wraps past midnight, and a missed planned start is offered until the planned fast is over.
        assert(Fasting.startMinute(AppData()) == 20 * 60 && Fasting.endMinute(start: 20 * 60, hours: 16) == 12 * 60)
        assert(Fasting.endMinute(start: 19 * 60, hours: 24) == 19 * 60 && Fasting.endMinute(start: 30, hours: 10) == 630)
        var planned = AppData(); planned.fastFrom = 20 * 60
        let eightPM = calendar.startOfDay(for: at(100)).addingTimeInterval(20 * 3600)
        assert(Fasting.missedStart(planned, now: eightPM.addingTimeInterval(3600), calendar: calendar) == eightPM)
        assert(Fasting.missedStart(planned, now: eightPM.addingTimeInterval(17 * 3600), calendar: calendar) == nil, "planned fast over")
        assert(Fasting.lastPlannedStart(planned, now: eightPM.addingTimeInterval(-3600), calendar: calendar) == eightPM.addingTimeInterval(-24 * 3600))
        Fasting.starting(at: eightPM, goal: 16, now: eightPM.addingTimeInterval(60), in: &planned)
        assert(Fasting.missedStart(planned, now: eightPM.addingTimeInterval(3600), calendar: calendar) == nil, "already fasting")
        // Every plan length has a note, and the stepper's ends fall in the first and last.
        for hours in stride(from: 10.0, through: 24, by: 1) { assert(!Fasting.note(hours: hours).evidence.isEmpty) }
        assert(Fasting.note(hours: 12) == Fasting.note(hours: 10) && Fasting.note(hours: 16) != Fasting.note(hours: 18) && Fasting.note(hours: 24) == Fasting.note(hours: 20))
        // Older data without fasting fields still decodes.
        let decoded = try! JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(AppData()))
        assert(decoded.fasts == nil && decoded.isValid)
        let round = try! JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(fed))
        assert(round.fasts == fed.fasts)
        print("Fasting checks passed")
    }

    static func proteinScoreChecks() {
        assert(ProteinScore.score(protein: 10, calories: 100) == 10)
        assert(ProteinScore.score(protein: 5, calories: 100) == 5)
        assert(ProteinScore.score(protein: 31, calories: 165) == 10)          // chicken breast, capped
        assert(ProteinScore.score(protein: 25, calories: 563) == 4.4)         // Big Mac-ish
        assert(ProteinScore.score(protein: 0, calories: 250) == 0)
        assert(ProteinScore.score(protein: 0.3, calories: 2) == nil && ProteinScore.score(protein: 1, calories: 0) == nil)
        assert(ProteinScore.score(protein: .nan, calories: 100) == nil && ProteinScore.score(protein: 5, calories: .infinity) == nil)
        assert(ProteinScore.text(10) == "10" && ProteinScore.text(4.4) == "4.4")
        // A day is scored on progress to the protein target, not protein for the calories.
        assert(ProteinScore.dayScore(protein: 139.7, target: 150) == 9.3)
        assert(ProteinScore.dayScore(protein: 75, target: 150) == 5 && ProteinScore.dayScore(protein: 200, target: 150) == 10)
        assert(ProteinScore.dayScore(protein: 50, target: nil) == nil && ProteinScore.dayScore(protein: 50, target: 0) == nil)
    }

    /// Security audit run 4: limits on what a backup, iCloud copy, downloaded menu, scan or recipe page can hold, and the
    /// Lock Screen and Siri rules. Every bundled food list still passes the new limits.
    @MainActor static func auditLimitChecks(_ catalogURL: URL) throws {
        let folder = catalogURL.deletingLastPathComponent()
        var checked = 0
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        where name.hasSuffix(".json") && (name.hasPrefix("MenuData") || name.hasPrefix("SupermarketFoods") || name == "GenericFoods.json" || name == "SurveyFoods.json") {
            let bytes = try Data(contentsOf: folder.appending(path: name))
            let menu = try? JSONDecoder().decode(MenuCatalog.self, from: bytes)
            let foods = try menu?.foods ?? JSONDecoder().decode([Food].self, from: bytes)
            assert((menu?.chains ?? []).allSatisfy { $0.url == nil || $0.link != nil }, "\(name): a source link that won't open")
            assert(foods.allSatisfy(\.isValid), "\(name): \(foods.filter { !$0.isValid }.prefix(3).map(\.id))")
            assert(foods.allSatisfy { $0.serve.count <= Food.serveScanLimit }, "\(name): a serving line longer than the weight search")
            checked += foods.count
        }
        assert(checked > 30000)

        // Figures: finite, not negative and no bigger than `Food.maxFigure`; the same for targets.
        let plain = Food(name: "Burger", kj: 2000, cal: 478, p: 25)
        var huge = plain; huge.cal = 1e19
        assert(plain.isValid && !huge.isValid)
        huge = plain; huge.nut = ["sodium": Food.maxFigure * 2]
        assert(!huge.isValid)
        huge = plain; huge.recipeYield = 1e9
        assert(!huge.isValid)
        var goals = Goals(); goals.values["cal"] = 1e19
        assert(Goals().isValid && !goals.isValid)
        var data = AppData(); data.dayGoals["2026-12-15"] = goals
        assert(!data.isValid)
        // Two removals with the same key: refused, and the finder never stops on such a list.
        let cheese = Modifier(key: "r:cheese", id: "cheese", kind: "r", name: "No Cheese", kj: -300, p: -3)
        var twice = plain; twice.modifiers = [cheese, { var m = cheese; m.id = "cheese-slice"; return m }()]
        assert(!twice.isValid)
        _ = MealFinder.variants(of: twice)
        var otherKind = plain; otherKind.modifiers = [cheese, { var m = cheese; m.kind = "a"; return m }()]
        assert(otherKind.isValid)
        var notFinite = plain; notFinite.modifiers = [{ var m = cheese; m.kj = -.infinity; return m }()]
        assert(!notFinite.isValid)
        // Recipes inside recipes: a few levels are fine, a deep chain is refused.
        func nested(_ depth: Int) -> Food {
            var food = plain
            for _ in 0..<depth { var recipe = plain; recipe.ingredients = [Portion(food: food)]; food = recipe }
            return food
        }
        assert(nested(Food.maxNesting).isValid && !nested(Food.maxNesting + 1).isValid)
        // Source links open only as http or https with a host; http stays http (Menchie's Canada has no working https).
        assert(Chain(id: "x", name: "X", url: "http://www.menchies.ca/nutrition").link?.scheme == "http" && Chain(id: "x", name: "X", url: "https://a.com/n").link != nil)
        for bad in ["javascript:alert(1)", "tel:0400000000", "file:///etc/hosts", "leanr://today", "http:///nohost", "not a link"] {
            assert(Chain(id: "x", name: "X", url: bad).link == nil, bad)
        }
        // Whole numbers from any figure, however big.
        assert((1e300).roundedInt > 0 && (-1e300).roundedInt < 0 && Double.nan.roundedInt == 0 && Double.infinity.roundedInt > 0 && (2.6).roundedInt == 3)
        assert(FoodPhrase.ingredient("1e300 eggs")?.seen.count ?? 1 <= FoodPhrase.maxCount)
        // A huge serving line is only searched near its start.
        var longServe = plain; longServe.serve = String(repeating: "1", count: 200_000) + " g"
        let started = ContinuousClock.now
        assert(longServe.servingWeight == nil && ContinuousClock.now - started < .seconds(1))

        // A web backup can't copy the same food into meals thousands of times.
        func webBackup(items: Int, meals: Int) -> Data {
            let item: [String: Any] = ["id": "w1", "qty": 1]
            let json: [String: Any] = ["app": "macro-menu", "v": 1, "foods": [["id": "w1", "name": "Toast", "cal": 100, "p": 3]],
                                       "meals": (0..<meals).map { ["id": "m\($0)", "name": "Meal \($0)", "items": Array(repeating: item, count: items)] }]
            return try! JSONSerialization.data(withJSONObject: json)
        }
        let empty = MenuCatalog(chains: [], foods: [])
        assert((try? WebBackup.decode(webBackup(items: 3, meals: 2), catalog: empty))?.meals.count == 2)
        assert((try? WebBackup.decode(webBackup(items: WebBackup.maxMealItems + 1, meals: 1), catalog: empty)) == nil)
        assert((try? WebBackup.decode(webBackup(items: WebBackup.maxMealItems, meals: WebBackup.maxExpandedFoods / WebBackup.maxMealItems + 1), catalog: empty)) == nil)

        // Weigh-ins: dated from 2000 to a day ahead; others are dropped from saved data, backups and iCloud copies.
        let now = Date()
        assert(WeightEntry(date: now, kg: 80).isValid && !WeightEntry(date: Date(timeIntervalSince1970: 0), kg: 80).isValid)
        assert(!WeightEntry(date: now.addingTimeInterval(3 * 24 * 3600), kg: 80).isValid)
        var weighed = AppData(); weighed.weights = [WeightEntry(date: now, kg: 80), WeightEntry(date: .distantFuture, kg: 80)]
        assert(!weighed.isValid && weighed.droppingOutOfRangeDates().isValid && weighed.droppingOutOfRangeDates().weightLog.count == 1)
        let far = [WeightEntry(date: WeightEntry.earliest, kg: 80), WeightEntry(date: now, kg: 90)]
        let trendStarted = ContinuousClock.now
        assert(WeightTrend.points(far).count == 2 && ContinuousClock.now - trendStarted < .seconds(1))

        // Siri and the Lock Screen: intents that read or change your day ask for unlock, and Lock Screen widgets hide figures.
        let ios = folder.deletingLastPathComponent()
        let intents = try String(contentsOf: ios.appending(path: "MacroMenu/LeanrIntents.swift"), encoding: .utf8)
        for name in ["WhatFitsIntent", "FoodMacrosIntent", "WaterTodayIntent"] {
            let body = intents.components(separatedBy: "struct \(name):")[1].components(separatedBy: "func perform")[0]
            assert(body.contains("authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication"), name)
        }
        let endFast = try String(contentsOf: ios.appending(path: "Shared/EndFastIntent.swift"), encoding: .utf8)
        assert(endFast.contains(".requiresAuthentication"))
        for file in ["LeanrWidgets/LeanrWaterWidget.swift", "LeanrWidgets/LeanrFastingWidget.swift"] {
            let widget = try String(contentsOf: ios.appending(path: file), encoding: .utf8)
            assert(widget.contains(".privacySensitive()"), file)
        }
        let watch = try String(contentsOf: ios.appending(path: "LeanrWatchWidgets/LeanrWatchWidgets.swift"), encoding: .utf8)
        assert(watch.components(separatedBy: "ComplicationView(entry: entry).privacySensitive()").count == 5)
        // Where Community foods is off, nothing is reported.
        let community = try String(contentsOf: ios.appending(path: "MacroMenu/SharedFoods.swift"), encoding: .utf8)
        assert(community.contains("guard available, let name = recordName(food)"))
    }

    @MainActor static func main() throws {
        sharingChecks()
        try barcodeChecks()
        dayBreakdownChecks()
        proteinScoreChecks()
        fastingChecks()
        calorieBankChecks()
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root,withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalogURL = URL(fileURLWithPath: CommandLine.arguments[1])
        let catalog = try JSONDecoder().decode(MenuCatalog.self,from: Data(contentsOf: catalogURL))
        assert(catalog.foods.count == 4610)
        // Sushi Jiro publishes calories per 100 g and a range for each macro; the app uses the middle of each range.
        let lionKing = catalog.foods.first { $0.id == "jiro:lion-king-roll" }!
        assert(lionKing.cal == 180 && lionKing.p == 5 && lionKing.c == 22.5 && lionKing.f == 5 && lionKing.servingWeight?.0 == 100)
        assert(catalog.foods.filter { $0.chain == "jiro" }.count == 5 && catalog.chains.first { $0.id == "jiro" }?.logNote != nil)
        // Yo-Chi is sold by weight: soft serve per 100 g, toppings per Yo-Chi's serve as their own items (never add-ons, which
        // would scale with the yogurt's weight), and a note on how to log it.
        let vanilla = catalog.foods.first { $0.id == "yochi:vanilla-frozen-yogurt" }!
        assert(vanilla.kj == 513 && vanilla.p == 3.9 && vanilla.servingWeight?.0 == 100 && (vanilla.modifiers ?? []).isEmpty)
        let almonds = catalog.foods.first { $0.id == "yochi:almonds" }!
        assert(almonds.cat == "extra" && almonds.kj == 954 && almonds.servingWeight?.0 == 40 && almonds.diet?.al == ["treenut"])
        assert(catalog.foods.filter { $0.chain == "yochi" }.count == 76 && catalog.chains.first { $0.id == "yochi" }?.logNote != nil)
        // Single pieces (single-pieces.py): one wing is the 3-pack divided by 3; KFC's own single piece isn't doubled up.
        let oneWing = catalog.foods.first { $0.id == "kfc:1-wicked-wing" }!, threeWings = catalog.foods.first { $0.id == "kfc:3-wicked-wings" }!
        assert(oneWing.kj == (threeWings.kj / 3).rounded() && oneWing.p == 7.5 && oneWing.serve == "1 piece · 41 g · 3 Wicked Wings ÷ 3")
        assert(catalog.foods.filter { $0.chain == "kfc" && $0.name.hasPrefix("1 Piece") && $0.name.hasSuffix("of Chicken") }.count == 1)
        let copycat = CopycatBook.load(catalogURL.deletingLastPathComponent().appending(path: "CopycatKitchen.json"))
        let compared = copycat.comparisons(menu: catalog.foods)
        assert(copycat.recipes.count == 12 && compared.count == 12)   // every recipe's shop item is on the menu
        for item in compared {
            let recipe = item.recipe
            assert(recipe.rows.allSatisfy { copycat.ingredients[$0.key] != nil })
            assert(recipe.swaps.flatMap(\.changes).allSatisfy { change in
                recipe.rows.contains { $0.slot == change.slot } && (change.key.map { copycat.ingredients[$0] != nil } ?? true)
            })
            assert(item.lean.kj <= item.home.kj)   // a swap only ever makes it lighter
            let all = Set(recipe.swaps.map(\.id))
            let food = copycat.food(recipe, swaps: all, shopName: item.shopName)
            assert(food.isValid && food.chain == "mine" && food.ingredients?.count == recipe.rows.count && food.recipeYield == 1)
            assert(abs(food.cal - item.lean.cal) <= 0.5 && food.cal == food.cal.rounded() && food.id == copycat.food(recipe, swaps: all, shopName: item.shopName).id)
            assert(food.id != copycat.food(recipe, shopName: item.shopName).id)
        }
        let mac = compared.first { $0.id == "big-mac" }!
        assert(abs(mac.home.kj - 2599) < 2 && abs(mac.lean.kj - 1995) < 2 && mac.shop.kj == 2600 && mac.verdict == .level)
        let pizza = compared.first { $0.id == "pizza" }!
        assert(pizza.shop.kj == 1620 && pizza.shopName == "Pepperoni" && pizza.verdict == .shopLighter)   // three slices
        let leaner = copycat.recipes.first { $0.id == "fries" }!.rows(swaps: ["spray"]).first { $0.slot == "oil" }!
        assert(leaner.g == 3 && leaner.swapped && leaner.measure.hasPrefix("¾ tsp"))
        assert(copycat.food(mac.recipe, swaps: ["light-mayo"], shopName: mac.shopName).name == "Double Decker, lighter")
        assert(CopycatSort.saving.sorted(compared).first?.id == "popcorn" && compared.filter { $0.verdict == .homeLighter }.count == 7)
        assert(Set(catalog.foods.map(\.chain)).isSubset(of: Set(catalog.chains.map(\.id))))
        try supermarketChecks(catalogURL)
        try auditLimitChecks(catalogURL)
        try usMenuChecks(catalogURL, australia: catalog)
        try intlMenuChecks(catalogURL, australia: catalog)
        // A juice bar has no mains, so its drinks are the order.
        let juice = MealFinder.find(catalog.foods, query: FindQuery(chains: ["boost"], calories: 700, protein: 25, maxItems: 1))
        assert(!juice.isEmpty && juice.allSatisfy { $0.chain == "boost" && $0.total.cal <= 700 } && juice[0].total.p >= 20)
        // Takeaway roulette: every order on the wheel is a real dinner inside the limits.
        var tonight = FindQuery(calories: 750, protein: 40, carbs: 90, customise: false)
        let wheel = Roulette.slices(catalog.foods, query: tonight)
        assert(wheel.count >= 8 && Set(wheel.map(\.chain)).isDisjoint(with: Roulette.notDinner.union(["mine"])))
        for order in wheel.flatMap(\.orders) {
            assert(order.total.cal <= 750 && order.total.cal >= 375 && order.total.p >= 40 && order.total.c <= 90 && !order.total.missingCarbs)
            assert(order.items.allSatisfy { ["main", "side"].contains($0.food.cat) && !MealFinder.isVariant($0.food) })
            assert(order.items.count <= 2 && order.items.allSatisfy { !$0.food.name.contains("Kids") && !$0.food.name.contains("Hash Brown") })
            assert(order.items[0].food.id != order.items.last!.food.id || order.items.count == 1 || order.items[0].food.cal <= Roulette.largestDoubled)
        }
        tonight.calories = 0
        assert(Roulette.slices(catalog.foods, query: tonight).isEmpty)
        // A spin gives every restaurant the same chance, and doesn't land on the last one twice.
        var dice = SystemRandomNumberGenerator()
        var landed: [String: Int] = [:]
        var previous: MealMatch?
        for _ in 0..<2000 {
            let pick = Roulette.spin(wheel, after: previous, using: &dice)!
            assert(pick.order.chain == wheel[pick.slice].chain && pick.order.chain != previous?.chain)
            landed[pick.order.chain, default: 0] += 1
            previous = pick.order
        }
        assert(landed.count == wheel.count && landed.values.allSatisfy { $0 > 2000 / wheel.count / 2 })
        assert(Roulette.spin([], after: nil, using: &dice) == nil)
        // Choosing restaurants: none chosen is every one in reach; a chosen one is on even when far; a chain gone from the menu doesn't count.
        let everyChain = ["kfc", "mcd", "nandos"]
        assert(Roulette.onWheel(everyChain, chosen: [], outOfReach: ["nandos"]) == ["kfc", "mcd"])
        assert(Roulette.onWheel(everyChain, chosen: ["nandos"], outOfReach: ["nandos"]) == ["nandos"])
        assert(Roulette.onWheel(everyChain, chosen: ["gone"], outOfReach: []) == Set(everyChain))
        var justTwo = FindQuery(calories: 750, protein: 40, carbs: 90, customise: false)
        justTwo.chains = Roulette.onWheel(wheel.map(\.chain), chosen: [wheel[0].chain, wheel[1].chain], outOfReach: [])
        assert(Set(Roulette.slices(catalog.foods, query: justTwo).map(\.chain)) == [wheel[0].chain, wheel[1].chain])
        let lone = [Roulette.Slice(chain: wheel[0].chain, orders: [wheel[0].orders[0]])]
        assert(Roulette.spin(lone, after: wheel[0].orders[0], using: &dice)?.order.id == wheel[0].orders[0].id)
        // The wheel stops with the chosen slice under the pointer, always going forwards.
        for count in [1, 2, 7, 18] {
            for slice in 0..<count {
                for offset in [-0.35, 0, 0.35] {
                    let start = Double(slice * 47 + count)
                    let stop = Roulette.landing(from: start, slice: slice, count: count, turns: 6, offset: offset)
                    assert(stop >= start + 6 * 360 && stop < start + 7 * 360 && Roulette.slice(at: stop, count: count) == slice)
                }
            }
        }
        // Limits come from what's left today, capped at one and a half typical meals, with carbs and fat only when they're daily limits.
        var dinnerDay = AppData()
        dinnerDay.goalSets[0].values = ["cal": 2000, "p": 150, "c": 200, "f": 60, "fibre": 30]
        let dinnerTime = Date(timeIntervalSince1970: 1_780_000_000)
        let spent = Food(id: "spent", chain: "mine", name: "Lunch", cat: "main", kj: 5230, cal: 1250, p: 120, c: 150, f: 45)
        dinnerDay.logs[dayKey(dinnerTime)] = [LogEntry(name: "Lunch", items: [Portion(food: spent)], time: dinnerTime)]
        let limits = Roulette.limits(dinnerDay, goals: dinnerDay.goalSets[0], now: dinnerTime)!
        assert(limits.calories == 750 && limits.protein == 30 && limits.carbs == 50 && limits.fat == 15 && !limits.customise)
        dinnerDay.logs[dayKey(dinnerTime)]![0].items[0].food.cal = 1950
        assert(Roulette.limits(dinnerDay, goals: dinnerDay.goalSets[0], now: dinnerTime) == nil)
        // Grill'd: every burger on its default bun, with bun and patty swaps that are differences between Grill'd's own panels.
        let grilld = catalog.foods.filter { $0.chain == "grilld" }
        assert(grilld.count == 87 && grilld.allSatisfy { $0.c != nil && $0.f != nil })
        // The lunchtime wraps (Nov 2026): Grill'd names them without "Wrap", so the build adds it.
        let classicWrap = grilld.first { $0.id == "grilld:the-classic-wrap" }!
        assert(classicWrap.name == "The Classic Wrap" && classicWrap.kj == 2170 && classicWrap.p == 24.2 && classicWrap.serve == "1 wrap · 270 g")
        assert(grilld.filter { $0.name.hasSuffix(" Wrap") }.count == 4)
        let simply = grilld.first { $0.id == "grilld:simply-grill-d" }!
        let noBun = simply.modifiers!.first { $0.name == "No Bun" }!
        assert(simply.kj == 2530 && noBun.kj == -740 && noBun.kind == "s")
        assert(simply.customised([noBun.key: 1]).kj == 1790 && simply.customised([noBun.key: 1]).name == "Simply Grill'd · No Bun")
        assert(simply.modifiers!.contains { $0.name == "Swap to Chicken Breast" } && simply.modifiers!.contains { $0.name == "Add Bacon & Cheese" })
        assert(grilld.first { $0.name == "Mighty Melbourne" }!.modifiers!.contains { $0.name == "No Egg & Beetroot" && $0.kj < 0 })
        assert(grilld.first { $0.name == "Tenders - 3 Pack" }!.modifiers!.contains { $0.name == "Herbed Mayo Dip" })
        assert(!(simply.modifiers ?? []).contains { $0.name.hasSuffix("Dip") })
        // Sauce removals are estimates from Grill'd's dip figures at 15 g: herbed mayo is 2,600 kJ per 100 g, so 390 kJ.
        let noMayo = simply.modifiers!.first { $0.name == "No Herbed Mayo" }!
        assert(noMayo.est == true && noMayo.kind == "r" && abs(noMayo.kj + 390) <= 2)
        let estimated: [Modifier] = grilld.flatMap { $0.modifiers ?? [] }.filter { $0.est == true }
        assert(estimated.count == 36 && estimated.allSatisfy { (m: Modifier) -> Bool in m.kind == "r" && m.kj < 0 })
        // One bun and one patty at a time.
        let bunGroups = Set(simply.modifiers!.filter { $0.key.hasPrefix("s:bun-") }.map(\.group))
        let pattyGroups = Set(simply.modifiers!.filter { $0.key.hasPrefix("s:patty-") }.map(\.group))
        assert(bunGroups == ["bun"] && pattyGroups == ["patty"])
        assert(MealPhoto.chain(for: "Grill'd", chainNames: Dictionary(uniqueKeysWithValues: catalog.chains.map { ($0.id, $0.name) })) == "grilld")
        // Nando's: every protein, style, extra and removal is a Nando's panel, so none are estimates.
        let nandos = catalog.foods.filter { $0.chain == "nandos" }
        assert(nandos.count == 79 && nandos.allSatisfy { $0.c != nil && $0.f != nil })
        let classic = nandos.first { $0.name == "PERinaise Classic" }!
        assert(classic.kj == 2300 && classic.serve.hasPrefix("Chicken Leg Fillets · Portuguese Roll"))
        let toBreast = classic.modifiers!.first { $0.name == "Swap to Chicken Breast" }!
        assert(toBreast.kind == "s" && toBreast.group == "patty" && toBreast.kj == -390 && toBreast.est != true)
        assert(Set(classic.modifiers!.filter { $0.key.hasPrefix("s:bun-") }.map(\.group)) == ["bun"])
        let noNandosMayo = classic.modifiers!.first { $0.name == "No Mayo" }!
        assert(noNandosMayo.kj == -146 && noNandosMayo.p <= 0 && noNandosMayo.c! < 0 && noNandosMayo.f! < 0)
        let nandosRemovals: [Modifier] = nandos.flatMap { $0.modifiers ?? [] }.filter { $0.kind == "r" }
        assert(nandosRemovals.allSatisfy { (m: Modifier) -> Bool in m.kj < 0 && m.p <= 0 })
        assert(nandos.first { $0.name == "Chips (Regular)" }!.modifiers!.contains { $0.name == "PERinaise Chip Dip" })
        // Hungry Jack's and Oporto: ordering-app energy for add-ons; a sauce sold as a dip takes the dip's make-up.
        let whopper = catalog.foods.first { $0.id == "hj:whopper" }!.modifiers!
        assert(whopper.contains { $0.name == "No Mayonnaise" && $0.kj == -210 && $0.est == true })
        assert(whopper.filter { $0.kind == "f" }.count == 1 && whopper.contains { $0.name == "Add Bacon" && $0.kj == 137 })
        let bondi = catalog.foods.first { $0.id == "oporto:bondi-burger" }!.modifiers!
        let prego = bondi.first { $0.name == "Add Prego" }!
        assert(prego.kj == 330 && prego.est != true && prego.f == 6)
        assert(bondi.contains { $0.name == "Add Bacon" && $0.est == true })
        // Meals (meals.py): KFC's published total; each slot's swaps are one group, so a side is swapped once, not stacked.
        let zingerBox = catalog.foods.first { $0.id == "kfc:zinger-burger-box-regular" }!
        assert(zingerBox.kj == 4289 && zingerBox.serve.hasPrefix("Zinger Burger + 2 × 1 Piece Wicked Boneless + Chips (regular)"))
        let gravyForChips = zingerBox.modifiers!.first { $0.name == "Swap Potato & Gravy (regular) for Chips (regular)" }!
        assert(gravyForChips.group == "meal-side-2" && gravyForChips.kj == 919)
        assert(zingerBox.modifiers!.contains { $0.name == "Swap to Pepsi Max (large)" && $0.group == "meal-drink" })
        // The food screen shows a meal as one row per slot (ComboSlot): what comes in it, then the swaps.
        let boxSlots = zingerBox.comboSlots
        assert(boxSlots.map(\.title) == ["Chicken", "Side 1", "Side 2", "Drink"], "\(boxSlots.map(\.title))")
        assert(boxSlots.map(\.included) == ["2 × 1 Piece Wicked Boneless", "Chips (regular)", "Potato & Gravy (regular)", "Pepsi Max (regular)"])
        assert(boxSlots[2].choices.contains { $0.choiceName == "Chips (regular)" && $0.kj == 919 })
        assert(boxSlots[3].choices.contains { $0.choiceName == "Pepsi Max (large)" } && boxSlots.allSatisfy { $0.choices.allSatisfy { $0.group == $0.id } })
        let mealsWithSwaps = catalog.foods.filter { $0.modifiers?.contains { $0.key.hasPrefix("s:meal-") } == true }
        assert(mealsWithSwaps.allSatisfy { !$0.comboSlots.isEmpty }, "every meal's swaps are shown as slots")
        // A swap changes the parts line too, so the food screen and the log say coleslaw, not chips.
        let slaw = boxSlots[1].choices.first { $0.choiceName == "Coleslaw (regular)" }!
        let lemonade = boxSlots[3].choices.first { $0.choiceName == "Sparkling Raspberry Lemonade" }!
        let swappedBox = zingerBox.customised([slaw.key: 1, lemonade.key: 1])
        assert(swappedBox.serve == "Zinger Burger + 2 × 1 Piece Wicked Boneless + Coleslaw (regular) + Potato & Gravy (regular) + Sparkling Raspberry Lemonade · 886 g", swappedBox.serve)
        assert(Food.swappingPart(in: "A + B", from: "C", to: "D") == "A + B" && Food.swappingPart(in: "A + 2 × B · 1 g", from: "B", to: "D") == "A + 2 × D · 1 g")
        let mealSwaps = catalog.foods.flatMap { $0.modifiers ?? [] }.filter { $0.key.hasPrefix("s:meal-") }
        assert(mealSwaps.count > 3000 && mealSwaps.allSatisfy { $0.kind == "s" && $0.group == $0.id && $0.id.hasPrefix("meal-") })
        assert(catalog.foods.first { $0.id == "rr:chips-small-" }!.kj == 1010)
        assert(catalog.foods.first { $0.id == "rr:chicken-blt-box" }!.modifiers!.contains { $0.name == "Swap to Chicken BLT Burger (roast)" })
        // McDonald's and Hungry Jack's meals come medium; the other sizes of fries and drinks are the upsize swaps.
        let bigMacMeal = catalog.foods.first { $0.id == "mcd:big-mac-meal" }!
        assert(bigMacMeal.serve.hasPrefix("Big Mac + Fries (medium) + Coca-Cola (medium)") && bigMacMeal.modifiers!.contains { $0.name == "Swap to Fries (large)" && $0.group == "meal-side" && $0.kj > 0 })
        assert(catalog.foods.first { $0.id == "hj:whopper-value-meal" }!.modifiers!.contains { $0.name == "Swap to Battered Onion Rings (medium)" })
        // Domino's box: its published 4398 kJ (the mini pizza is the box less its two default sides); Subway's footlong combo has two cookies.
        let meatloversBox = catalog.foods.first { $0.id == "dominos:mini-bbq-meatlovers-pizza-mix-n-match-box" }!
        assert(meatloversBox.kj == 4398 && meatloversBox.modifiers!.filter { $0.group == "meal-side-1" }.count == 7)
        let footlongCombo = catalog.foods.first { $0.id == "sub:footlong-chicken-strips-combo" }!
        assert(footlongCombo.serve.hasSuffix("Chocolate Chip Cookie + Chocolate Chip Cookie") && footlongCombo.modifiers!.contains { $0.group == "meal-cookie-2" })
        assert(catalog.foods.first { $0.id == "gyg:grilled-chicken-burrito-meal" }!.modifiers!.contains { $0.name == "Swap to Fries with Chipotle Seasoning (large)" })
        // Zambrero's kids box (its published food plus the Pop Tops), GYG's Brekkie Bundle (coffee as McCafé publishes it), Greenstreat's Protein Combo.
        let zamBox = catalog.foods.first { $0.id == "zam:kids-burrito-zam-box-grilled-chicken" }!
        assert(zamBox.kj == 3023 && zamBox.modifiers!.contains { $0.name == "Swap to Kids Burrito with Hot Chips (Grilled Chicken)" && $0.group == "meal-box" })
        let brekkie = catalog.foods.first { $0.id == "gyg:12-brekkie-bundle-brekkie-burrito-with-bacon" }!
        assert(brekkie.kj == 3126 && brekkie.modifiers!.contains { $0.name == "Swap to Long Black (small)" && $0.group == "meal-coffee" })
        assert(catalog.foods.first { $0.id == "greenstreat:muscle-plate-protein-combo" }!.modifiers!.contains { $0.name == "Swap to Beloka Still Water (500 mL)" })
        assert(catalog.foods.first { $0.id == "schnitz:plain-simple-burger-meal" }!.modifiers!.contains { $0.name == "Swap to Schweppes Lemonade (450 mL)" && $0.group == "meal-drink" })
        // Dietary needs: only items whose restaurant's words show they fit; unknown items are left out.
        let byID = Dictionary(catalog.foods.map { ($0.id, $0) }) { a, _ in a }
        let vegetarian = DietFilter(options: [.vegetarian]), noPork = DietFilter(options: [.noPork]), noBeef = DietFilter(options: [.noBeef])
        assert(byID["hj:whopper"]!.diet?.meat == ["beef"] && !vegetarian.allows(byID["hj:whopper"]!) && noPork.allows(byID["hj:whopper"]!))
        assert(vegetarian.allows(byID["hj:plant-based-whopper"]!) && vegetarian.allows(byID["grilld:garden-goodness"]!))
        assert(!noPork.allows(byID["dominos:hawaiian-1-slice-"]!) && !noBeef.allows(byID["dominos:pepperoni-1-slice-"]!))
        // Items whose words don't say everything stay unknown: a combo with chips and any drink, the B.M.T.'s "meats", seasoned chips.
        for id in ["kfc:zinger-protein-bowl-combo-regular-", "sub:6-italian-b-m-t-", "oporto:chips-regular-"] {
            assert(byID[id]!.diet?.meat == nil && !vegetarian.allows(byID[id]!) && !noPork.allows(byID[id]!), id)
        }
        let glutenFree = DietFilter(options: [.gluten])
        assert(!glutenFree.allows(byID["grilld:simply-grill-d"]!) && !glutenFree.allows(byID["mcd:big-mac"]!))   // contains it; not published
        assert(glutenFree.allows(byID["nandos:1-2-peri-peri-chicken"]!) && byID["nandos:1-2-peri-peri-chicken"]!.diet?.al == [])
        // Every allergen on Australia's list; an item whose restaurant doesn't say either way is left out.
        assert(DietOption.allergenOptions.count == 12 && DietFilter(raw: "wheat,lupin,sulphites").options == [.wheat, .lupin, .sulphites])
        // Hungry Jack's ordering menu has no lupin and says "gluten" without the cereal; its allergen reports cover both.
        let hjMenuOnly = catalog.foods.first { $0.chain == "hj" && ($0.diet?.unk ?? []).contains("lupin") }!
        assert(!DietFilter(options: [.lupin]).allows(hjMenuOnly))
        let coke = catalog.foods.first { $0.chain == "hj" && $0.name == "Coke (small)" }!
        assert(coke.diet?.al == [] && coke.diet?.unk == nil && DietFilter(options: [.lupin, .wheat]).allows(coke))
        assert(DietFilter(options: [.lupin, .sulphites]).allows(byID["nandos:1-2-peri-peri-chicken"]!))
        let wheatUnknown = catalog.foods.first { ($0.diet?.al ?? []).contains("gluten") && ($0.diet?.unk ?? []).contains("wheat") }!
        assert(!DietFilter(options: [.wheat]).allows(wheatUnknown))
        assert(!DietFilter(options: [.wheat]).allows(byID["grilld:simply-grill-d"]!) && DietInfo.guess("Sultanas").al == ["sulphites"])
        // KFC's own descriptions: a combo that lists its parts is known, every main is chicken, and chips or gravy keep an item unknown.
        let noRedMeat = DietFilter(options: [.noBeef, .noPork])
        assert(byID["kfc:chris-big-bro-combo-regular-"]!.diet?.meat == ["chicken"] && noRedMeat.allows(byID["kfc:chris-big-bro-combo-regular-"]!))
        assert(noRedMeat.allows(byID["kfc:original-crispy-burger"]!) && byID["kfc:original-crispy-bacon-cheese-burger"]!.diet?.meat == ["chicken", "pork"])
        assert(byID["kfc:go-bucket-3-nuggets"]!.diet?.meat == nil && byID["kfc:chips-regular-"]!.diet?.meat == nil && vegetarian.allows(byID["kfc:coleslaw-regular-"]!))
        // A tap on a widget reloads that widget first, and only the widgets it changes.
        var widgetBefore = WidgetCalories(target: 2200, dailyCalories: ["2026-10-15": 400])
        widgetBefore.water = ["2026-10-15": 250]; widgetBefore.planned = []; widgetBefore.plannedDay = "2026-10-15"
        var widgetWater = widgetBefore; widgetWater.water = ["2026-10-15": 750]
        assert(widgetWater.kindsChanged(from: widgetBefore) == [WidgetCalories.waterKind])
        // Calories burnt reload only their own widget, and today is set against the other days that have any.
        var widgetBurnt = widgetBefore; widgetBurnt.activeEnergy = ["2026-10-15": 412, "2026-10-14": 500, "2026-10-13": 300, "2026-10-12": 0]
        assert(widgetBurnt.kindsChanged(from: widgetBefore) == [WidgetCalories.burntKind] && widgetBurnt.isValid)
        let burntNoon = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 12))!
        assert(widgetBurnt.energyBurnt(on: burntNoon) == 412 && widgetBurnt.energyAverage(excluding: burntNoon) == 400)
        assert(widgetBefore.energyBurnt(on: burntNoon) == nil && widgetBefore.energyAverage(excluding: burntNoon) == nil)
        var widgetBadBurnt = widgetBefore; widgetBadBurnt.activeEnergy = ["2026-10-15": -5]
        assert(!widgetBadBurnt.isValid)
        var widgetPlanned = widgetBefore
        widgetPlanned.planned = []; widgetPlanned.dailyCalories["2026-10-15"] = 1000
        assert(widgetPlanned.kindsChanged(from: widgetBefore).first == WidgetCalories.logAgainKind && !widgetPlanned.kindsChanged(from: widgetBefore).contains(WidgetCalories.waterKind))
        var widgetPlannedOld = WidgetCalories(target: 2200, dailyCalories: ["2026-10-15": 400])
        widgetPlannedOld.planned = [WidgetQuickLog(id: "plan:1", name: "Lunch", calories: 600, mealTime: "lunch")]; widgetPlannedOld.plannedDay = "2026-10-15"
        var widgetPlannedLogged = widgetPlannedOld; widgetPlannedLogged.planned = []; widgetPlannedLogged.dailyCalories["2026-10-15"] = 1000
        assert(widgetPlannedLogged.kindsChanged(from: widgetPlannedOld).first == WidgetCalories.plannedKind)
        var widgetRecoloured = widgetBefore; widgetRecoloured.accent = "orange"
        assert(widgetRecoloured.kindsChanged(from: widgetBefore).count == WidgetCalories.allKinds.count && widgetBefore.kindsChanged(from: nil).count == WidgetCalories.allKinds.count)
        // A tap shows in the widgets at once: water, a planned meal leaving the plan, and a pinned food's tick, with its nutrients.
        var tapped = WidgetCalories(target: 2200, dailyCalories: ["2026-10-15": 400])
        tapped.dailyNutrients = ["2026-10-15": ["p": 30, "c": 40, "f": 10]]
        tapped.water = ["2026-10-15": 250]; tapped.plannedDay = "2026-10-15"
        tapped.planned = [WidgetQuickLog(id: "plan:a", name: "Lunch", calories: 600, mealTime: "lunch", nutrients: ["p": 40, "c": 50, "f": 20]),
                          WidgetQuickLog(id: "plan:b", name: "Dinner", calories: 700, mealTime: "dinner")]
        tapped.quickLogOptions = [WidgetQuickLog(id: "pin:x", name: "Shake", calories: 200, nutrients: ["p": 25, "c": 10, "f": 3])]
        let tapDay = Date(timeIntervalSince1970: 1_792_000_000)
        var tappedDay = tapped; let tapKey = WidgetCalories.dayKey(tapDay)
        tappedDay.dailyCalories = [tapKey: 400]; tappedDay.dailyNutrients = [tapKey: ["p": 30, "c": 40, "f": 10]]; tappedDay.water = [tapKey: 250]
        tappedDay.plannedDay = tapKey
        let afterWaterTap = tappedDay.applying("water:500", at: tapDay)!
        assert(afterWaterTap.water?[tapKey] == 750 && afterWaterTap.dailyCalories[tapKey] == 400 && afterWaterTap.kindsChanged(from: tappedDay) == [WidgetCalories.waterKind])
        let afterPlanTap = tappedDay.applying("plan:a", at: tapDay)!
        assert(afterPlanTap.planned?.map(\.id) == ["plan:b"] && afterPlanTap.dailyCalories[tapKey] == 1000
               && afterPlanTap.dailyNutrients?[tapKey]?["p"] == 70 && afterPlanTap.kindsChanged(from: tappedDay).first == WidgetCalories.plannedKind)
        let afterPinTap = tappedDay.applying("pin:x", at: tapDay)!
        assert(afterPinTap.quickLogOptions?.first?.lastLogged == tapKey && afterPinTap.dailyNutrients?[tapKey]?["f"] == 13)
        assert(tappedDay.applying("pin:unknown", at: tapDay) == nil && tappedDay.applying("water:0", at: tapDay) == nil)
        // Allergen guides: Domino's, Boost, Oporto, Red Rooster, Spud Bar, Schnitz, Zambrero and Guzman y Gomez too.
        for chain in ["dominos", "boost", "oporto", "rr", "spud", "schnitz", "zam", "gyg", "mcd", "kfc", "sub"] {
            assert(catalog.foods.contains { $0.chain == chain && $0.diet?.al != nil }, chain)
        }
        assert(byID["dominos:margherita-1-slice-"]!.diet?.al == ["gluten", "milk", "soy", "wheat"] && vegetarian.allows(byID["dominos:margherita-1-slice-"]!))
        assert(!glutenFree.allows(byID["gyg:grilled-chicken-burrito-bowl"]!))   // GYG: everything may contain gluten
        // Every allergen in the catalog is one of the filter's keys, and wheat is always gluten too: guides that name the nut
        // ("macadamia") or only say "wheat" used to slip past No tree nuts and No gluten.
        for food in catalog.foods {
            let listed = Set((food.diet?.al ?? []) + (food.diet?.may ?? []) + (food.diet?.unk ?? []))
            assert(listed.isSubset(of: DietOption.allergenKeys), "allergen key the filter doesn't know on \(food.id): \(listed)")
            let stated = Set((food.diet?.al ?? []) + (food.diet?.may ?? []))
            assert(!stated.contains("wheat") || stated.contains("gluten"), "wheat without gluten on \(food.id)")
        }
        let noTreeNuts = DietFilter(options: [.treenut])
        assert(!noTreeNuts.allows(byID["sub:white-chip-macadamia-nut-cookie"]!) && !noTreeNuts.allows(byID["sub:chocolate-chip-cookie"]!))
        assert(!noTreeNuts.allows(byID["zam:sauce-basilo"]!))
        assert(!glutenFree.allows(byID["gyg:soft-serve-cone"]!) && !glutenFree.allows(byID["gyg:brekkie-extra-toast-1-slice-"]!))
        // A downloaded menu that still names the nut, or says wheat without gluten, is left out rather than trusted.
        var oldMenuCookie = Food(chain: "sub", name: "Old cookie", kj: 900, cal: 215, p: 3)
        oldMenuCookie.diet = DietInfo(meat: [], al: ["egg", "macadamia"], vg: "vegetarian", src: "guide")
        assert(!noTreeNuts.allows(oldMenuCookie) && !DietFilter(options: [.milk]).allows(oldMenuCookie))
        oldMenuCookie.diet = DietInfo(meat: [], al: [], may: ["wheat"], vg: "vegetarian", src: "guide")
        assert(!glutenFree.allows(oldMenuCookie) && DietFilter(options: [.milk]).allows(oldMenuCookie))
        // Items a labelling guide leaves unmarked, or with carmine colour or collagen, aren't vegetarian whatever the name says.
        for id in ["gyg:caesar-dressing", "gyg:pulled-shiitake-mushroom-caesar-salad", "boost:strawberry-glow", "boost:glow-latte", "hj:strawberry-shake-small-"] {
            assert(byID[id]!.diet?.meat == nil && !vegetarian.allows(byID[id]!), id)
        }
        // GYG's nachos are built on corn chips, so their removals aren't the Nacho Fries list.
        let nachoRemovals = byID["gyg:grilled-chicken-nachos"]!.modifiers!.filter { $0.kind == "r" }
        assert(nachoRemovals.contains { $0.name == "No Corn Chips" && $0.est == true })
        assert(!nachoRemovals.contains { $0.name == "No Fries" || $0.name == "No Sour Cream" })
        let mayContain = catalog.foods.first { ($0.diet?.may ?? []).contains("sesame") && !($0.diet?.al ?? []).contains("sesame") }!
        assert(!DietFilter(options: [.sesame]).allows(mayContain))
        assert(DietFilter(options: [.vegan, .gluten]).allows(Food(chain: "mine", name: "My chicken wrap", kj: 1000, cal: 239, p: 20)))
        assert(DietInfo.guess("Chicken breast, cooked").meat == ["chicken"] && DietInfo.guess("Banana").isVegan)
        // An everyday name with no allergen word is only allergen-free when it's a plain single food.
        assert(DietInfo.guess("Banana").al == [] && DietInfo.guess("Sirloin steak, lean, raw").al == [] && DietInfo.guess("Brown rice, cooked").al == [])
        assert(DietInfo.guess("Hash browns").al == nil && DietInfo.guess("Chicken tenders, takeaway").al == nil && DietInfo.guess("Pesto").al == nil)
        let falafel = Food(chain: Food.everyday, name: "Falafel", kj: 950, cal: 227, p: 6)
        assert(!glutenFree.allows(falafel) && glutenFree.allows(Food(chain: Food.everyday, name: "Banana", kj: 438, cal: 105, p: 1.3)))
        assert(DietInfo.guess("Tilapia, cooked").al == ["fish"] && DietInfo.guess("Octopus, cooked").meat == ["seafood"])
        assert(!DietInfo.guess("Hamburger, single patty").isVegetarian && !DietInfo.guess("Bratwurst, cooked").isVegetarian && !DietInfo.guess("Spaghetti with meat sauce").isVegetarian)
        // With needs set, the finder only orders items that fit, and customises by taking things off only.
        var vegQuery = FindQuery(calories: 900, protein: 25, maxItems: 2, diet: vegetarian)
        let vegOrders = MealFinder.find(catalog.foods, query: vegQuery)
        assert(!vegOrders.isEmpty && vegOrders.allSatisfy { $0.items.allSatisfy { $0.food.diet?.meat == [] } })
        vegQuery.diet = DietFilter(options: [.noPork, .noBeef]); vegQuery.chains = ["dominos"]
        assert(MealFinder.find(catalog.foods, query: vegQuery).allSatisfy { $0.items.allSatisfy { !($0.food.diet?.meat ?? ["?"]).contains { $0 == "pork" || $0 == "beef" || $0 == "?" } } })
        // Ask Leanr's rules.
        let chainNames = Dictionary(catalog.chains.map { ($0.id, $0.name) }) { a, _ in a }
        let asked = AskLeanr.parse("40 g protein under 600 Cal at Nando's", chainNames: chainNames, defaults: FindQuery())
        assert(asked.query.protein == 40 && asked.query.calories == 600 && asked.query.chains == ["nandos"] && asked.query.diet.isEmpty)
        let veggie = AskLeanr.parse("vegetarian, gluten free dinner from maccas or hungry jacks under 2500 kJ, one item", chainNames: chainNames, defaults: FindQuery())
        assert(veggie.query.diet.options == [.vegetarian, .gluten] && veggie.query.chains == ["mcd", "hj"] && veggie.query.calories == 598 && veggie.query.maxItems == 1)
        let halal = AskLeanr.parse("halal high protein lunch at KFC with a side", chainNames: chainNames, defaults: FindQuery(calories: 700, protein: 40))
        assert(halal.query.diet.options == [.noPork] && halal.query.sort == "protein" && halal.query.chains == ["kfc"] && halal.query.maxItems == 2)
        assert(halal.understood.last == "Halal isn't checked, only no pork" && halal.query.calories == 700)
        let askedLeft = AskLeanr.parse("what's left today at grill'd, no beef, under 30g carbs", chainNames: chainNames, defaults: FindQuery())
        assert(askedLeft.usesRemaining && askedLeft.query.chains == ["grilld"] && askedLeft.query.diet.options == [.noBeef] && askedLeft.query.carbs == 30)
        assert(AskLeanr.parse("under 700 at guzman", chainNames: chainNames, defaults: FindQuery()).query.calories == 700)
        // Schnitz: official panels only, so every item has protein, carbs and fat, and an order can be found there.
        let schnitz = catalog.foods.filter { $0.chain == "schnitz" }
        assert(schnitz.count == 105 && schnitz.allSatisfy { $0.c != nil && $0.f != nil && !$0.mismatch })
        let schnitzOrder = MealFinder.find(catalog.foods, query: FindQuery(chains: ["schnitz"], calories: 900, protein: 45, maxItems: 2))
        assert(!schnitzOrder.isEmpty && schnitzOrder.allSatisfy { $0.items.allSatisfy { $0.food.chain == "schnitz" } && $0.total.cal <= 900 })
        assert(MealPhoto.chain(for: "Schnitz", chainNames: Dictionary(uniqueKeysWithValues: catalog.chains.map { ($0.id, $0.name) })) == "schnitz")
        let burrito = MealFinder.find(catalog.foods, query: FindQuery(chains: ["zam"], calories: 900, protein: 40, maxItems: 2))
        assert(!burrito.isEmpty && burrito.allSatisfy { $0.items[0].food.cat == "main" })
        assert(catalog.foods.allSatisfy(\.isValid))
        assert(Set(catalog.foods.map(\.id)).count == catalog.foods.count)
        assert(catalog.foods.contains { !($0.modifiers ?? []).isEmpty })
        // Adding a patty or taking off a sauce: McDonald's from its ingredient energy, Hungry Jack's and KFC from pairs of burgers.
        func mod(_ food: String, _ name: String) -> Modifier? { catalog.foods.first { $0.id == food }?.modifiers?.first { $0.name == name } }
        assert(mod("mcd:big-mac", "Extra Beef Patty")?.kj == 446 && mod("mcd:big-mac", "Extra Beef Patty")?.est == true)
        assert(mod("mcd:big-mac", "No Big Mac Sauce")?.kj == -376 && mod("mcd:big-mac", "No Big Mac Sauce")?.est == nil)
        assert(mod("mcd:nashville-mccrispy", "Add Cheese") != nil && mod("mcd:bacon-egg-mcmuffin", "Add Bacon") == nil)
        assert(mod("hj:whopper", "Extra Whopper Patty")?.kj == 1106 && mod("hj:whopper", "Extra Whopper Patty")?.kind == "f")
        assert(mod("kfc:zinger-burger", "Add Bacon & Cheese")?.kj == 424 && mod("kfc:zinger-bacon-cheese-burger", "No Bacon & Cheese")?.kj == -424)
        assert(catalog.foods.flatMap { $0.modifiers ?? [] }.allSatisfy { [$0.kj, $0.p, $0.c ?? 0, $0.f ?? 0].allSatisfy(\.isFinite) })
        let original = Food(id: "original", chain: "kfc", name: "Burger", kj: 2500, cal: 600, p: 30)
        let retained = Food(id: "retained", chain: "kfc", name: "Alternative", kj: 2000, cal: 480, p: 26)
        var lowProtein = retained; lowProtein.id = "low"; lowProtein.cal = 300; lowProtein.p = 10
        var otherChain = retained; otherChain.id = "other"; otherChain.chain = "mcd"
        var side = retained; side.id = "side"; side.cat = "side"
        var invalid = retained; invalid.id = "invalid"; invalid.cal = .nan
        let swapFoods = [original, lowProtein, otherChain, side, invalid, retained]
        assert(MealSwaps.options(for: Portion(food: original, quantity: 2), foods: swapFoods).map(\.id) == ["retained", "low"])
        assert(MealSwaps.options(for: Portion(food: original, quantity: 0), foods: swapFoods).isEmpty)
        assert(MealSwaps.options(for: Portion(food: original, quantity: 0.01), foods: swapFoods).isEmpty)
        // A swap is a serving, not a seasoning sachet or one nugget from a box.
        func catalogFood(_ name: String) -> Food { catalog.foods.first { $0.chain == "mcd" && $0.name == name }! }
        let friesSwaps = MealSwaps.options(for: Portion(food: catalogFood("Fries (medium)")), foods: catalog.foods).map(\.name)
        assert(!friesSwaps.contains("Nashville Shaker Seasoning") && friesSwaps.contains("Fries (small)") && friesSwaps.contains("Apple Slices"))
        let bigMacSwaps = MealSwaps.options(for: Portion(food: catalogFood("Big Mac")), foods: catalog.foods).map(\.name)
        assert(bigMacSwaps.contains("Double Cheeseburger") && !bigMacSwaps.contains { $0.contains("(1 pc)") })
        // Widgets mirror today's active target and logged portions, never the unlogged tray.
        let widgetNow = Date()
        var widgetState = AppData()
        widgetState.tray = [Portion(food: original, quantity: 10)]
        widgetState.logs[dayKey(widgetNow)] = [LogEntry(name: "Lunch", items: [Portion(food: original, quantity: 2)])]
        widgetState.dayGoals[dayKey(widgetNow)] = Goals(values: ["cal": 999])
        assert(widgetState.widgetCalories.eaten(on: widgetNow) == 1200)
        assert(widgetState.widgetCalories.remaining(on: widgetNow) == 1000)
        let alternateGoal = Goals(values: ["cal": 1000])
        widgetState.goalSets.append(alternateGoal); widgetState.activeGoal = alternateGoal.id
        assert(widgetState.widgetCalories.remaining(on: widgetNow) == -200)
        // The medium macro widget keeps actual intake even without macro goals.
        assert(widgetState.widgetCalories.nutrientTargets?.isEmpty == true)
        assert(widgetState.widgetCalories.dailyNutrients?[dayKey(widgetNow)]?["p"] == 60)
        widgetState.goalSets[1].values.removeValue(forKey: "cal")
        assert(widgetState.widgetCalories.remaining(on: widgetNow) == nil)
        widgetState.logs.removeAll()
        assert(widgetState.widgetCalories.eaten(on: widgetNow) == 0)
        assert(!WidgetCalories(target: 0, dailyCalories: [:]).isValid)
        assert(!WidgetCalories(target: 2200, dailyCalories: ["bad": .infinity]).isValid)
        var melbourne = Calendar(identifier: .gregorian)
        melbourne.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        let beforeDST = melbourne.date(from: DateComponents(year: 2026, month: 10, day: 4, hour: 0, minute: 30))!
        let dates = WidgetCalories.timelineDates(from: beforeDST, calendar: melbourne)
        assert(dates.count == 8 && dates[0] == beforeDST)
        assert(dates[1].timeIntervalSince(melbourne.startOfDay(for: beforeDST)) == 23 * 3600)
        // Streaks cross DST and month boundaries, preserve yesterday until today ends, carry one missed day a week,
        // and depend on logging rather than calorie targets.
        let streakDays: Set<String> = ["2026-09-30", "2026-10-01", "2026-10-02", "2026-10-03"]
        assert(TrackingStreak.count(days: streakDays, on: beforeDST, calendar: melbourne) == 4)
        assert(TrackingStreak.count(days: streakDays.union(["2026-10-04"]), on: beforeDST, calendar: melbourne) == 5)
        assert(TrackingStreak.count(days: streakDays.subtracting(["2026-10-02"]), on: beforeDST, calendar: melbourne) == 3)
        assert(TrackingStreak.walk(days: streakDays.subtracting(["2026-10-02"]), on: beforeDST, calendar: melbourne).missed == ["2026-10-02"])
        assert(TrackingStreak.count(days: streakDays, on: dates[1], calendar: melbourne) == 4)
        assert(TrackingStreak.count(days: streakDays, on: dates[2], calendar: melbourne) == 0)
        // Two missed days together end it, and so does a second miss inside the same week.
        assert(TrackingStreak.count(days: ["2026-10-03", "2026-09-30"], on: beforeDST, calendar: melbourne) == 1)
        assert(TrackingStreak.count(days: ["2026-10-03", "2026-10-01", "2026-09-29"], on: beforeDST, calendar: melbourne) == 2)
        // Six logged days between two misses is enough; five isn't.
        let sixBetween: Set<String> = ["2026-10-03", "2026-10-01", "2026-09-30", "2026-09-29", "2026-09-28", "2026-09-27", "2026-09-26", "2026-09-24"]
        assert(TrackingStreak.count(days: sixBetween, on: beforeDST, calendar: melbourne) == 8)
        assert(TrackingStreak.count(days: sixBetween.subtracting(["2026-09-26"]).union(["2026-09-25"]), on: beforeDST, calendar: melbourne) == 6)
        assert(TrackingStreak.best(days: ["2026-10-03", "2026-10-01", "2026-09-30", "2026-09-20"]) == 3)
        assert(TrackingStreak.best(days: ["2025-12-30", "2025-12-31", "2026-01-01", "2026-03-01"]) == 3)
        assert(TrackingStreak.best(days: ["2026-02-27", "2026-02-28", "2026-03-01"]) == 3)
        assert(TrackingStreak.count(days: ["2026-10-05"], on: beforeDST, calendar: melbourne) == 0)
        var trackedState = AppData()
        trackedState.logs["2026-10-03"] = [LogEntry(name: "Meal", items: [Portion(food: original, quantity: 10)])]
        trackedState.logs["2026-10-04"] = []
        assert(trackedState.widgetCalories.streak(on: beforeDST, calendar: melbourne) == 1)
        trackedState.logs["2026-10-03"] = []
        assert(trackedState.widgetCalories.streak(on: beforeDST, calendar: melbourne) == 0)
        assert(dates.dropFirst().allSatisfy { melbourne.component(.hour, from: $0) == 0 })
        let dated = WidgetCalories(target: 2200, dailyCalories: [WidgetCalories.dayKey(beforeDST, timeZone: melbourne.timeZone): 1200])
        assert(dated.remaining(on: dates[1], timeZone: melbourne.timeZone) == 2200)
        let widgetRoundTrip = try JSONDecoder().decode(WidgetCalories.self, from: JSONEncoder().encode(dated))
        assert(widgetRoundTrip == dated)
        let oldWidget = try JSONDecoder().decode(WidgetCalories.self, from: Data(#"{"target":2200,"dailyCalories":{}}"#.utf8))
        assert(oldWidget.selectedAccent == .green)
        for accent in AppAccent.allCases {
            var coloured = oldWidget; coloured.accent = accent.rawValue
            let decoded = try JSONDecoder().decode(WidgetCalories.self, from: JSONEncoder().encode(coloured))
            assert(decoded.selectedAccent == accent && decoded != oldWidget)
        }
        var unknownAccent = oldWidget; unknownAccent.accent = "unrecognised"
        assert(unknownAccent.selectedAccent == .standard)
        // Custom colours: stored as "#RRGGBB", and whatever is picked comes out at 4.5:1 in both appearances.
        var customAccent = oldWidget; customAccent.accent = "#FFF76B"
        let customRoundTrip = try JSONDecoder().decode(WidgetCalories.self, from: JSONEncoder().encode(customAccent))
        assert(customRoundTrip.accent == "#FFF76B" && customRoundTrip.selectedAccent == .standard)
        assert(ThemeColour.isCustom("#FFF76B") && !ThemeColour.isCustom("blue") && ThemeColour.isValid("blue"))
        assert(!ThemeColour.isValid("#12345") && !ThemeColour.isValid("#GGGGGG") && !ThemeColour.isValid("purple-ish"))
        assert(ThemeColour.hex(r: 1, g: 0.5, b: 0) == "#FF8000")
        // The picks people are most likely to regret, plus the system dark-mode colours behind the presets.
        let trickyColours = ["#FFFFFF", "#000000", "#FFF76B", "#FFFF00", "#00FFFF", "#7F7F7F", "#0A84FF", "#5E5CE6",
                             "#BF5AF2", "#FF375F", "#FF453A", "#AC8E68", "#8E8E93", "#1C1C1E", "#F6F2EA", "#6A1B9A"]
        for hex in trickyColours {
            let c = ThemeColour.rgb(hex)!
            assert(ThemeColour.contrast(ThemeColour.readable(c, dark: false), ThemeColour.lightBackground) >= ThemeColour.minimumContrast, "\(hex) light")
            assert(ThemeColour.contrast(ThemeColour.readable(c, dark: true), ThemeColour.darkBackground) >= ThemeColour.minimumContrast, "\(hex) dark")
        }
        // A colour that already passes is left exactly as picked; a light yellow is flagged as adjusted.
        let passing = ThemeColour.rgb("#01714C")!
        assert(ThemeColour.readable(passing, dark: false) == passing)
        assert(ThemeColour.isAdjusted("#FFF76B"))
        let legacyURL = root.appending(path: "foods.json")
        let oldFood = SavedFood(name: "Existing breakfast", calories: 300, protein: 20, carbs: 30, fat: 8)
        let oldBytes = try FoodBackup(foods: [oldFood]).encoded()
        try oldBytes.write(to: legacyURL)
        let url = root.appending(path: "state.json")
        let store = AppStore(url: url,catalogURL: catalogURL,legacyURL: legacyURL)
        let estimatedURL = root.appending(path: "estimated-targets.json")
        let estimatedStore = AppStore(url: estimatedURL, catalogURL: catalogURL, legacyURL: nil)
        let estimatedID = estimatedStore.goals.id
        let estimate = ["cal": 2400.0, "p": 140.0, "c": 300.0, "f": 70.0]
        assert(estimatedStore.applyEstimatedTargets(estimate))
        assert(estimatedStore.goals.id == estimatedID && estimatedStore.goals.values == estimate)
        assert(estimatedStore.data.dayGoals[dayKey(Date())]?.values == estimate)
        let estimatedReloaded = AppStore(url: estimatedURL, catalogURL: catalogURL, legacyURL: nil)
        assert(estimatedReloaded.goals.values == estimate)
        assert(estimatedReloaded.data.widgetCalories.target == 2400)
        assert(store.loadError == nil && store.data.foods.count == 1)
        assert(store.data.foods[0].id == oldFood.id.uuidString)
        let unchangedLegacy = try Data(contentsOf: legacyURL)
        assert(unchangedLegacy == oldBytes)
        let oats = Food(name: "Oats",kj: 800,cal: 200,p: 10,c: 25,f: 5,serve: "100 g",nut: ["fibre":8],price: 2)
        let mealTimesURL = root.appending(path: "meal-times.json")
        let mealTimesStore = AppStore(url: mealTimesURL, catalogURL: catalogURL, legacyURL: nil)
        let mealDate = Date()
        let mealDay = dayKey(mealDate)
        for mealTime in MealTime.allCases {
            assert(mealTimesStore.log([Portion(food: oats, quantity: 2)], name: mealTime.title, date: mealDate, mealTime: mealTime))
        }
        let mealReloaded = AppStore(url: mealTimesURL, catalogURL: catalogURL, legacyURL: nil)
        assert(mealReloaded.data.logs[mealDay]?.compactMap(\.mealTime) == MealTime.allCases)
        let beforeReassignment = mealReloaded.data.widgetCalories
        assert(mealReloaded.change { $0.logs[mealDay]?[0].mealTime = .snacks })
        assert(mealReloaded.data.widgetCalories == beforeReassignment)
        let mealBackup = try mealReloaded.decodeBackup(mealReloaded.export())
        assert(mealBackup.logs[mealDay]?.first?.mealTime == .snacks)
        // Backups from older app versions have no mealTime field.
        let oldEntry = LogEntry(name: "Old breakfast", items: [Portion(food: oats)])
        var oldJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(oldEntry)) as! [String: Any]
        oldJSON.removeValue(forKey: "mealTime")
        let oldDecoded = try JSONDecoder().decode(LogEntry.self, from: JSONSerialization.data(withJSONObject: oldJSON))
        assert(oldDecoded.id == oldEntry.id && oldDecoded.mealTime == nil && oldDecoded.items == oldEntry.items)
        let missing = Food(name: "Partial data",kj: 400,cal: 100,p: 20,c: nil,f: nil)
        let items = [Portion(food: oats,quantity: 1.5),Portion(food: missing)]
        let nutrition = Nutrition(items)
        assert(nutrition.cal == 400 && nutrition.p == 35)
        assert(nutrition.missingCarbs && nutrition.missingPrice && nutrition.partial.contains("fibre"))
        var macroWidgetState = AppData()
        macroWidgetState.goalSets[0].values = ["cal": 2200, "p": 150, "c": 250, "f": 70, "fibre": 30, "sodium": 2300]
        macroWidgetState.logs[dayKey(Date())] = [LogEntry(name: "Test meal", items: items)]
        let macroSnapshot = macroWidgetState.widgetCalories
        assert(macroSnapshot.nutrientTargets?.map(\.id) == ["p", "c", "f", "fibre", "sodium"])
        assert(macroSnapshot.dailyNutrients?[dayKey(Date())]?["p"] == 35)
        assert(Set(macroSnapshot.dailyPartialNutrients?[dayKey(Date())] ?? []) == Set(["c", "f", "fibre", "sodium"]))
        assert(macroSnapshot.isValid)
        var premiumSnapshot = macroSnapshot; premiumSnapshot.premiumUnlocked = true
        let decodedPremium = try JSONDecoder().decode(WidgetCalories.self, from: JSONEncoder().encode(premiumSnapshot))
        assert(decodedPremium == premiumSnapshot && decodedPremium.premiumUnlocked == true)
        macroWidgetState.goalSets[0].values.removeValue(forKey: "fibre")
        assert(macroWidgetState.widgetCalories.nutrientTargets?.contains { $0.id == "fibre" } == false)
        let recipe = nutrition.food(name: "Recipe",servings: 2,ingredients: items)
        assert(recipe.cal == 200 && recipe.c == nil && recipe.nut?["fibre"] == nil)
        assert(oats.servingWeight?.0 == 100)
        assert(store.saveFood(recipe))
        store.add(items)
        assert(store.data.tray.count == 2)
        let yesterday = Calendar.current.date(byAdding: .day,value: -1,to: Date())!
        assert(store.log(items,name: "Lunch",date: yesterday))
        let originalTarget = store.data.dayGoals[dayKey(yesterday)]!.values["cal"]
        store.change { $0.goalSets[0].values["cal"] = 2400 }
        assert(store.data.dayGoals[dayKey(yesterday)]!.values["cal"] == originalTarget)
        let backup = try store.decodeBackup(store.export())
        assert(store.log(store.data.tray,name: "Atomic meal",date: Date(),clearTray: true))
        assert(store.data.tray.isEmpty && store.data.logs[dayKey(Date())]?.count == 1)
        let second = AppStore(url: root.appending(path: "second.json"),catalogURL: catalogURL,legacyURL: nil)
        assert(second.merge(backup, premium: true)); assert(second.merge(backup, premium: true))
        assert(second.data.foods.count == 2 && second.data.logs[dayKey(yesterday)]?.count == 1)
        // Adding a target set leaves today's targets alone; deleting the set in use moves today to the one left.
        let goalStore = AppStore(url: root.appending(path: "goal-sets.json"), catalogURL: nil, legacyURL: nil)
        let everyDay = goalStore.goals
        assert(goalStore.data.activeGoal == nil && goalStore.saveGoals(everyDay))
        assert(goalStore.data.dayGoals[dayKey(Date())]?.id == everyDay.id, "editing the set in use updates today")
        var training = everyDay; training.id = UUID(); training.name = "Training"; training.values["cal"] = 2800
        assert(goalStore.saveGoals(training) && goalStore.data.goalSets.count == 2)
        assert(goalStore.data.dayGoals[dayKey(Date())]?.id == everyDay.id && goalStore.goals.id == everyDay.id, "a new set isn't today's")
        assert(goalStore.deleteGoals(everyDay) && goalStore.data.activeGoal == training.id && goalStore.goals.id == training.id)
        assert(goalStore.data.dayGoals[dayKey(Date())]?.id == training.id && !goalStore.deleteGoals(training))
        let reloaded = AppStore(url: root.appending(path: "second.json"),catalogURL: catalogURL,legacyURL: nil)
        assert(reloaded.data.tray.count == 2 && reloaded.data.foods.count == 2)
        var bad = oats; bad.cal = -1
        assert(!second.saveFood(bad))
        let corrupt = Data("broken".utf8); try corrupt.write(to: url)
        let broken = AppStore(url: url,catalogURL: catalogURL,legacyURL: nil)
        assert(broken.loadError != nil && !broken.saveFood(oats))
        let preserved = try Data(contentsOf: url); assert(preserved == corrupt)
        let web = Data(#"{"app":"macro-menu","v":1,"foods":[{"id":"web1","name":"Toast","cal":100,"p":5,"c":15,"f":2,"other":[{"name":"Vitamin C","amt":5,"unit":"mg"}]}],"meals":[{"id":"m1","name":"Breakfast","items":[{"id":"web1","qty":2}]}],"goalSets":[{"id":"g1","name":"Training","goals":{"cal":2500,"p":180}}]}"#.utf8)
        let imported = try second.decodeBackup(web)
        assert(imported.foods[0].nut?["Vitamin C (mg)"] == 5 && imported.meals[0].items[0].quantity == 2)
        assert(second.merge(imported, premium: true)); assert(second.merge(imported, premium: true))
        assert(second.data.meals.count == 1)
        let label = "Energy 840 kJ 1680 kJ\nProtein 10 g 20 g\nTotal Fat 5 g 10 g\nSaturated fat 1 g 2 g\nSodium 100 mg 200 mg\nSugars <1 g"
        let suggestions = LabelParser.suggestions(label,column: 1)
        assert(suggestions["p"] == 20 && suggestions["f"] == 10 && suggestions["sat"] == 2 && suggestions["sodium"] == 200 && suggestions["sugar"] == nil)
        assert(abs(suggestions["cal"]! - 1680 / 4.184) < 0.01)
        let scan = LabelParser.suggestions("Energy (kJ) 1,200 2,400\nTotal carbohydrate 12g 4% 24g 8%\nDietary fibre 2g 4g\n– Saturated fat 1g 2g", column: 1)
        assert(abs(scan["cal"]! - 2400 / 4.184) < 0.01)
        assert(scan["c"] == 24 && scan["fibre"] == 4 && scan["sat"] == 2)
        assert(abs(LabelParser.suggestions("Energy 836.8 kJ", column: 0)["cal"]! - 200) < 0.01)
        assert(LabelParser.suggestions("Calories 205\nEnergy 836.8 kJ", column: 0)["cal"] == 205)
        assert(LabelParser.suggestions("Energy 836.8 kJ\nCalories 205", column: 0)["cal"] == 205)
        assert(abs(LabelParser.suggestions("Kilojoules 836.8 1673.6", column: 1)["cal"]! - 400) < 0.01)
        assert(abs(LabelParser.suggestions("836.8 kJ 1673.6 kJ", column: 0)["cal"]! - 200) < 0.01)
        assert(abs(LabelParser.suggestions("Energy (kJ)\n836.8 1673.6", column: 1)["cal"]! - 400) < 0.01)
        assert(abs(LabelParser.suggestions("Energy 836.8 k J", column: 0)["cal"]! - 200) < 0.01)
        // A zero read as the letter O still counts as a column, so the next value isn't taken for it.
        let misread = LabelParser.suggestions("Trans fat Og 0.1g\nProtein O.5g 2g\nSodium 5mg Omg", column: 0)
        assert(misread["trans"] == 0 && misread["p"] == 0.5 && misread["sodium"] == 5)
        assert(LabelParser.suggestions("Sodium 5mg Omg\nProtein 3 g 6 g", column: 1) == ["sodium": 0, "p": 6])
        // Per-100 figures with a serving size on the label are converted to that serving.
        let perHundred = "Serving size: 30g\nAvg qty per 100g\nEnergy 1500 kJ\nProtein 10g\nFat, total 20g"
        let converted = LabelParser.servingSuggestions(perHundred, column: 0)
        assert(converted["p"] == 3 && converted["f"] == 6 && abs(converted["cal"]! - 450 / 4.184) < 0.01)
        // Prices are off for now, so the bundled menu has none.
        assert(catalog.foods.allSatisfy { $0.price == nil && $0.pf == nil && ($0.modifiers ?? []).allSatisfy { $0.price == nil } })
        assert(catalog.chains.allSatisfy { $0.psrc == nil })
        var query = FindQuery(); query.calories = 700; query.protein = 35; query.maxItems = 3
        let start = Date()
        let matches = MealFinder.find(catalog.foods,query: query)
        assert(!matches.isEmpty)
        for match in matches {
            assert(match.items.count <= 3 && match.total.cal <= 700)
            assert(Set(match.items.map { $0.food.chain }).count == 1)
        }
        query.chains = ["spud"]; query.carbs = 100
        assert(MealFinder.find(catalog.foods,query: query).isEmpty)
        let tiny = [Food(id:"main",chain:"test",name:"Main",kj: 800,cal: 200,p: 20,c: 10,f: 5,price: 5),Food(id:"side",chain:"test",name:"Side",cat:"side",kj:400,cal:100,p:5,c:10,f:3,price:2)]
        query = FindQuery(); query.calories = 300; query.protein = 25; query.maxItems = 2
        let simple = MealFinder.find(tiny,query: query)
        assert(simple.first?.total.cal == 300 && simple.first?.total.p == 25)
        print("Finder with customising: \(Date().timeIntervalSince(start).formatted())s")

        // Customised orders: sauce and cheese come off, another patty goes on, the bun and meat always stay.
        let bigMac = catalog.foods.first { $0.id == "mcd:big-mac" }!
        let custom = MealFinder.variants(of: bigMac)
        let changes = custom.map { $0.name.replacingOccurrences(of: "Big Mac · ", with: "") }
        assert(changes.contains("No Big Mac Sauce") && changes.contains("Extra Beef Patty") && changes.contains("No Big Mac Sauce, Extra Beef Patty"))
        assert(!changes.contains { $0.contains("Bun") || $0.contains("No Beef") || $0.contains("Lettuce") || $0.contains("Pickles") })
        assert(custom.allSatisfy { MealFinder.isVariant($0) && MealFinder.baseID($0) == "mcd:big-mac" && $0.modifiers == nil && $0.isValid })
        let noSauce = custom.first { $0.name == "Big Mac · No Big Mac Sauce" }!
        assert(abs(noSauce.kj - (bigMac.kj - 376)) < 0.01 && noSauce.cal == ((bigMac.kj - 376) / 4.184).rounded() && noSauce.note == "Based on Big Mac. No Big Mac Sauce")
        assert(Set(custom.map(\.id)).count == custom.count && MealFinder.variants(of: tiny[0]).isEmpty)
        // Nothing an item is named after comes off it.
        for id in ["mcd:cheeseburger", "mcd:bacon-egg-mcmuffin"] {
            if let item = catalog.foods.first(where: { $0.id == id }) {
                let names = MealFinder.variants(of: item).map(\.name)
                assert(!names.contains { $0.contains("No Cheese") && id.contains("cheese") || $0.contains("No Bacon") && id.contains("bacon") }, "\(id): \(names)")
            }
        }
        // A Big Mac is 621 Cal; without its sauce it fits a 540 Cal limit, and the finder suggests that.
        var bigMacQuery = FindQuery(chains: ["mcd"], calories: 540, protein: 25, maxItems: 1)
        assert(MealFinder.find([bigMac], query: bigMacQuery).first?.items.map(\.food.id) == [noSauce.id])
        bigMacQuery.customise = false
        assert(MealFinder.find([bigMac], query: bigMacQuery).isEmpty)
        // An order that already fits comes first as it's sold; with more room, another patty adds protein.
        let fitsAsSold = MealFinder.find([bigMac], query: FindQuery(chains: ["mcd"], calories: 650, protein: 20, maxItems: 1))
        assert(fitsAsSold.first?.items[0].food.id == bigMac.id)
        let moreProtein = MealFinder.find([bigMac], query: FindQuery(chains: ["mcd"], calories: 800, protein: 38, maxItems: 1))
        assert(moreProtein.first?.items[0].food.name == "Big Mac · Extra Beef Patty")
        // New options from pairs of items and fillets sold on their own.
        let zingerBurger = catalog.foods.first { $0.id == "kfc:zinger-burger" }!
        assert(zingerBurger.modifiers?.contains { $0.name == "Add a Zinger Fillet" && $0.kj == 936 && $0.p == 20.4 } == true)
        let angus = catalog.foods.first { $0.id == "hj:grill-masters-bbq-smokehouse-angus" }!
        assert(angus.modifiers?.contains { $0.name == "Make it a Double" && $0.kj == 1765 } == true)
        assert(catalog.foods.first { $0.id == "oporto:chicken-bacon-egg-burger" }!.modifiers?.contains { $0.name == "No Chicken Fillet" && $0.kj == -1090 } == true)
        assert(catalog.foods.first { $0.id == "hj:grill-masters-chicago-angus" }!.modifiers?.contains { $0.name == "Make it a Double" } != true)
        // Weight trend, maintenance and quick re-log.
        let calendar = Calendar(identifier: .gregorian)
        let day0 = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 8))!
        func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: day0)! }
        let flat = WeightTrend.points((0..<10).map { WeightEntry(date: day($0), kg: 80) }, calendar: calendar)
        assert(flat.count == 10 && flat.allSatisfy { abs($0.trend - 80) < 0.0001 })
        let jump = WeightTrend.points([WeightEntry(date: day(0), kg: 80), WeightEntry(date: day(1), kg: 82)], calendar: calendar)
        assert(abs(jump[1].trend - 80.4) < 0.0001, "each day moves the trend a fifth of the way")
        // A gap is filled along a line between the two readings (80⅔, 81⅓, then 82), not as three days at 82.
        let gap = WeightTrend.points([WeightEntry(date: day(0), kg: 80), WeightEntry(date: day(3), kg: 82)], calendar: calendar)
        assert(abs(gap[1].trend - 80.69867) < 0.0001)
        // Steady at 110.5, then a 109.3: the trend reads about 110.3, and catches up within a week of staying there.
        let drop = WeightTrend.points((0..<14).map { WeightEntry(date: day($0), kg: 110.5) } + (14..<21).map { WeightEntry(date: day($0), kg: 109.3) }, calendar: calendar)
        assert(abs(drop[14].trend - 110.26) < 0.0001 && abs(drop[20].trend - 109.3) < 0.3)
        assert(WeightTrend.daysToCatchUp(from: 110.4, to: 109.3) == 8 && WeightTrend.daysToCatchUp(from: 80.1, to: 80) == 0)
        assert(WeightTrend.gapText(drop[14])?.hasPrefix("Your trend is 1 kg above your last weigh-in") == true && WeightTrend.gapText(flat[9]) == nil)
        let sameDay = WeightTrend.points([WeightEntry(date: day(0), kg: 80), WeightEntry(date: day(0).addingTimeInterval(3600), kg: 81)], calendar: calendar)
        assert(sameDay.count == 1 && sameDay[0].kg == 81)
        assert(WeightTrend.points([WeightEntry(date: day(0), kg: 5)], calendar: calendar).isEmpty)
        // Water drunk before a weigh-in: a litre is mostly still there at 30 minutes and mostly passed by 4 hours.
        let litre = [WaterSip(time: day(0), millilitres: 1000)]
        let afterLitre = [0.5, 1, 2, 3, 4, 6].map { WaterWeight.kilograms(at: day(0).addingTimeInterval($0 * 3600), sips: litre) }
        print("1 L of water still in you after 0.5/1/2/3/4/6 h (kg):", afterLitre)
        assert(afterLitre[0] > 0.8 && afterLitre[1] > 0.6 && (0.2...0.5).contains(afterLitre[2]) && afterLitre[4] < 0.15 && afterLitre[5] == 0)
        assert(zip(afterLitre, afterLitre.dropFirst()).allSatisfy { $0 >= $1 }, "water only leaves")
        // Nothing drunk, drunk only afterwards, or a small glass long ago: nothing to take off.
        assert(WaterWeight.kilograms(at: day(0), sips: []) == 0)
        assert(WaterWeight.kilograms(at: day(0), sips: [WaterSip(time: day(0).addingTimeInterval(60), millilitres: 750)]) == 0)
        assert(WaterWeight.kilograms(at: day(0), sips: [WaterSip(time: day(0).addingTimeInterval(-5 * 3600), millilitres: 250)]) == 0)
        // A glass every hour (about what a 2.5 L day is) only leaves a little extra in you at any time.
        let sipping = (0..<8).map { WaterSip(time: day(0).addingTimeInterval(Double($0) * 3600), millilitres: 250) }
        let steady = WaterWeight.kilograms(at: day(0).addingTimeInterval(7.5 * 3600), sips: sipping)
        print("250 mL every hour, 30 min after the last glass (kg):", steady)
        assert((0.2...0.6).contains(steady))
        // A weigh-in logged with recent water: the trend follows the scale less the water.
        var waterData = AppData()
        waterData.water = [dayKey(day(0)): 1000]
        WaterWeight.record(1000, on: dayKey(day(0)), at: day(0), in: &waterData, calendar: calendar)
        assert(waterData.waterSips?.count == 1 && waterData.isValid)
        let wet = WeightEntry(date: day(0).addingTimeInterval(1800), kg: 81, waterKG: WaterWeight.kilograms(at: day(0).addingTimeInterval(1800), in: waterData))
        assert(wet.waterKG! > 0.8 && wet.isValid)
        let wetTrend = WeightTrend.points([WeightEntry(date: day(-1), kg: 80), wet], calendar: calendar)
        assert(abs(wetTrend[1].trend - (80 + 0.2 * (81 - wet.waterKG! - 80))) < 0.0001 && wetTrend[1].kg == 81)
        // Taking water off removes the latest sips; water added to another day gets no sip; old sips are dropped.
        waterData.water = [dayKey(day(0)): 400]
        WaterWeight.record(-600, on: dayKey(day(0)), at: day(0), in: &waterData, calendar: calendar)
        assert(waterData.waterSips?.map(\.millilitres) == [400])
        WaterWeight.record(300, on: dayKey(day(-1)), at: day(0), in: &waterData, calendar: calendar)
        assert(waterData.waterSips?.count == 1)
        WaterWeight.tidy(&waterData, now: day(3), calendar: calendar)
        assert(waterData.waterSips == nil)
        // Merges: a backup brings its sips; an iCloud merge keeps a sip removed here removed.
        let sipA = WaterSip(time: day(0), millilitres: 250), sipB = WaterSip(time: day(0).addingTimeInterval(60), millilitres: 500)
        assert(WaterWeight.merged([sipA], [sipA, sipB])?.count == 2)
        assert(WaterWeight.keepingLocal([sipA, sipB], local: [sipB], base: [sipA, sipB]) == [sipB])
        // Losing 0.1 kg a day while eating 2,000 Cal means maintenance is about 2,000 + 770.
        let losing = WeightTrend.points((0..<60).map { WeightEntry(date: day($0), kg: 90 - Double($0) * 0.1) }, calendar: calendar)
        assert(abs(WeightTrend.weeklyChange(losing, now: day(60), calendar: calendar)! + 0.7) < 0.05)
        let steadyFood = Food(id: "steady", name: "Steady", kj: 2000 * 4.184, cal: 2000, p: 100, c: 200, f: 70)
        var dietLogs: [String: [LogEntry]] = [:]
        for n in 30..<60 { dietLogs[dayKey(day(n))] = [LogEntry(name: "Day", items: [Portion(food: steadyFood)], time: day(n))] }
        let maintenance = WeightTrend.maintenance(logs: dietLogs, points: losing, now: day(60), calendar: calendar)!
        assert(abs(maintenance.calories - 2770) < 60 && maintenance.loggedDays == 28)
        assert(WeightTrend.maintenance(logs: [:], points: losing, now: day(60), calendar: calendar) == nil)
        let lunch = LogEntry(name: "Wrap", items: [Portion(food: steadyFood)], time: day(1), mealTime: .lunch)
        let quickLogs = [dayKey(day(1)): [lunch, LogEntry(name: "Toast", items: [Portion(food: steadyFood)], time: day(1), mealTime: .breakfast)],
                         dayKey(day(2)): [LogEntry(name: "Wrap", items: [Portion(food: steadyFood)], time: day(2), mealTime: .lunch)]]
        assert(QuickLog.previous(.lunch, before: day(2), logs: quickLogs, calendar: calendar).map(\.name) == ["Wrap"])
        assert(QuickLog.previous(.dinner, before: day(2), logs: quickLogs, calendar: calendar).isEmpty)
        let frequent = QuickLog.frequent(logs: quickLogs, now: day(3), calendar: calendar)
        assert(frequent.map(\.name) == ["Wrap", "Toast"] && frequent[0].time == day(2))

        // Forgiving search.
        assert(FoodSearch.score("McChicken", query: "mchicken") != nil)
        assert(FoodSearch.score("McChicken", query: "mc chicken") == 0)
        assert(FoodSearch.score("Chicken Nuggets 10 pack", query: "nugets") != nil)
        assert(FoodSearch.score("Big Mac", query: "whopper") == nil)
        assert(FoodSearch.score("Hungry Jack’s Whopper", query: "hungry jacks") == 0)
        assert(FoodSearch.score("Fries", query: "frz") == nil)
        let found = FoodSearch.filter(["Double McChicken", "McChicken", "Big Mac"], query: "mcchicken") { $0 }
        assert(found == ["Double McChicken", "McChicken"])
        let typo = FoodSearch.filter(["Big Mac", "McChicken"], query: "mchiken") { $0 }
        assert(typo == ["McChicken"])
        assert(FoodSearch.score("Chicken McWings 3 pc", query: "mchiken") == nil)
        assert(RecentSearches.list(RecentSearches.adding("Wrap", to: RecentSearches.adding("wrap", to: "fries"))) == ["Wrap", "fries"])
        // The quick typo check stops early but must agree with a full edit distance against the word and the candidate's starts.
        func editDistance(_ a: [Int], _ b: [Int]) -> Int {
            var row = Array(0...b.count)
            for i in a.indices {
                var previous = row[0]; row[0] = i + 1
                for j in b.indices {
                    let current = row[j + 1]
                    row[j + 1] = a[i] == b[j] ? previous : min(previous, row[j + 1], row[j]) + 1
                    previous = current
                }
            }
            return row[b.count]
        }
        struct SplitMix: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state &+= 0x9E3779B97F4A7C15
                var z = state
                z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
                return z ^ (z >> 31)
            }
        }
        var generator = SplitMix(state: 42)
        func randomWord() -> [Int] { (0..<Int.random(in: 1...9, using: &generator)).map { _ in Int.random(in: 97...100, using: &generator) } }
        for _ in 0..<3000 {
            let word = randomWord(), candidate = randomWord(), limit = Int.random(in: 0...2, using: &generator)
            let lengths = (max(1, word.count - 1)...(word.count + 1)).map { min($0, candidate.count) } + [candidate.count]
            let expected = lengths.map { editDistance(word, Array(candidate.prefix($0))) }.min()!
            assert(FoodSearch.closeness(word, candidate, limit: limit) == (expected <= limit ? expected : nil))
        }
        // Characters, not code units: an emoji is one letter.
        assert(FoodSearch.letters("b🍔rger").count == 6 && FoodSearch.letters("é").count == 1)
        // Best choices: a renamed food is found by its new name, and "Protein per dollar" leaves out unpriced foods.
        var renamed = Food(id: "mine-1", name: "Protein shake", kj: 800, cal: 190, p: 30, price: 4)
        let unpriced = Food(id: "mine-2", name: "Protein bar", kj: 800, cal: 190, p: 20)
        assert(FoodSearch.browse([renamed, unpriced], chainNames: [:], request: .init(search: "shake")).map(\.id) == ["mine-1"])
        renamed.name = "Whey drink"
        assert(FoodSearch.browse([renamed, unpriced], chainNames: [:], request: .init(search: "shake")).isEmpty)
        assert(FoodSearch.browse([renamed, unpriced], chainNames: [:], request: .init(search: "whey")).map(\.id) == ["mine-1"])
        assert(FoodSearch.browse([renamed, unpriced], chainNames: [:], request: .init(sort: "value")).map(\.id) == ["mine-1"])
        assert(FoodSearch.browse([renamed, unpriced], chainNames: [:], request: .init(sort: "protein")).map(\.id) == ["mine-1", "mine-2"])

        // Siri: the usual meal, what's left today, and what fits.
        let wrap = Food(id: "wrap", name: "Chicken wrap", kj: 2000, cal: 480, p: 35)
        let toast = Food(id: "toast", name: "Toast", kj: 1000, cal: 240, p: 8)
        var usualLogs: [String: [LogEntry]] = [:]
        for n in 1...3 { usualLogs[dayKey(day(n))] = [LogEntry(name: "Wrap", items: [Portion(food: wrap)], time: day(n), mealTime: .lunch)] }
        usualLogs[dayKey(day(4))] = [LogEntry(name: "Toast", items: [Portion(food: toast)], time: day(4), mealTime: .lunch),
                                     LogEntry(name: "Toast", items: [Portion(food: toast)], time: day(4), mealTime: .breakfast)]
        assert(Assistant.usual(.lunch, logs: usualLogs, now: day(5), calendar: calendar)?.name == "Wrap")
        assert(Assistant.usual(.breakfast, logs: usualLogs, now: day(5), calendar: calendar)?.name == "Toast")
        assert(Assistant.usual(.dinner, logs: usualLogs, now: day(5), calendar: calendar) == nil)
        let copied = QuickLog.copies(usualLogs[dayKey(day(1))]![0].items)
        assert(copied[0].food == wrap && copied[0].id != usualLogs[dayKey(day(1))]![0].items[0].id)
        var siriData = AppData(); siriData.logs[dayKey(day(5))] = [LogEntry(name: "Wrap", items: [Portion(food: wrap)], time: day(5), mealTime: .lunch)]
        let siriGoals = Goals()  // 2,200 Cal and 150 g protein; a typical meal is 500 Cal with 40 g protein.
        let left = Assistant.remaining(siriData, goals: siriGoals, now: day(5))
        assert(left.calories == 1720 && left.protein == 115)
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day(5))!
        let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day(5))!
        let lunchBudget = Assistant.budget(siriData, goals: siriGoals, chain: "kfc", now: noon, calendar: calendar)!
        assert(lunchBudget.calories == 500 && lunchBudget.protein == 40 && lunchBudget.chains == ["kfc"])
        let dinnerBudget = Assistant.budget(siriData, goals: siriGoals, chain: "kfc", now: evening, calendar: calendar)!
        assert(dinnerBudget.calories == 1720 && dinnerBudget.protein == 115)
        var fullDay = siriData; fullDay.logs[dayKey(day(5))]! += [LogEntry(name: "Big", items: [Portion(food: steadyFood)], time: day(5))]
        assert(Assistant.budget(fullDay, goals: siriGoals, chain: "kfc", now: evening, calendar: calendar) == nil)
        assert(Assistant.fitsAnswer(restaurant: "KFC", query: nil, matches: [], caloriesLeft: -280) == "You've used today's calories, so nothing at KFC fits. You're 280 Cal over today's target.")
        let pair = [Portion(food: wrap), Portion(food: wrap), Portion(food: toast)]
        assert(Assistant.describe(pair) == "2 × Chicken wrap + Toast")
        let answer = Assistant.fitsAnswer(restaurant: "KFC", query: lunchBudget, matches: [MealMatch(items: [Portion(food: wrap)], total: Nutrition([Portion(food: wrap)]))], caloriesLeft: 1720)
        assert(answer == "At KFC, for up to 500 Cal with 40 g protein:\n• Chicken wrap: 480 Cal, 35 g protein")
        assert(Assistant.fitsAnswer(restaurant: "KFC", query: lunchBudget, matches: [], caloriesLeft: 1720) == "Nothing at KFC fits in 500 Cal.")
        // Siri's restaurant names match the menu.
        for id in Set(Assistant.nicknames.values) where !MenuRegion.allCases.contains(where: { !$0.chainPrefix.isEmpty && id.hasPrefix($0.chainPrefix) }) { assert(catalog.chains.contains { $0.id == id } || Food.supermarkets.contains(id), "unknown chain \(id)") }

        // Meal reminders: two weeks ahead, none for meals already logged, none in the past.
        let reminderNow = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day(5))!
        let planned = MealReminders.plan([(meal: .breakfast, minutes: 9 * 60), (meal: .lunch, minutes: 13 * 60), (meal: .dinner, minutes: 19 * 60)],
                                         logs: siriData.logs, now: reminderNow, calendar: calendar)
        assert(!planned.contains { $0.id == "reminder.breakfast.\(dayKey(day(5)))" })
        assert(!planned.contains { $0.id == "reminder.lunch.\(dayKey(day(5)))" })
        assert(planned.contains { $0.id == "reminder.dinner.\(dayKey(day(5)))" && calendar.component(.hour, from: $0.date) == 19 })
        assert(planned.count == 1 + 13 * 3 && planned.allSatisfy { $0.date > reminderNow })

        // Water reminders: spaced through the day, none once the day's target is reached, none in the past.
        let waterSchedule = MealReminders.WaterSchedule(from: 9 * 60, until: 19 * 60, everyHours: 2)
        assert(MealReminders.waterTimes(waterSchedule) == [540, 660, 780, 900, 1020, 1140])
        assert(MealReminders.waterTimes(.init(from: 20 * 60, until: 9 * 60, everyHours: 3)) == [20 * 60], "an end before the start still gives the start")
        let waterToday = dayKey(day(5)), waterNow = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day(5))!
        let waterOpen = MealReminders.waterPlan(waterSchedule, water: [:], target: 2000, now: waterNow, calendar: calendar)
        assert(waterOpen.filter { $0.id.contains(waterToday) }.map(\.slot) == [2, 3, 4, 5] && waterOpen.allSatisfy { $0.date > waterNow })
        assert(waterOpen.count == 4 + 13 * 6)
        let waterDone = MealReminders.waterPlan(waterSchedule, water: [waterToday: 2000], target: 2000, now: waterNow, calendar: calendar)
        assert(!waterDone.contains { $0.id.contains(waterToday) } && waterDone.count == 13 * 6, "a reached target drops only that day's reminders")
        assert(MealReminders.waterPlan(waterSchedule, water: [waterToday: 1500], target: 2000, now: waterNow, calendar: calendar).contains { $0.id.contains(waterToday) })
        let waterWords = (0..<6).map { MealReminders.waterMessage(on: day(0), slot: $0, calendar: calendar).title }
        assert(Set(waterWords).count == 6, "neighbouring water reminders differ")
        assert(MealReminders.waterMessage(on: day(0), slot: 0, calendar: calendar).title != MealReminders.waterMessage(on: day(1), slot: 0, calendar: calendar).title)
        // Meal and water reminders share iOS's 64-notification limit: the soonest are kept, and room is left for the weekly review.
        let bookedAll = MealReminders.bookings(meals: planned, water: waterOpen, calendar: calendar)
        assert(bookedAll.count == 64 && zip(bookedAll, bookedAll.dropFirst()).allSatisfy { $0.date <= $1.date } && bookedAll.first!.date > waterNow)
        assert(MealReminders.bookings(meals: planned, water: waterOpen, reserved: 1, calendar: calendar).count == 63)
        assert(MealReminders.bookings(meals: [], water: [], calendar: calendar).isEmpty)
        assert(bookedAll.contains { $0.thread == "water-reminders" } && bookedAll.contains { $0.thread == "meal-reminders" })
        let waterInputs = MealReminders.inputs(siriData, goals: siriGoals, now: noon, calendar: calendar)
        var waterLogged = siriData; waterLogged.water = [dayKey(noon): 500]
        assert(MealReminders.inputs(waterLogged, goals: siriGoals, now: noon, calendar: calendar) != waterInputs, "logging water rebooks")

        // Feature tips: paced, one at a time, never for what's in use, and an existing tester isn't made to wait.
        do {
            var tipCalendar = Calendar(identifier: .gregorian); tipCalendar.timeZone = TimeZone(identifier: "UTC")!
            let tipDay0 = tipCalendar.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 10))!
            func tipDay(_ n: Int) -> Date { tipCalendar.date(byAdding: .day, value: n, to: tipDay0)! }
            let all = Set(FeatureTip.allCases)
            func decide(_ state: FeatureTipState, day: Int, used: Set<FeatureTip> = [], logged: Int = 0, available: Set<FeatureTip>? = nil) -> FeatureTips.Decision {
                FeatureTips.decide(available: available ?? all, used: used, loggedDays: logged, state: state, now: tipDay(day), calendar: tipCalendar)
            }
            assert(decide(FeatureTipState(), day: 0).show == nil, "nothing before the first launch is noted")
            // A new person waits a day, then gets the first tip, which stays up rather than being replaced.
            var newcomer = FeatureTipState(firstSeen: tipDay(0))
            assert(decide(newcomer, day: 0).show == nil)
            let first = decide(newcomer, day: 1)
            assert(first.show == .describe && first.begins)
            newcomer = FeatureTips.apply(first, to: newcomer, now: tipDay(1))
            let carried = decide(newcomer, day: 2)
            assert(carried.show == .describe && !carried.begins)
            // Used, it finishes; the next waits out the quiet time, then arrives.
            let usedIt = decide(newcomer, day: 2, used: [.describe])
            assert(usedIt.finishing == [.describe] && usedIt.show == nil)
            newcomer = FeatureTips.apply(usedIt, to: newcomer, now: tipDay(2))
            assert(decide(newcomer, day: 3, used: [.describe]).show == nil)
            assert(decide(newcomer, day: 4, used: [.describe]).show == .scan)
            // Ignored for three days, a tip is retired and not offered again.
            let ignored = decide(newcomer.applyingShown(.scan, at: 4, tipDay), day: 7)
            assert(ignored.finishing == [.scan] && ignored.show == nil)
            // Dismissing finishes it and starts the quiet time.
            let dismissed = FeatureTips.finish(.scan, in: newcomer.applyingShown(.scan, at: 4, tipDay), now: tipDay(4))
            assert(decide(dismissed, day: 5).show == nil && decide(dismissed, day: 6).show == .water && !dismissed.finished.isEmpty)
            // An existing tester is shown one straight away, and tips for what they use or can't use are skipped.
            let tester = FeatureTipState(firstSeen: tipDay(0), existingUser: true)
            assert(decide(tester, day: 0, used: [.describe, .scan, .water]).show == .health)
            assert(decide(tester, day: 0, used: [.describe, .scan, .water], available: all.subtracting([.health])).show == .reminders)
            assert(decide(tester, day: 0, used: all).show == nil)
            // Tips that need some history wait for it.
            let lateOnly = all.subtracting([.describe, .scan, .water, .health, .reminders, .photo, .askLeanr, .widgets])
            assert(decide(tester, day: 0, logged: 0, available: lateOnly).show == nil)
            assert(decide(tester, day: 0, logged: 3, available: lateOnly).show == .plan && decide(tester, day: 0, logged: 7, available: lateOnly).show == .plan)
            assert(decide(tester, day: 0, logged: 6, available: Set([.checkIn])).show == nil && decide(tester, day: 0, logged: 7, available: Set([.checkIn])).show == .checkIn)
            // Saved state survives a round trip, and the first launch is only noted once.
            let tipDefaults = UserDefaults(suiteName: "tips.checks")!; tipDefaults.removePersistentDomain(forName: "tips.checks")
            FeatureTips.noteLaunch(onboardingCompleted: true, now: tipDay(0), defaults: tipDefaults)
            FeatureTips.noteLaunch(onboardingCompleted: false, now: tipDay(5), defaults: tipDefaults)
            assert(FeatureTips.load(tipDefaults).firstSeen == tipDay(0) && FeatureTips.load(tipDefaults).existingUser)
            FeatureTips.save(dismissed, tipDefaults)
            assert(FeatureTips.load(tipDefaults) == dismissed)
            FeatureTips.markUsed(.askLeanr, tipDefaults); FeatureTips.markUsed(.askLeanr, tipDefaults)
            assert(FeatureTips.marked(tipDefaults) == [.askLeanr])
            tipDefaults.removePersistentDomain(forName: "tips.checks")
            assert(FeatureTip.allCases.allSatisfy { !$0.title.isEmpty && !$0.detail.isEmpty && !$0.symbol.isEmpty })
        }

        // Calories burnt: days with nothing recorded aren't counted, and the recent average needs three days.
        let burnt = [dayKey(day(4)): 300.0, dayKey(day(3)): 500.0, dayKey(day(2)): 0, dayKey(day(5)): 900]
        let burntSummary = ActiveEnergy.summary(burnt, days: (0...5).map { dayKey(day($0)) })
        assert(burntSummary.countedDays == 3 && burntSummary.average == 1700.0 / 3 && burntSummary.best == 900 && burntSummary.total == 1700)
        assert(ActiveEnergy.summary([:], days: [dayKey(day(0))]).average == nil && ActiveEnergy.text(412.4) == "412" && ActiveEnergy.text(1250.6) == "1,251")
        assert(ActiveEnergy.recentAverage(burnt, before: day(6), calendar: calendar) == 1700.0 / 3, "today is left out, the fortnight before it is averaged")
        assert(ActiveEnergy.recentAverage(burnt, before: day(5), calendar: calendar) == nil, "two days isn't enough")
        assert(ActiveEnergy.recentAverage([dayKey(day(6)): 700, dayKey(day(4)): 300, dayKey(day(3)): 500, dayKey(day(2)): 100], before: day(6), calendar: calendar) == 300)

        // The reminders prompt: only after a few days away, only when nothing is on, and not again for a month.
        let promptNow = Date(), away = promptNow.addingTimeInterval(-4 * 24 * 3600), recent = promptNow.addingTimeInterval(-3600)
        func prompt(last: Date? = away, asked: Date? = nil, on: Bool = false, denied: Bool = false, choose: Bool = true) -> Bool {
            ReminderPrompt.shouldShow(now: promptNow, lastActive: last, lastAsked: asked, anyReminderOn: on, notificationsDenied: denied, canChoose: choose)
        }
        assert(prompt() && !prompt(last: nil) && !prompt(last: recent) && !prompt(on: true) && !prompt(denied: true) && !prompt(choose: false))
        assert(!prompt(asked: promptNow.addingTimeInterval(-5 * 24 * 3600)) && prompt(asked: promptNow.addingTimeInterval(-31 * 24 * 3600)))

        // The late-night reminder checks the whole day: any entry at all cancels it, while a logged meal cancels only its own.
        let night = [(meal: MealTime.dinner, minutes: 19 * 60), (meal: MealTime.snacks, minutes: 21 * 60 + 30)]
        let nightPlan = MealReminders.plan(night, logs: siriData.logs, now: reminderNow, calendar: calendar)
        assert(!nightPlan.contains { $0.id == "reminder.snacks.\(dayKey(day(5)))" }, "something was logged that day, so no late-night nudge")
        assert(nightPlan.contains { $0.id == "reminder.snacks.\(dayKey(day(6)))" && calendar.component(.hour, from: $0.date) == 21 && calendar.component(.minute, from: $0.date) == 30 })
        assert(MealReminders.meals == [.breakfast, .lunch, .dinner, .snacks] && MealReminders.title(.snacks) == "Late night" && MealReminders.defaultMinutes(.snacks) == 21 * 60 + 30)
        // Wording varies by day, repeats only after a full cycle, and is the same every time it's worked out.
        for meal in MealReminders.meals {
            let words = (0..<6).map { MealReminders.message(meal, on: calendar.date(byAdding: .day, value: $0, to: day(0))!, calendar: calendar) }
            assert(Set(words.map(\.body)).count == 6 && words.allSatisfy { !$0.title.isEmpty && !$0.body.isEmpty })
            assert(MealReminders.message(meal, on: day(0), calendar: calendar) == MealReminders.message(meal, on: day(0), calendar: calendar))
            assert(MealReminders.message(meal, on: day(0), calendar: calendar).title != MealReminders.message(meal, on: day(1), calendar: calendar).title)
        }
        assert(MealReminders.message(.snacks, on: day(0), calendar: calendar).body != MealReminders.message(.dinner, on: day(0), calendar: calendar).body)
        // Turning log reminders off (Premium locked) counts as a change, so the booked ones are cleared.
        assert(MealReminders.inputs(siriData, goals: siriGoals, now: noon, calendar: calendar, logReminders: false) != MealReminders.inputs(siriData, goals: siriGoals, now: noon, calendar: calendar))

        // Daylight saving: Melbourne's clocks go forward on 4 Oct 2026, and a 1:30 pm reminder stays at 1:30 pm.
        var victoria = Calendar(identifier: .gregorian); victoria.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        let changeover = victoria.date(from: DateComponents(year: 2026, month: 10, day: 3, hour: 20))!
        let dstPlan = MealReminders.plan([(meal: .lunch, minutes: 13 * 60 + 30)], logs: [:], now: changeover, calendar: victoria)
        assert(dstPlan.allSatisfy { victoria.component(.hour, from: $0.date) == 13 && victoria.component(.minute, from: $0.date) == 30 })
        // Reminders are rebooked when anything they depend on changes, and not for unrelated saves.
        let before = MealReminders.inputs(siriData, goals: siriGoals, now: noon, calendar: calendar)
        var trayOnly = siriData; trayOnly.tray = [Portion(food: toast)]
        assert(MealReminders.inputs(trayOnly, goals: siriGoals, now: noon, calendar: calendar) == before)
        var weighed = siriData; weighed.weights = [WeightEntry(date: noon, kg: 80)]
        assert(MealReminders.inputs(weighed, goals: siriGoals, now: noon, calendar: calendar) != before)
        var newTarget = siriGoals; newTarget.values["p"] = 170
        assert(MealReminders.inputs(siriData, goals: newTarget, now: noon, calendar: calendar) != before)
        var lunchLogged = siriData; lunchLogged.logs[dayKey(day(6))] = [LogEntry(name: "Wrap", items: [Portion(food: wrap)], time: day(6), mealTime: .lunch)]
        assert(MealReminders.inputs(lunchLogged, goals: siriGoals, now: noon, calendar: calendar) != before)

        // CSV exports: blanks for missing figures, quoting, and no spreadsheet formulas.
        assert(LogExport.field("Wrap, large") == "\"Wrap, large\"" && LogExport.field("Say \"hi\"") == "\"Say \"\"hi\"\"\"")
        assert(LogExport.field("=HYPERLINK(1)") == "'=HYPERLINK(1)" && LogExport.field("-5") == "-5")
        var csvData = AppData()
        let partial = Food(id: "p1", name: "Mystery, bowl", kj: 1000, cal: 240, p: 20, c: nil, f: 9, nut: ["fibre": 4])
        let plain = Food(id: "p2", name: "Apple", kj: 400, cal: 95, p: 0.5, c: 25, f: 0.3)
        csvData.logs[dayKey(day(1))] = [LogEntry(name: "Lunch", items: [Portion(food: partial, quantity: 2), Portion(food: plain)], time: day(1), mealTime: .lunch)]
        let itemRows = LogExport.items(csvData) { $0 == "mine" ? "My foods" : $0 }.components(separatedBy: "\r\n")
        assert(itemRows.count == 4 && itemRows[0].hasPrefix("Date,Time,Meal time,Meal,Food,Restaurant,Serving,Quantity,Calories,kJ,Protein (g),Carbs (g),Fat (g)"))
        assert(itemRows[1].hasPrefix("\(dayKey(day(1))),08:00,Lunch,Lunch,\"Mystery, bowl\",My foods,1 serving,2,480,2000,40,,18,"))
        let dayRows = LogExport.days(csvData).components(separatedBy: "\r\n")
        assert(dayRows.count == 3 && dayRows[1].hasPrefix("\(dayKey(day(1))),1,575,40.5,25,18.3,,,,8,"))
        assert(dayRows[1].contains(",Carbs; Fibre,") && dayRows[1].hasSuffix(",2200,150,,,,,,,,,,,,"))
        // A day where no food listed carbs exports a blank, not 0.
        var noCarbs = AppData(); noCarbs.logs[dayKey(day(2))] = [LogEntry(name: "Spud", items: [Portion(food: partial)], time: day(2))]
        assert(LogExport.days(noCarbs).components(separatedBy: "\r\n")[1].hasPrefix("\(dayKey(day(2))),1,240,20,,9,"))

        // Target calculator units: feet, inches and pounds round-trip through the stored cm and kg.
        assert(BodyUnits.feetInches(cm: 175) == (5, 8.9) && BodyUnits.feetInches(cm: 182.88) == (6, 0))
        assert(BodyUnits.feetInches(cm: 182.85) == (6, 0), "rounding to 72.0 in reads 6 ft 0 in, not 5 ft 12 in")
        assert(BodyUnits.heightText(cm: BodyUnits.cm(feet: 5, inches: 10), imperial: true) == "5 ft 10 in")
        assert(BodyUnits.heightText(cm: BodyUnits.cm(feet: 5, inches: 10), imperial: false) == "178 cm")
        assert(BodyUnits.pounds(kg: 75) == 165.3 && BodyUnits.pounds(kg: BodyUnits.kg(pounds: 165.3)) == 165.3)
        assert(BodyUnits.weightText(kg: BodyUnits.kg(pounds: 180), imperial: false) == "81.6 kg")
        for lb in stride(from: 80.0, through: 550, by: 0.1) { assert(BodyUnits.pounds(kg: BodyUnits.kg(pounds: lb.tenth)) == lb.tenth) }
        for tenths in 470...910 { let inch = Double(tenths) / 10; let h = BodyUnits.feetInches(cm: inch * BodyUnits.cmPerInch); assert(Double(h.feet) * 12 + h.inches == inch.tenth || abs(Double(h.feet) * 12 + h.inches - inch) < 0.001) }

        // Weekly review: averages over logged days only, protein days, weight trend and repeat meals.
        var week = AppData()
        for n in 0...1 { week.logs[dayKey(day(n))] = [LogEntry(name: "Wrap", items: [Portion(food: wrap)], time: day(n)), LogEntry(name: "wrap", items: [Portion(food: wrap)], time: day(n))] }
        week.logs[dayKey(day(2))] = [LogEntry(name: "Toast", items: [Portion(food: toast)], time: day(2))]
        week.logs[dayKey(day(8))] = [LogEntry(name: "Next week", items: [Portion(food: steadyFood)], time: day(8))]
        week.weights = [WeightEntry(date: day(-3), kg: 80), WeightEntry(date: day(5), kg: 79)]
        let review = WeeklyReview.make(week, goals: Goals(), ending: day(6), calendar: calendar)
        assert(review.loggedDays == 3 && review.averageCalories == 720 && abs(review.averageProtein! - 148.0 / 3) < 0.001)
        assert(review.calorieTarget == 2200 && review.proteinTarget == 150 && review.proteinDays == 0 && review.calorieDays == 3)
        assert(abs(review.weightChange! + 0.58389) < 0.0001 && review.topMeals == [WeeklyReview.Meal(name: "Wrap", count: 4)])
        assert(review.totalCalories == 2160 && review.totalCalorieTarget == 6600)
        assert(review.summary == "Logged 3 of 7 days · 2,160 Cal in total · avg 720 · protein target hit 0 days · trend −0.6 kg.")
        // Recently logged foods: newest first, each once, and nothing from before the window.
        let recentFoods = QuickLog.recentFoods(logs: week.logs, now: day(8), days: 30, calendar: calendar)
        assert(recentFoods.first?.id == steadyFood.id && Set(recentFoods.map { $0.chain + $0.name }).count == recentFoods.count)
        assert(QuickLog.recentFoods(logs: week.logs, now: day(60), days: 30, calendar: calendar).isEmpty)
        assert(WeeklyReview.make(AppData(), goals: Goals(), ending: day(6), calendar: calendar).summary == "Nothing logged this week yet.")
        let wednesday = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day(2))!
        assert(MealReminders.nextReview(after: wednesday, calendar: calendar) == calendar.date(bySettingHour: 22, minute: 0, second: 0, of: day(6)))
        let sundayNight = calendar.date(bySettingHour: 23, minute: 0, second: 0, of: day(6))!
        assert(MealReminders.nextReview(after: sundayNight, calendar: calendar) == calendar.date(bySettingHour: 22, minute: 0, second: 0, of: day(13)))
        // A chosen time counts with Premium; without it, the review stays at 10 pm.
        assert(MealReminders.nextReview(after: wednesday, minutes: 7 * 60 + 30, calendar: calendar) == calendar.date(bySettingHour: 7, minute: 30, second: 0, of: day(6)))
        UserDefaults.standard.set(7 * 60 + 30, forKey: MealReminders.weeklyTimeKey)
        assert(MealReminders.weeklyMinutes(unlocked: true) == 450 && MealReminders.weeklyMinutes(unlocked: false) == 1320)
        UserDefaults.standard.removeObject(forKey: MealReminders.weeklyTimeKey)
        assert(MealReminders.weeklyMinutes(unlocked: true) == 1320)

        // Menu updates: only a newer menu in a known format, with every item valid, replaces the one in use.
        assert(catalog.format == MenuUpdates.format && catalog.published != nil && catalog.revision != nil)
        assert(MenuUpdates.server?.scheme == "https" && MenuUpdates.server?.host == "dmfmrqvmwvabzkqgdbdw.supabase.co" && MenuUpdates.publishableKey.hasPrefix("sb_publishable_"))
        assert(MenuUpdates.url(.menu(.australia))?.absoluteString == "https://dmfmrqvmwvabzkqgdbdw.supabase.co/rest/v1/rpc/dataset?id=menu-AU")
        assert(MenuUpdates.versionURL(.survey)?.absoluteString == "https://dmfmrqvmwvabzkqgdbdw.supabase.co/rest/v1/datasets?id=eq.survey&select=revision,published")
        // Each dataset matches Scripts/supabase/leanrrr_data.py, and the Australian menu keeps the cache earlier versions wrote.
        assert(MenuRegion.allCases.map { FoodDataset.menu($0).id } == ["menu-AU", "menu-NZ", "menu-US", "menu-CA", "menu-GB", "menu-ZA", "menu-IN", "menu-SG", "menu-EG"])
        assert([FoodDataset.everyday, .survey, .supermarket(.australia), .supermarket(.unitedKingdom)].map(\.id) == ["generic", "survey", "supermarket", "supermarket-GB"])
        assert(FoodDataset.menu(.australia).cacheURL.lastPathComponent == "MenuData.json" && FoodDataset.survey.cacheURL.lastPathComponent == "survey.json")
        assert(Set(([FoodDataset.everyday, .survey] + MenuRegion.allCases.flatMap { [.menu($0), .supermarket($0)] }).map(\.cacheURL)).count == 2 + 2 * MenuRegion.allCases.count)
        var newer = catalog; newer.published = Date().formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        assert(MenuUpdates.acceptable(newer, over: catalog))
        // A date from the future, or one that isn't a date, never wins, and a menu carrying one can't block a real menu.
        assert(MenuUpdates.publishedDate(catalog.published) != nil && MenuUpdates.publishedDate("2026-11-16T03:04:05Z") != nil && MenuUpdates.publishedDate("zzz") == nil)
        var farFuture = catalog; farFuture.published = "2099-01-01T00:00:00.000Z"
        var notADate = catalog; notADate.published = "zzz"
        var undated = catalog; undated.published = nil
        assert(!MenuUpdates.acceptable(farFuture, over: catalog) && !MenuUpdates.acceptable(notADate, over: catalog) && !MenuUpdates.acceptable(undated, over: catalog))
        assert(!MenuUpdates.acceptable(farFuture, over: undated) && !MenuUpdates.acceptable(notADate, over: undated))
        assert(MenuUpdates.acceptable(newer, over: farFuture) && MenuUpdates.acceptable(newer, over: notADate) && MenuUpdates.acceptable(catalog, over: farFuture))
        assert(!MenuUpdates.acceptable(catalog, over: catalog))
        assert(!MenuUpdates.acceptable(catalog, over: newer))
        var future = newer; future.format = 2; assert(!MenuUpdates.acceptable(future, over: catalog))
        var orphan = newer; orphan.foods[0].chain = "nowhere"; assert(!MenuUpdates.acceptable(orphan, over: catalog))
        var twin = newer; twin.foods[1].id = twin.foods[0].id; assert(!MenuUpdates.acceptable(twin, over: catalog))
        var negativeMenu = newer; negativeMenu.foods[0].cal = -1; assert(!MenuUpdates.acceptable(negativeMenu, over: catalog))
        var shrunk = newer; shrunk.foods = Array(shrunk.foods.prefix(10)); assert(!MenuUpdates.acceptable(shrunk, over: catalog))
        let cachedMenu = root.appending(path: "cached-menu.json")
        try JSONEncoder().encode(newer).write(to: cachedMenu)
        assert(MenuUpdates.best(bundled: catalog, cachedAt: cachedMenu).published == newer.published)
        try JSONEncoder().encode(farFuture).write(to: cachedMenu)
        assert(MenuUpdates.best(bundled: catalog, cachedAt: cachedMenu).published == catalog.published)
        try Data("not json".utf8).write(to: cachedMenu)
        assert(MenuUpdates.best(bundled: catalog, cachedAt: cachedMenu).published == catalog.published)
        assert(MenuUpdates.best(bundled: catalog, cachedAt: root.appending(path: "missing.json")).published == catalog.published)

        // Everyday, survey and supermarket foods update the same way. A food list (no chains) only takes "generic" foods,
        // and a list can't stand in for a menu or the other way round.
        let appFolder = catalogURL.deletingLastPathComponent()
        let lists = FoodListVersion.bundled(appFolder.appending(path: "FoodLists.json"))
        assert(Set(lists.keys).isSuperset(of: ["generic", "survey", "supermarket"])
               && lists.keys.allSatisfy { ["generic", "survey", "supermarket"].contains($0) || $0.hasPrefix("supermarket-") } && lists.values.allSatisfy { $0.revision?.count == 16 && MenuUpdates.publishedDate($0.published) != nil })
        let listStore = AppStore(url: root.appending(path: "lists.json"), region: .australia, catalogURL: catalogURL, legacyURL: nil,
                                 everydayURL: appFolder.appending(path: "GenericFoods.json"), surveyURL: appFolder.appending(path: "SurveyFoods.json"),
                                 supermarketURL: appFolder.appending(path: "SupermarketFoods.json"), foodListsURL: appFolder.appending(path: "FoodLists.json"))
        guard let everydayInUse = listStore.foodsInUse(.everyday), let shopsInUse = listStore.foodsInUse(.supermarket(.australia)),
              listStore.foodsInUse(.survey) != nil, listStore.foodsInUse(.menu(.unitedStates)) == nil,
              listStore.foodsInUse(.menu(.australia))?.revision == catalog.revision else { fatalError("food lists in use") }
        assert(everydayInUse.chains.isEmpty && everydayInUse.revision == lists["generic"]?.revision && everydayInUse.published == lists["generic"]?.published)
        assert(shopsInUse.revision == lists["supermarket"]?.revision && !shopsInUse.chains.isEmpty)
        var newerEveryday = everydayInUse; newerEveryday.published = newer.published; newerEveryday.revision = "0123456789abcdef"
        assert(MenuUpdates.acceptable(newerEveryday, over: everydayInUse) && !MenuUpdates.acceptable(everydayInUse, over: newerEveryday))
        var chainedEveryday = newerEveryday; chainedEveryday.foods[0].chain = "mcd"; assert(!MenuUpdates.acceptable(chainedEveryday, over: everydayInUse))
        assert(!MenuUpdates.acceptable(newer, over: everydayInUse) && !MenuUpdates.acceptable(newerEveryday, over: catalog))
        var emptyEveryday = newerEveryday; emptyEveryday.foods = []; assert(!MenuUpdates.acceptable(emptyEveryday, over: MenuCatalog(chains: [], foods: [])))
        newerEveryday.foods[0].name = "Banana (updated)"
        listStore.useFoods(newerEveryday, for: .everyday)
        assert(listStore.everyday.contains { $0.name == "Banana (updated)" } && listStore.foodsInUse(.everyday)?.revision == "0123456789abcdef")
        // Another country's menu arriving late doesn't replace the one in use; leaving Australia drops supermarket updates.
        var usMenu = newer; usMenu.revision = "us"
        listStore.useFoods(usMenu, for: .menu(.unitedStates)); assert(listStore.catalog.revision == catalog.revision)
        assert(listStore.useRegion(.unitedKingdom, menuURL: appFolder.appending(path: "MenuData-GB.json")))
        assert(listStore.foodsInUse(.supermarket(.australia)) == nil && listStore.foodsInUse(.menu(.unitedKingdom)) != nil)
        listStore.useFoods(shopsInUse, for: .supermarket(.australia)); assert(listStore.supermarket.isEmpty)
        UserDefaults.standard.removeObject(forKey: MenuRegion.key)
        let cachedList = root.appending(path: "cached-list.json")
        try JSONEncoder().encode(newerEveryday).write(to: cachedList)
        assert(MenuUpdates.best(bundled: everydayInUse, cachedAt: cachedList).revision == "0123456789abcdef")
        assert(MenuUpdates.best(bundled: newerEveryday, cachedAt: cachedList).revision == "0123456789abcdef")

        // Undo and merging weights.
        let undoURL = root.appending(path: "undo.json")
        let undoStore = AppStore(url: undoURL, catalogURL: catalogURL, legacyURL: nil)
        assert(undoStore.log([Portion(food: steadyFood)], name: "Snack", date: day0))
        assert(undoStore.undo?.label == "Logged Snack")
        undoStore.undoLast()
        assert(undoStore.data.logs[dayKey(day0)]?.isEmpty ?? true && undoStore.undo == nil)
        assert(AppStore(url: undoURL, catalogURL: catalogURL, legacyURL: nil).data.logs[dayKey(day0)]?.isEmpty ?? true)
        assert(undoStore.change { $0.weights = [WeightEntry(date: day0, kg: 80)] } && undoStore.undo == nil)
        var other = AppData(); other.weights = [WeightEntry(date: day(1), kg: 79)]
        assert(AppStore.merged(undoStore.data, other).weightLog.count == 2)
        // Delivery estimate: by distance from the nearest restaurant of the chain.
        assert(Delivery.estimate(metres: 1_200) == .likely(metres: 1_200))
        assert(Delivery.estimate(metres: 6_500) == .maybe(metres: 6_500))
        assert(Delivery.estimate(metres: 9_000) == .tooFar && Delivery.estimate(metres: nil) == .tooFar)
        assert(!Delivery.tooFar.available && Delivery.maybe(metres: 6_000).available)
        assert(DeliveryApp.all.map(\.name) == ["Uber Eats", "DoorDash", "Menulog"])
        assert(DeliveryApp.all[0].search("Hungry Jack's")?.absoluteString == "https://www.ubereats.com/au/search?q=Hungry%20Jack's")
        assert(DeliveryApp.all[1].search("Hungry Jack's")?.absoluteString == "https://www.doordash.com/search/store/Hungry%20Jack's/")

        // Weights keep two decimal places, shown without trailing zeros.
        assert(81.75.hundredth == 81.75 && 81.754.hundredth == 81.75 && 81.756.hundredth == 81.76)
        assert(81.75.kgText == "81.75" && 82.4.kgText == "82.4" && 82.0.kgText == "82" && 81.756.hundredth.kgText == "81.76")

        // Pinned foods and the Log again widget.
        let pinURL = root.appending(path: "pins.json")
        let pinStore = AppStore(url: pinURL, catalogURL: catalogURL, legacyURL: nil)
        let zinger = pinStore.foods.first { $0.id == "kfc:zinger-burger" }!
        pinStore.togglePin(zinger)
        assert(pinStore.isPinned(zinger) && pinStore.pinnedFoods.map(\.id) == [zinger.id] && pinStore.notice == "Pinned Zinger Burger")
        assert(AppStore(url: pinURL, catalogURL: catalogURL, legacyURL: nil).isPinned(zinger))
        assert(pinStore.pinnedFoods[0].modifiers != nil, "a pinned menu item shows the current menu version")
        assert(pinStore.quickLogOptions().contains { $0.id == "pin:kfc:zinger-burger" && $0.lastLogged == nil && $0.calories == zinger.cal })
        assert(pinStore.logAgain("pin:kfc:zinger-burger") && !pinStore.logAgain("pin:missing") && !pinStore.logAgain("usual:nonsense"))
        let now = Date(), slot = MealTime.suggested(at: now)
        assert(pinStore.data.logs[dayKey(now)]?.last?.mealTime == slot)
        let afterLog = pinStore.quickLogOptions(now: now)
        assert(afterLog.first { $0.id == "pin:kfc:zinger-burger" }?.lastLogged == dayKey(now))
        assert(afterLog.contains { $0.id == "usual:\(slot.rawValue)" && $0.name == "Zinger Burger" && $0.lastLogged == dayKey(now) })
        var snapshot = WidgetCalories(target: 2000, dailyCalories: [:]); snapshot.quickLogOptions = afterLog
        assert(snapshot.quickLogs(at: now).first?.id == "usual:\(slot.rawValue)", "the usual meal for now comes first")
        assert(snapshot.quickLogs(at: now).filter { $0.name == "Zinger Burger" }.count == 1, "a pin that is also the usual meal shows once")
        assert(!pinStore.logAgain("usual:\(slot.rawValue)", at: now.addingTimeInterval(3)), "a double tap logs once")
        assert(pinStore.logAgain("usual:\(slot.rawValue)", at: now.addingTimeInterval(20)) && pinStore.data.logs[dayKey(now)]?.count == 2)
        let queuedAt = calendar.date(byAdding: .day, value: -1, to: calendar.date(bySettingHour: 12, minute: 30, second: 0, of: now)!)!
        assert(pinStore.applyQueuedQuickLogs([.init(option: "pin:kfc:zinger-burger", date: queuedAt), .init(option: "pin:gone", date: queuedAt)]) == 1)
        assert(pinStore.data.logs[dayKey(queuedAt)]?.last?.mealTime == .lunch, "a queued log keeps its own time")
        let queuedTwice = queuedAt.addingTimeInterval(3600)
        assert(pinStore.applyQueuedQuickLogs([.init(option: "pin:kfc:zinger-burger", date: queuedTwice), .init(option: "pin:kfc:zinger-burger", date: queuedTwice.addingTimeInterval(3))]) == 1,
               "a queued double tap logs once")
        assert(pinStore.data.logs[dayKey(queuedAt)]?.last?.time == queuedTwice, "a queued log is stamped with its tap")
        assert(["breakfast", "lunch", "dinner", "snacks"].allSatisfy { MealTime(rawValue: $0) != nil })
        for food in pinStore.foods.filter({ $0.chain == "kfc" }).prefix(AppStore.pinLimit) where !pinStore.isPinned(food) { pinStore.togglePin(food) }
        assert(pinStore.data.pinned?.count == AppStore.pinLimit)
        pinStore.togglePin(pinStore.foods.first { $0.chain == "hj" }!)
        assert(pinStore.data.pinned?.count == AppStore.pinLimit && pinStore.notice?.hasPrefix("You can pin up to") == true)
        pinStore.togglePin(zinger)
        assert(!pinStore.isPinned(zinger) && pinStore.notice == "Unpinned Zinger Burger")
        var pinsFromBackup = AppData(); pinsFromBackup.pinned = [zinger]
        assert(AppStore.merged(AppData(), pinsFromBackup).pinned?.map(\.id) == [zinger.id])
        // An imported backup can't switch sharing on; a food already shared here keeps its own figures (nothing new to upload),
        // and iCloud sync is untouched.
        var sharedInBackup = zinger; sharedInBackup.shared = true
        var sharingBackup = AppData(); sharingBackup.foods = [sharedInBackup]
        var unsharedHere = AppData(); unsharedHere.foods = [zinger]
        assert(AppStore.withoutNewSharing(sharingBackup, over: AppData()).foods.map(\.shared) == [nil])
        assert(AppStore.withoutNewSharing(sharingBackup, over: unsharedHere).foods.map(\.shared) == [nil])
        assert(AppStore.withoutNewSharing(sharingBackup, over: sharingBackup).foods.isEmpty)
        var editedShared = sharedInBackup; editedShared.kj = 1; editedShared.cal = 0.2; editedShared.shared = nil
        var editingBackup = AppData(); editingBackup.foods = [editedShared]
        assert(AppStore.merged(sharingBackup, AppStore.withoutNewSharing(editingBackup, over: sharingBackup)).foods == [sharedInBackup])
        assert(AppStore.merged(AppData(), sharingBackup).foods.map(\.shared) == [true])
        assert(pinStore.merge(sharingBackup, premium: true) && pinStore.data.foods.first { $0.id == zinger.id }?.shared == nil)

        // Saving a scanned product to My foods: rounded like the editor, and the same barcode updates rather than duplicates.
        let scanStore = AppStore(url: root.appending(path: "scans.json"), catalogURL: catalogURL, legacyURL: nil)
        var scanned = Food(name: "Greek yoghurt", kj: 123.456 * 4.184, cal: 123.456, p: 10.04, c: 5.55, f: 2.06, serve: "100 g")
        scanned.barcode = "9300601000017"
        let kept = scanStore.saveToMyFoods(scanned)!
        assert(kept.chain == "mine" && kept.cal == 123.5 && kept.p == 10 && scanStore.data.foods.count == 1)
        var rescanned = scanned; rescanned.id = UUID().uuidString; rescanned.name = "Greek yoghurt (new label)"; rescanned.barcode = "09300601000017"
        assert(scanStore.saveToMyFoods(rescanned)?.id == kept.id && scanStore.data.foods.count == 1 && scanStore.data.foods[0].name == "Greek yoghurt (new label)")
        assert(BarcodeLookup.match("9300601000017", in: scanStore.data.foods)?.id == kept.id)
        assert(QuickLog.lastQuantity(of: kept.id, logs: scanStore.data.logs) == nil)
        assert(scanStore.log([Portion(food: kept, quantity: 0.2)], name: kept.name, date: day0))
        assert(scanStore.log([Portion(food: kept, quantity: 0.35)], name: kept.name, date: day(2)))
        assert(QuickLog.lastQuantity(of: kept.id, logs: scanStore.data.logs) == 0.35, "the most recent amount is offered next time")

        // Saved meals can be edited in place (rename, add, remove), with undo, and never saved empty.
        let mealStore = AppStore(url: root.appending(path: "meals.json"), catalogURL: catalogURL, legacyURL: nil)
        let mealMain = mealStore.catalog.foods[0], mealSide = mealStore.catalog.foods[1]
        var saved = SavedMeal(name: "Lunch", items: [Portion(food: mealMain, quantity: 1), Portion(food: mealSide, quantity: 1)])
        assert(mealStore.change { $0.meals = [saved] })
        saved.name = "Light lunch"; saved.items.removeFirst(); saved.items[0].quantity = 2
        assert(mealStore.updateMeal(saved) && mealStore.data.meals.count == 1)
        assert(mealStore.data.meals[0].name == "Light lunch" && mealStore.data.meals[0].items.count == 1 && mealStore.data.meals[0].items[0].quantity == 2)
        var emptied = saved; emptied.items = []
        assert(!mealStore.updateMeal(emptied) && mealStore.data.meals[0].items.count == 1, "an empty meal isn't saved")
        assert(!mealStore.updateMeal(SavedMeal(name: "Other", items: saved.items)), "only existing meals are updated")
        mealStore.undoLast()
        assert(mealStore.data.meals[0].name == "Lunch" && mealStore.data.meals[0].items.count == 2)

        // A logged meal can be edited in place or moved to another day, with undo.
        let logStore = AppStore(url: root.appending(path: "logs-edit.json"), catalogURL: catalogURL, legacyURL: nil)
        assert(logStore.log([Portion(food: mealMain, quantity: 1)], name: "Lunch", date: day0, mealTime: .lunch))
        var logged = logStore.data.logs[dayKey(day0)]![0]
        logged.items.append(Portion(food: mealSide, quantity: 2)); logged.name = "Big lunch"
        assert(logStore.updateLog(logged, day: dayKey(day0), to: dayKey(day0)))
        assert(logStore.data.logs[dayKey(day0)]!.count == 1 && logStore.data.logs[dayKey(day0)]![0].items.count == 2)
        assert(logStore.updateLog(logged, day: dayKey(day0), to: dayKey(day(1))))
        assert(logStore.data.logs[dayKey(day0)]!.isEmpty && logStore.data.logs[dayKey(day(1))]!.map(\.name) == ["Big lunch"])
        assert(logStore.data.dayGoals[dayKey(day(1))] != nil, "a meal moved to a new day brings that day's targets")
        var emptyLog = logged; emptyLog.items = []
        assert(!logStore.updateLog(emptyLog, day: dayKey(day(1)), to: dayKey(day(1))), "an empty meal isn't saved")
        logStore.undoLast()
        assert(logStore.data.logs[dayKey(day0)]!.count == 1 && (logStore.data.logs[dayKey(day(1))] ?? []).isEmpty)

        // Weights read from Apple Health never go to iCloud, and come back from this device after a sync.
        var withHealth = AppData()
        withHealth.weights = [WeightEntry(date: day0, kg: 80), WeightEntry(date: day(1), kg: 79.5, healthID: UUID())]
        assert(withHealth.forICloud.weightLog.count == 1 && withHealth.forICloud.weightLog[0].healthID == nil)
        let fromCloud = withHealth.forICloud.keepingHealthWeights(from: withHealth)
        assert(fromCloud.weightLog.count == 2 && fromCloud.weightLog.contains { $0.healthID != nil })
        assert(AppData().keepingHealthWeights(from: AppData()).weights == nil)

        // Delete all my data: nothing saved survives, on disk or in memory, and there's no undo back to it.
        let eraseURL = root.appending(path: "erase.json")
        let eraseStore = AppStore(url: eraseURL, catalogURL: catalogURL, legacyURL: nil)
        assert(eraseStore.log([Portion(food: kept, quantity: 1)], name: kept.name, date: day0))
        func blank(_ data: AppData) -> Bool { data.logs.isEmpty && data.foods.isEmpty && data.meals.isEmpty && data.weightLog.isEmpty && data.tray.isEmpty && (data.pinned ?? []).isEmpty }
        assert(eraseStore.eraseEverything() && blank(eraseStore.data) && eraseStore.undo == nil)
        assert(blank(AppStore(url: eraseURL, catalogURL: catalogURL, legacyURL: nil).data))

        // The policies ship with a contact placeholder the app fills in, and the font licences ship beside them.
        let legal = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent().appending(path: "Legal")
        for name in ["PrivacyPolicy.md", "Terms.md", "ConsumerHealthData.md"] {
            let text = try String(contentsOf: legal.appending(path: name), encoding: .utf8)
            assert(text.contains("{{CONTACT}}") && text.contains("Effective "), "\(name) has its contact and date")
            // The device is a placeholder too, so an iPad isn't called an iPhone. Only the Apple Watch section names the iPhone.
            assert(text.contains("{{DEVICE}}") && text.components(separatedBy: "iPhone").count - 1 == (name == "PrivacyPolicy.md" ? 3 : 0), "\(name) names the device through its placeholder")
            // The in-app viewer shows headings, paragraphs and bullets only, so no tables.
            assert(!text.contains("| --- |"), "\(name) has no tables")
        }
        // Age categories from the App Store (Texas SB 2420): each range lands in one category, and only under 13 is kept out.
        assert(AgeCategory(lower: nil, upper: 12) == .under13 && AgeCategory(lower: 13, upper: 15) == .from13to15)
        assert(AgeCategory(lower: 16, upper: 17) == .from16to17 && AgeCategory(lower: 18, upper: nil) == .adult && AgeCategory(lower: nil, upper: nil) == nil)
        assert(AgeCategory(lower: 0, upper: 12) == .under13 && AgeCategory(lower: 21, upper: 25) == .adult)
        assert(AgeCategory.allCases.filter { !$0.meetsMinimumAge } == [.under13] && AgeCategory.gates == (13, 16, 18) && AgeCategory.gates.0 == AgeCategory.minimumAge)
        // Declining to share later never clears a category under 18 already given; an adult or unknown one is forgotten.
        assert(AgeCategory.keptAfterDeclining("under13") == "under13" && AgeCategory.keptAfterDeclining("from13to15") == "from13to15"
               && AgeCategory.keptAfterDeclining("from16to17") == "from16to17")
        assert(AgeCategory.keptAfterDeclining("adult") == "" && AgeCategory.keptAfterDeclining("") == "")
        // The health data policy names the rights Washington's My Health My Data Act requires and promises no selling.
        let health = try String(contentsOf: legal.appending(path: "ConsumerHealthData.md"), encoding: .utf8)
        assert(["45 days", "Appeal", "deleted", "Withdraw", "never sells"].allSatisfy(health.contains))
        for name in ["Apache-2.0.txt", "OFL-BebasNeue.txt"] { assert(FileManager.default.fileExists(atPath: legal.appending(path: name).path)) }

        // Everyday foods (USDA) are searchable and loggable, but never treated as a restaurant.
        let everydayURL = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent().appending(path: "GenericFoods.json")
        let everydayStore = AppStore(url: root.appending(path: "everyday.json"), catalogURL: catalogURL, legacyURL: nil, everydayURL: everydayURL)
        let everyday = everydayStore.everyday
        assert(everyday.count >= 150 && Set(everyday.map(\.id)).count == everyday.count && Set(everyday.map(\.name)).count == everyday.count)
        assert(everyday.allSatisfy { $0.isValid && $0.isEveryday && $0.id.hasPrefix("usda-") && $0.servingWeight != nil && $0.cal <= 1000 })
        let banana = everyday.first { $0.name == "Banana" }!, breast = everyday.first { $0.name == "Chicken breast, cooked" }!
        assert(abs(banana.cal - 105) < 1 && banana.serve == "1 medium (118 g)" && abs(breast.p - 31) < 0.1 && breast.serve == "100 g")
        assert(everyday.first { $0.name == "Beer" }?.mismatch == false)
        assert(breast.everydaySource?.absoluteString == "https://fdc.nal.usda.gov/food-details/171477/nutrients")
        assert(everydayStore.chainName(Food.everyday) == "Everyday foods")
        // The menu scanner reads and adds up from the same foods the app has, surveys included.
        let menuStore = AppStore(url: root.appending(path: "menu.json"), catalogURL: catalogURL, legacyURL: nil, everydayURL: everydayURL,
                                 surveyURL: everydayURL.deletingLastPathComponent().appending(path: "SurveyFoods.json"))
        MenuScanChecks.run(foods: menuStore.foods, chainNames: Dictionary(menuStore.catalog.chains.map { ($0.id, $0.name) }) { a, _ in a })
        // Everyday foods carry their own diet data, curated from what each food is rather than guessed from its name.
        assert(everyday.allSatisfy { $0.diet?.src == "curated" && ($0.diet?.vg != nil) == ($0.diet?.meat == []) }, "every everyday food has diet data")
        assert(everyday.allSatisfy { $0.diet?.vg != "vegan" || Set(($0.diet?.al ?? []) + ($0.diet?.may ?? [])).isDisjoint(with: ["milk", "egg"]) })
        let everydayNamed = Dictionary(everyday.map { ($0.name, $0) }) { a, _ in a }
        func fits(_ name: String, _ options: Set<DietOption>) -> Bool { DietFilter(options: options).allows(everydayNamed[name]!) }
        // A word in the name no longer stands for the whole list: a battered fish fillet isn't just fish, a parmigiana has crumbs and cheese.
        assert(DietInfo.guess("Battered fish fillet").al == ["fish"] && everydayNamed["Battered fish fillet"]!.diet?.al == nil)
        assert(!fits("Battered fish fillet", [.gluten]) && !fits("Chicken parmigiana (no pasta)", [.milk]) && !fits("Chicken parmigiana (no pasta)", [.gluten]))
        assert(everydayNamed["Omelette"]!.diet?.al == ["egg", "milk"] && !fits("Omelette", [.milk]) && fits("Omelette", [.vegetarian, .gluten]))
        assert(fits("Banana", [.vegan, .gluten, .peanut]) && fits("Chicken breast, cooked", [.noPork, .gluten, .milk]) && fits("Sweet potato, baked", [.gluten]))
        assert(!fits("Peanut butter", [.treenut]) && !fits("White bread", [.sesame]) && !fits("Bacon, cooked", [.noPork]) && !fits("Marshmallows", [.noBeef]))
        assert(!fits("Red wine", [.vegetarian]) && !fits("Beer", [.gluten]) && fits("Cheddar cheese", [.vegetarian, .gluten]) && !fits("Cheddar cheese", [.vegan]))
        assert(!fits("Hamburger, single patty", [.sesame]) && !fits("Beef sausage, cooked", [.noPork]) && fits("Italian dressing", [.vegetarian]))
        // The food's own data comes before the name: a banana marked with gluten is left out.
        var markedBanana = everydayNamed["Banana"]!; markedBanana.diet = DietInfo(meat: [], al: ["gluten"], vg: "vegan", src: "curated")
        assert(!DietFilter(options: [.gluten]).allows(markedBanana))
        // A copy saved in a log before foods carried diet data finds it again by ID.
        assert(DietInfo.everyday(from: everydayURL).count == everyday.count && DietInfo.everyday(from: everydayURL)[everydayNamed["Omelette"]!.id]?.al == ["egg", "milk"])
        // Where a name names an allergen or meat, the curated data has it too or leaves it unknown, apart from names where the word means something else.
        var nameOnly: [String] = []
        for food in everyday {
            let guessed = DietInfo.guess(food.name), info = food.diet!
            let missedAllergen = info.al.map { !Set(guessed.al ?? []).isSubset(of: Set($0 + (info.may ?? []))) } ?? false
            let missedMeat = info.meat.map { !Set(guessed.meat ?? []).isSubset(of: Set($0)) } ?? false
            if missedAllergen || missedMeat { nameOnly.append(food.name) }
        }
        // "weet" in sweet, "mince" and "steak" that aren't beef, "meat" that's chicken, plant milks and butters, and root beer.
        assert(nameOnly == ["Sweet potato, raw", "Sweet potato, baked", "Chicken mince, raw", "Turkey mince, raw", "Lamb mince, raw", "Soy milk",
                            "Almond milk, unsweetened", "Peanut butter", "Almond butter", "Applesauce, unsweetened", "Sweet corn, raw",
                            "Butternut pumpkin, baked", "Roast chicken, meat and skin", "Roast chicken, breast meat only", "Chicken, dark meat, roasted",
                            "Pork mince, cooked", "Tuna steak, cooked", "Butter beans", "Turkey, roasted, meat and skin", "Coconut milk, canned",
                            "Root beer", "Rice milk"], "\(nameOnly)")
        assert(everydayStore.foods.contains { $0.id == banana.id } && !everydayStore.orderFoods.contains { $0.isEveryday })
        let searched = FoodSearch.browse(everydayStore.foods, chainNames: [Food.everyday: "Everyday foods"], request: .init(search: "chicken breast", chain: Food.everyday))
        assert(Set(searched.map(\.name)) == ["Chicken breast, raw", "Chicken breast, cooked", "Chicken breast, skin on, roasted", "Roast chicken, breast meat only"])
        assert(MealSwaps.options(for: Portion(food: breast), foods: everydayStore.foods).isEmpty)
        assert(FoodSearch.browse(everydayStore.foods, chainNames: [:], request: .init(search: "banana")).first?.name == "Banana")
        // On the Best choices list your own foods always come first, even when a menu item matches more closely or ranks higher in the chosen order.
        let myBanana = Food(id: "my-banana", chain: "mine", name: "Banana smoothie bowl", kj: 2000, cal: 480, p: 2)
        let bananaFirst = FoodSearch.browse(everydayStore.foods + [myBanana], chainNames: [:], request: .init(search: "banana", mineFirst: true))
        assert(bananaFirst.first?.id == "my-banana" && bananaFirst.dropFirst().first?.name == "Banana")
        assert(FoodSearch.browse(everydayStore.foods + [myBanana], chainNames: [:], request: .init(sort: "protein", mineFirst: true)).first?.id == "my-banana")
        // Everywhere else (Siri, photo matching) the closest match still comes first.
        let bananaClosest = FoodSearch.browse(everydayStore.foods + [myBanana], chainNames: [:], request: .init(search: "banana"))
        assert(bananaClosest.first?.name == "Banana" && bananaClosest.contains { $0.id == "my-banana" })
        // "rice" finds rice itself before things made with it ("Rice pudding").
        let rice = FoodSearch.browse(everydayStore.foods, chainNames: [:], request: .init(search: "rice", chain: Food.everyday)).map(\.name)
        assert(rice.prefix(4).allSatisfy { !$0.hasPrefix("Rice ") } && rice.contains("Rice pudding") && everyday.count >= 330)

        // Photos and Visual Intelligence: what's seen is matched to Leanr's own foods, exactly, everyday foods first.
        let photoNames = Dictionary(everydayStore.catalog.chains.map { ($0.id, $0.name) }) { a, _ in a }.merging([Food.everyday: "Everyday foods"]) { a, _ in a }
        func seen(_ name: String, _ others: [String] = [], brand: String? = nil) -> [String] {
            MealPhoto.matches(for: SeenFood(name: name, alternatives: others, brand: brand, count: 1), in: everydayStore.foods, chainNames: photoNames).map(\.name)
        }
        assert(seen("banana").first == "Banana")
        assert(seen("rice").prefix(2).allSatisfy { $0.hasSuffix("rice, cooked") })
        assert(seen("rice").first == "White rice, cooked" && seen("chicken breast").first == "Chicken breast, cooked")
        assert(seen("egg").first == "Egg" && seen("potato").first == "Potato, baked")
        assert(seen("chicken leg", ["chicken drumstick"]) == ["Chicken drumstick, cooked"])
        assert(seen("chair").isEmpty && seen("bananna").isEmpty)
        // Apple's image classifier: its chain of labels becomes one food, and a dish's parts aren't foods of their own.
        func labels(_ pairs: [(String, Double)]) -> [VisionFoodLabels.Reading] { pairs.map { VisionFoodLabels.Reading(identifier: $0.0, confidence: $0.1) } }
        func visionNames(_ whole: [(String, Double)], tiles: [[(String, Double)]] = []) -> [String] {
            VisionFoodLabels.foods(whole: labels(whole), tiles: tiles.map(labels)).map(\.name)
        }
        assert(visionNames([("food", 0.89), ("hamburger", 0.89), ("meat", 0.89), ("seed", 0.08), ("sesame", 0.08), ("cheese", 0.07)]) == ["hamburger"])
        assert(visionNames([("food", 0.21), ("banana", 0.21), ("fruit", 0.21), ("pacifier", 0.13), ("toy", 0.13)]) == ["banana"])
        assert(visionNames([("food", 0.41), ("dessert", 0.34), ("baked_goods", 0.34), ("cake", 0.34), ("pancake", 0.34)]) == ["pancakes"])
        assert(visionNames([("food", 0.57), ("cake", 0.57), ("dessert", 0.57)]) == ["cake"])
        assert(visionNames([("food", 0.18), ("meat", 0.18), ("pepperoni", 0.18), ("cheese", 0.08), ("pizza", 0.06)]) == ["pepperoni pizza"])
        assert(visionNames([("food", 0.8), ("pizza", 0.8), ("cheese", 0.5), ("pepperoni", 0.4)]) == ["pizza"])
        assert(visionNames([("cookware", 0.71), ("food", 0.6), ("egg", 0.56), ("yolk", 0.56), ("fried_egg", 0.43)]) == ["egg, fried"])
        assert(visionNames([("food", 0.7), ("egg", 0.7), ("yolk", 0.7)]) == ["egg"])
        assert(visionNames([("dog", 0.9), ("animal", 0.9), ("food", 0.03)]).isEmpty && visionNames([("banana", 0.06)]).isEmpty)
        assert(visionNames([("tableware", 0.7), ("plate", 0.7)]).isEmpty)
        // A plate is read a part at a time: separate foods stay separate, the parts of the dish don't.
        assert(visionNames([("hamburger", 0.5)], tiles: [[("fries", 0.7)], [("soda", 0.5)], [("lettuce", 0.5)], [("banana", 0.2)]])
            == ["french fries", "hamburger", "cola"])
        assert(visionNames([], tiles: [[("banana", 0.8)], [("banana", 0.6)]]) == ["banana"])
        assert(VisionFoodLabels.foods(whole: labels([("hamburger", 0.9)])).allSatisfy { $0.count == 1 && $0.brand == nil })
        // Singular and plural are the same food: "strawberry" is Strawberries, not a smoothie with strawberry in its name.
        assert(seen("strawberry").first == "Strawberries" && seen("eggs").first == "Egg" && seen("tomatoes").first == "Tomato")
        assert(MealPhoto.stem("strawberries") == MealPhoto.stem("strawberry") && MealPhoto.stem("peas") != MealPhoto.stem("peach"))
        // Two engines: what both saw counts once, the classifier's foods lead, and a food only the model named is not
        // ticked when the classifier was sure of something else.
        func item(_ name: String, _ alternatives: [String] = [], count: Int = 1) -> SeenFood { SeenFood(name: name, alternatives: alternatives, brand: nil, count: count) }
        let plate = [(food: item("avocado"), score: 0.8), (food: item("broccoli"), score: 0.88), (food: item("carrot"), score: 0.92)]
        let merged = MealPhoto.merge(named: [item("strawberry")], classified: plate)
        assert(merged.engine == .both && merged.foods.map(\.name) == ["avocado", "broccoli", "carrot", "strawberry"])
        assert(merged.foods.prefix(3).allSatisfy(\.agreed) && merged.foods.last?.agreed == false)
        let agreed = MealPhoto.merge(named: [item("burger", count: 2)], classified: [(food: item("hamburger", ["cheeseburger"]), score: 0.9)])
        assert(agreed.foods.count == 1 && agreed.foods[0].count == 2 && agreed.foods[0].agreed)
        let unsure = MealPhoto.merge(named: [item("rice")], classified: [(food: item("banana"), score: 0.2)])
        assert(unsure.foods.count == 2 && unsure.foods.allSatisfy(\.agreed))
        // A bowl read as "soup" by the classifier alone is listed but not ticked; Apple Intelligence agreeing ticks it.
        let soupOnly = MealPhoto.merge(named: [], classified: [(food: item("soup"), score: 0.7)])
        assert(soupOnly.foods.count == 1 && !soupOnly.foods[0].agreed && soupOnly.foods[0].reason != nil)
        assert(MealPhoto.merge(named: [item("soup")], classified: [(food: item("soup"), score: 0.7)]).foods[0].agreed)
        assert(MealPhoto.merge(named: [], classified: plate).engine == .imageRecognition && MealPhoto.merge(named: [item("rice")], classified: []).engine == .appleIntelligence)
        assert(ticked("strawberry") != nil && ticked("rice") != nil)
        var untrusted = item("strawberry"); untrusted.agreed = false
        assert(MealPhoto.preselected(from: MealPhoto.matches(for: untrusted, in: everydayStore.foods, chainNames: photoNames), for: untrusted, chainNames: photoNames) == nil)
        // Survey foods widen search and photo matching, but are never suggested and dietary needs leave them out.
        let surveyURL = everydayURL.deletingLastPathComponent().appending(path: "SurveyFoods.json")
        let surveyStore = AppStore(url: root.appending(path: "survey.json"), catalogURL: catalogURL, legacyURL: nil, everydayURL: everydayURL, surveyURL: surveyURL)
        assert(surveyStore.survey.count > 5000 && surveyStore.suggestibleEveryday.count == surveyStore.everyday.count)
        assert(Set(surveyStore.survey.map(\.id)).isDisjoint(with: surveyStore.everyday.map(\.id)) && surveyStore.foods.count == everydayStore.foods.count + surveyStore.survey.count)
        assert(surveyStore.survey.allSatisfy { !DietFilter(raw: "vegetarian").allows($0) })
        // Leanr's own everyday foods rank ahead of survey foods: "salad" is a plain garden salad, not a bean salad.
        assert(MealPhoto.matches(for: item("salad"), in: surveyStore.foods, chainNames: photoNames).first?.name == "Garden salad, no dressing")
        assert(MealPhoto.matches(for: item("tofu"), in: surveyStore.foods, chainNames: photoNames).first?.isSurvey == false)
        // Nearly every label looks up a food that exists, so a recognised "banana" can't turn up empty-handed.
        let unmatched = VisionFoodLabels.names.filter { _, words in
            MealPhoto.matches(for: SeenFood(name: words[0], alternatives: Array(words.dropFirst()), brand: nil, count: 1),
                              in: surveyStore.foods, chainNames: photoNames).isEmpty
        }.keys.sorted()
        // These dishes have no everyday food yet: the row says so and offers a search.
        assert(unmatched.isEmpty)
        // Only everyday foods, or the restaurant a visible brand names, are ticked by default.
        func ticked(_ name: String, _ others: [String] = [], brand: String? = nil) -> Food? {
            let item = SeenFood(name: name, alternatives: others, brand: brand, count: 1)
            return MealPhoto.preselected(from: MealPhoto.matches(for: item, in: everydayStore.foods, chainNames: photoNames), for: item, chainNames: photoNames)
        }
        assert(MealPhoto.chain(for: "Macca's", chainNames: photoNames) == "mcd" && MealPhoto.chain(for: "McDonald's", chainNames: photoNames) == "mcd"
            && MealPhoto.chain(for: "Burger King", chainNames: photoNames) == "hj" && MealPhoto.chain(for: "Guzman y Gomez", chainNames: photoNames) == "gyg"
            && MealPhoto.chain(for: "", chainNames: photoNames) == nil && MealPhoto.chain(for: "Acme Burgers", chainNames: photoNames) == nil)
        assert(ticked("banana")?.isEveryday == true)
        assert(ticked("Big Mac") == nil && !seen("Big Mac").isEmpty)
        assert(ticked("Big Mac", brand: "McDonald's")?.name == "Big Mac" && ticked("Big Mac", brand: "McDonald's")?.isEveryday == false)
        assert(ticked("fries")?.isEveryday != false)
        assert(seen("Big Mac", brand: "McDonald's").first == "Big Mac" && seen("fries", brand: "macca's").first?.contains("Fries") == true)
        // At a McDonald's, a Big Mac with no logo in the photo is ranked and ticked as McDonald's; a banana stays everyday.
        let photoBigMac = item("Big Mac")
        let atMaccas = MealPhoto.matches(for: photoBigMac, in: everydayStore.foods, chainNames: photoNames, nearby: "mcd")
        assert(MealPhoto.preselected(from: atMaccas, for: photoBigMac, chainNames: photoNames, nearby: "mcd")?.chain == "mcd")
        let photoBanana = item("banana")
        let bananaPick = MealPhoto.preselected(from: MealPhoto.matches(for: photoBanana, in: everydayStore.foods, chainNames: photoNames, nearby: "mcd"),
                                               for: photoBanana, chainNames: photoNames, nearby: "mcd")
        assert(bananaPick?.isEveryday == true)
        // Portion sizes scale everyday and your own foods; a restaurant item is already one size.
        let maccasItem = everydayStore.foods.first { $0.chain == "mcd" }!
        assert(PortionSize.applies(to: bananaPick!) && !PortionSize.applies(to: maccasItem) && PortionSize.large.factor > PortionSize.small.factor)
        // Photo corrections are remembered per item seen, under the singular or plural name, and the oldest go past the limit.
        let fries = SeenFood(name: "Fries", brand: nil, count: 2)
        let remembered = PhotoMemory.remembering([(seen: fries, food: maccasItem, quantity: 3)], in: [:])
        assert(PhotoMemory.choice(for: item("fry"), in: remembered)?.foodID == maccasItem.id && PhotoMemory.choice(for: fries, in: remembered)?.perItem == 1.5)
        assert(PhotoMemory.choice(for: item("chips"), in: remembered) == nil)
        var manyChoices: [String: PhotoMemory.Choice] = [:]
        for n in 0..<PhotoMemory.limit { manyChoices["food \(n)"] = PhotoMemory.Choice(foodID: "x", perItem: 1, used: Date(timeIntervalSince1970: Double(n + 10))) }
        let trimmedChoices = PhotoMemory.remembering([(seen: fries, food: maccasItem, quantity: 3)], in: manyChoices)
        assert(trimmedChoices.count == PhotoMemory.limit && trimmedChoices["food 0"] == nil && trimmedChoices["fry"] != nil)
        let visual = Assistant.visualMatches(labels: ["Food", "Fruit", "Banana"], foods: everydayStore.foods, chainNames: photoNames)
        assert(visual.first?.name == "Banana" && Set(visual.map(\.id)).count == visual.count && visual.count <= 10)
        assert(Assistant.visualSearchText(["Food", "Banana"]) == "Banana" && Assistant.visualSearchText(["Food"]) == "Food")
        assert(Assistant.macrosAnswer(banana, place: "Everyday foods") == "Banana (1 medium (118 g)) from Everyday foods has 105 Cal, 1.3 g protein, 27 g carbs and 0.4 g fat.")
        assert(FoodSearch.startsWith("Chicken breast, raw", ["chicken", "bre"]) && !FoodSearch.startsWith("Raw chicken", ["chicken"]))

        // Widget text: protein turns green at its goal, carbs and fat turn orange once over their target.
        assert(TargetStatus.of("p", value: 149.9, target: 150) == .none && TargetStatus.of("p", value: 150, target: 150) == .reached)
        assert(TargetStatus.of("p", value: 149.96, target: 150) == .reached, "shown as 150, so it's reached")
        assert(TargetStatus.of("p", value: 220, target: 150) == .reached)
        assert(TargetStatus.of("c", value: 250, target: 250) == .none && TargetStatus.of("c", value: 250.04, target: 250) == .none)
        assert(TargetStatus.of("c", value: 251, target: 250) == .over && TargetStatus.of("f", value: 70.5, target: 70) == .over)
        assert(TargetStatus.of("f", value: 10, target: 70) == .none && TargetStatus.of("p", value: 0, target: 150) == .none)
        assert(TargetStatus.of("p", value: 200, target: nil) == .none && TargetStatus.of("p", value: 200, target: 0) == .none)
        assert(TargetStatus.of("fibre", value: 99, target: 30) == .none && TargetStatus.of("sodium", value: 5000, target: 2000) == .none)
        assert(TargetStatus.none.colour == nil && TargetStatus.reached.colour != nil && TargetStatus.over.colour != nil)
        assert(TargetStatus.reached.spoken.contains("reached") && TargetStatus.over.spoken.contains("Over") && TargetStatus.none.spoken.isEmpty)

        // Premium: only Leanr's own subscriptions count, until they end, and never once refunded.
        let soon = Date().addingTimeInterval(3600), earlier = Date().addingTimeInterval(-3600), premiumNow = Date()
        assert(PremiumAccess.isActive(productID: PremiumAccess.monthly, expires: soon, revoked: false, now: premiumNow))
        assert(PremiumAccess.isActive(productID: PremiumAccess.yearly, expires: nil, revoked: false, now: premiumNow))
        assert(!PremiumAccess.isActive(productID: PremiumAccess.monthly, expires: earlier, revoked: false, now: premiumNow))
        assert(!PremiumAccess.isActive(productID: PremiumAccess.monthly, expires: soon, revoked: true, now: premiumNow))
        assert(!PremiumAccess.isActive(productID: "com.example.other", expires: soon, revoked: false, now: premiumNow))
        // Gym packs: the pack's own product, or Even Leanrrr bought with that gym's offer code.
        assert(PartnerPacks.pack(productID: "com.isaiahgraham.MacroMenu.pack.sunshine", codeOffer: nil, revoked: false) == "sunshine")
        assert(PartnerPacks.pack(productID: "com.isaiahgraham.MacroMenu.pack.revved", codeOffer: nil, revoked: true) == nil)
        assert(PartnerPacks.pack(productID: PremiumAccess.lifetime, codeOffer: "Revo Fitness 50%", revoked: false) == "revved")
        assert(PartnerPacks.pack(productID: PremiumAccess.lifetime, codeOffer: "Anytime Fitness 50%", revoked: false) == "anytime")
        assert(PartnerPacks.pack(productID: PremiumAccess.lifetime, codeOffer: "Sanctuary Lakes 50%", revoked: false) == "sanctuary")
        assert(PartnerPacks.pack(productID: "com.isaiahgraham.MacroMenu.pack.sanctuary", codeOffer: nil, revoked: false) == "sanctuary")
        assert(PartnerPacks.pack(productID: PremiumAccess.lifetime, codeOffer: "Friends lifetime free", revoked: false) == nil)
        assert(PartnerPacks.pack(productID: PremiumAccess.lifetime, codeOffer: nil, revoked: false) == nil)
        assert(PartnerPacks.pack(productID: "com.example.other", codeOffer: "Sunshine Fitness 50%", revoked: false) == nil)
        assert(PremiumAccess.subscriptionIDs == [PremiumAccess.yearly, PremiumAccess.monthly, PremiumAccess.weekly])
        assert(PremiumAccess.productIDs == PremiumAccess.subscriptionIDs + [PremiumAccess.lifetime])
        assert(PremiumAccess.isActive(productID: PremiumAccess.lifetime, expires: nil, revoked: false, now: premiumNow))
        assert(!PremiumAccess.isActive(productID: PremiumAccess.lifetime, expires: nil, revoked: true, now: premiumNow))
        let lifetimeEntitlement = PremiumAccess.Entitlement(productID: PremiumAccess.lifetime, expires: nil, renews: nil)
        assert(PremiumAccess.isRemembered(lifetimeEntitlement, now: premiumNow))
        assert(PremiumAccess.statusText(lifetimeEntitlement) == "Lifetime")
        assert(PremiumAccess.isActive(productID: PremiumAccess.weekly, expires: soon, revoked: false, now: premiumNow))
        // A remembered subscription is trusted a few days past its end (renewals land late), not forever.
        let ended = PremiumAccess.Entitlement(productID: PremiumAccess.monthly, expires: premiumNow.addingTimeInterval(-86400), renews: true)
        assert(PremiumAccess.isRemembered(ended, now: premiumNow))
        assert(!PremiumAccess.isRemembered(PremiumAccess.Entitlement(productID: PremiumAccess.monthly, expires: premiumNow.addingTimeInterval(-5 * 86400), renews: nil), now: premiumNow))
        assert(!PremiumAccess.isRemembered(nil, now: premiumNow))
        assert(!PremiumAccess.isRemembered(PremiumAccess.Entitlement(productID: "other", expires: nil, renews: nil), now: premiumNow))
        let monthlyEntitlement = PremiumAccess.Entitlement(productID: PremiumAccess.monthly, expires: premiumNow.addingTimeInterval(86400 * 20), renews: true)
        let yearlyEntitlement = PremiumAccess.Entitlement(productID: PremiumAccess.yearly, expires: premiumNow.addingTimeInterval(86400 * 300), renews: true)
        assert(PremiumAccess.best([monthlyEntitlement, yearlyEntitlement]) == yearlyEntitlement && PremiumAccess.best([]) == nil)
        assert(PremiumAccess.best([yearlyEntitlement, lifetimeEntitlement]) == lifetimeEntitlement)
        let premiumDefaults = UserDefaults(suiteName: "leanr.checks.premium.\(UUID().uuidString)")!
        assert(PremiumAccess.load(from: premiumDefaults) == nil)
        PremiumAccess.save(monthlyEntitlement, to: premiumDefaults)
        assert(PremiumAccess.load(from: premiumDefaults) == monthlyEntitlement)
        PremiumAccess.save(nil, to: premiumDefaults)
        assert(PremiumAccess.load(from: premiumDefaults) == nil)
        assert(PremiumAccess.statusText(nil) == "Active" && PremiumAccess.statusText(PremiumAccess.Entitlement(productID: PremiumAccess.yearly, expires: nil, renews: nil)) == "Active")
        assert(PremiumAccess.statusText(monthlyEntitlement).hasPrefix("Renews ") && PremiumAccess.statusText(.init(productID: PremiumAccess.monthly, expires: soon, renews: false)).hasPrefix("Ends "))
        assert(PremiumAccess.statusText(.init(productID: PremiumAccess.yearly, expires: soon, renews: true, trial: true)).hasPrefix("Free trial ends "))
        assert(PremiumAccess.statusText(.init(productID: PremiumAccess.yearly, expires: soon, renews: false, trial: true)) .hasSuffix(soon.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "en_AU")))))

        // Trial reminder: day 5 of a week-long trial at 10 am, two days before it ends, and only while it will turn into a paid plan.
        var trialCalendar = Calendar(identifier: .gregorian)
        trialCalendar.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        let trialStart = trialCalendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 23, minute: 30))!
        let trialEnds = trialCalendar.date(byAdding: .day, value: 7, to: trialStart)!
        let trialEntitlement = PremiumAccess.Entitlement(productID: PremiumAccess.yearly, expires: trialEnds, renews: true, trial: true)
        let trialFire = TrialReminder.fireDate(for: trialEntitlement, now: trialStart, calendar: trialCalendar)!
        let fireParts = trialCalendar.dateComponents([.day, .hour, .minute], from: trialFire)
        assert(fireParts.day == 8 && fireParts.hour == 10 && fireParts.minute == 0, "\(fireParts)")   // started 3 Dec late, reminded 8 Dec 10 am
        assert(trialEnds.timeIntervalSince(trialFire) > 24 * 3600)   // still time to cancel before Apple's 24-hour cutoff
        // Renewal unknown still reminds; set not to renew, not a trial, Lifetime, no end date, or already past: no reminder.
        assert(TrialReminder.fireDate(for: .init(productID: PremiumAccess.weekly, expires: trialEnds, renews: nil, trial: true), now: trialStart, calendar: trialCalendar) != nil)
        assert(TrialReminder.fireDate(for: .init(productID: PremiumAccess.yearly, expires: trialEnds, renews: false, trial: true), now: trialStart, calendar: trialCalendar) == nil)
        assert(TrialReminder.fireDate(for: .init(productID: PremiumAccess.yearly, expires: trialEnds, renews: true, trial: false), now: trialStart, calendar: trialCalendar) == nil)
        assert(TrialReminder.fireDate(for: .init(productID: PremiumAccess.yearly, expires: trialEnds, renews: true, trial: nil), now: trialStart, calendar: trialCalendar) == nil)
        assert(TrialReminder.fireDate(for: .init(productID: PremiumAccess.lifetime, expires: trialEnds, renews: true, trial: true), now: trialStart, calendar: trialCalendar) == nil)
        assert(TrialReminder.fireDate(for: .init(productID: PremiumAccess.yearly, expires: nil, renews: true, trial: true), now: trialStart, calendar: trialCalendar) == nil)
        assert(TrialReminder.fireDate(for: trialEntitlement, now: trialFire.addingTimeInterval(60), calendar: trialCalendar) == nil)
        assert(TrialReminder.fireDate(for: nil, now: trialStart, calendar: trialCalendar) == nil)
        // The wording names the price when the App Store gave one, and how to cancel either way.
        let withPrice = TrialReminder.body(price: "A$35.00/year", ends: trialEnds)
        assert(withPrice.contains("A$35.00/year") && withPrice.contains("cancel"), withPrice)
        assert(!TrialReminder.body(price: nil, ends: trialEnds).contains(" at ") && TrialReminder.body(price: nil, ends: trialEnds).contains("cancel"))
        assert(!TrialReminder.id.hasPrefix("reminder."))   // MealReminders clears everything under "reminder."

        // Adaptive targets: weekly, toward maintenance plus the pace, at most 150 Cal a step, small gaps left alone.
        assert(AdaptiveTargets.isDue(lastCheck: nil, now: trialStart))
        assert(!AdaptiveTargets.isDue(lastCheck: trialStart.addingTimeInterval(-6 * 86400), now: trialStart))
        assert(AdaptiveTargets.isDue(lastCheck: trialStart.addingTimeInterval(-7 * 86400), now: trialStart))
        assert(AdaptiveTargets.proposal(current: 2200, maintenance: 2600, adjustment: -550) == 2050)   // goal 2050, one step
        assert(AdaptiveTargets.proposal(current: 1800, maintenance: 2600, adjustment: -550) == 1950)   // capped at +150
        assert(AdaptiveTargets.proposal(current: 2400, maintenance: 2600, adjustment: -550) == 2250)   // capped at -150
        assert(AdaptiveTargets.proposal(current: 2070, maintenance: 2600, adjustment: -550) == nil)    // within 50
        assert(AdaptiveTargets.proposal(current: 1230, maintenance: 1800, adjustment: -1100) == nil)   // never under 1,200
        assert(AdaptiveTargets.proposal(current: 1300, maintenance: 1800, adjustment: -1100) == 1200)
        assert(AdaptiveTargets.proposal(current: 2000, maintenance: .nan, adjustment: 0) == nil)
        // The calculator's Goal wins; otherwise a saved pace; otherwise the gap a hand-set target already has.
        assert(AdaptiveTargets.pace(calculator: -550, saved: -300, current: 1800, maintenance: 2300) == (-550, false))
        assert(AdaptiveTargets.pace(calculator: nil, saved: -300, current: 1800, maintenance: 2300) == (-300, false))
        assert(AdaptiveTargets.pace(calculator: nil, saved: nil, current: 1800, maintenance: 2310) == (-500, true))
        assert(AdaptiveTargets.pace(calculator: nil, saved: nil, current: 1000, maintenance: 3000) == (-1100, true))  // capped at 1 kg a week
        // A hand-set 1,800 against 2,300 maintenance stays put instead of climbing to maintenance.
        assert(AdaptiveTargets.proposal(current: 1800, maintenance: 2300, adjustment: -500) == nil)
        // The calorie floor: deficits stop at 1,200, maintenance and surpluses are left alone.
        assert(CalorieFloor.target(maintenance: 1584, adjustment: -1100) == 1200)
        assert(CalorieFloor.holds(maintenance: 1584, adjustment: -1100))
        assert(CalorieFloor.target(maintenance: 2600, adjustment: -1100) == 1500)
        assert(!CalorieFloor.holds(maintenance: 2600, adjustment: -1100))
        assert(CalorieFloor.target(maintenance: 1100, adjustment: -275) == 1100)   // already under: not raised
        assert(CalorieFloor.target(maintenance: 1100, adjustment: 0) == 1100)
        assert(CalorieFloor.target(maintenance: 1500, adjustment: 550) == 2050)
        let adapted = AdaptiveTargets.values(["cal": 2200, "p": 150, "c": 250, "f": 60], calories: 2000)
        assert(adapted == ["cal": 2000, "p": 150, "c": 200, "f": 60], "\(adapted)")   // carbs take the 200 Cal
        assert(AdaptiveTargets.values(["cal": 2200, "p": 150], calories: 2000) == ["cal": 2000, "p": 150])

        // Menu change alerts: pinned or saved foods that changed by 20 Cal / 3 g protein or left the menu; others ignored.
        let alertWrap = Food(id: "kfc:wrap", chain: "kfc", name: "Twister", kj: 1500, cal: 400, p: 20)
        let alertBurger = Food(id: "kfc:burger", chain: "kfc", name: "Zinger", kj: 2000, cal: 500, p: 30)
        let alertChips = Food(id: "kfc:chips", chain: "kfc", name: "Chips", kj: 1200, cal: 300, p: 4)
        let oldMenu = MenuCatalog(chains: [], foods: [alertWrap, alertBurger, alertChips])
        var alertWrapNow = alertWrap; alertWrapNow.cal = 450
        var alertChipsNow = alertChips; alertChipsNow.cal = 310   // under the threshold
        let newMenu = MenuCatalog(chains: [], foods: [alertWrapNow, alertChipsNow])
        let own = Food(id: "mine-9", name: "My shake", kj: 800, cal: 190, p: 30)
        let menuChanges = MenuChangeAlerts.changes(watched: [alertWrap, alertBurger, alertChips, own, alertWrap], old: oldMenu, new: newMenu)
        assert(menuChanges == [MenuChangeAlerts.Change(name: "Twister", kind: .changed(oldCal: 400, newCal: 450)), MenuChangeAlerts.Change(name: "Zinger", kind: .removed)], "\(menuChanges)")
        assert(MenuChangeAlerts.message([])  == nil)
        assert(MenuChangeAlerts.message([menuChanges[1]])!.title.contains("Zinger"))
        assert(MenuChangeAlerts.message([menuChanges[0]])!.body.contains("450"))
        assert(MenuChangeAlerts.message(menuChanges)!.title.hasPrefix("2 "))

        // Travel mode: switch on arriving somewhere with menus, back on getting home, and never on a repeat sighting.
        assert(TravelMode.action(current: .australia, country: "NZ", lastCountry: "AU", home: nil) == .switchTo(.newZealand))
        assert(TravelMode.action(current: .newZealand, country: "NZ", lastCountry: "NZ", home: .australia) == .none)
        assert(TravelMode.action(current: .newZealand, country: "au", lastCountry: "NZ", home: .australia) == .returnHome(.australia))
        assert(TravelMode.action(current: .australia, country: "FR", lastCountry: "AU", home: nil) == .none)     // no French menus
        assert(TravelMode.action(current: .unitedStates, country: "AU", lastCountry: "AU", home: nil) == .none)  // browsing US menus from home
        assert(TravelMode.action(current: .australia, country: nil, lastCountry: nil, home: nil) == .none)
        // First check after switching travel mode on: in the phone's own country, hand-picked menus stay.
        assert(TravelMode.action(current: .unitedStates, country: "AU", lastCountry: nil, home: nil, deviceCountry: "AU") == .none)
        // ...but switching it on while already overseas does switch.
        assert(TravelMode.action(current: .australia, country: "NZ", lastCountry: nil, home: nil, deviceCountry: "AU") == .switchTo(.newZealand))

        // "Log banana in Leanr": an exact name wins alone, an amount in grams uses the serving weight, bad amounts are refused.
        let spokenNames = Dictionary(everydayStore.catalog.chains.map { ($0.id, $0.name) }) { a, _ in a }.merging([Food.everyday: "Everyday foods"]) { a, _ in a }
        let spokenBanana = Assistant.spokenMatches(everydayStore.foods, query: "banana", chainNames: spokenNames)
        assert(spokenBanana.map(\.name) == ["Banana"], "\(spokenBanana.map(\.name))")
        assert(Assistant.spokenMatches(everydayStore.foods, query: "chicken", chainNames: spokenNames).count > 1)
        assert(Assistant.spokenMatches(everydayStore.foods, query: "qzxv", chainNames: spokenNames).isEmpty)
        let spokenBreast = everydayStore.foods.first { $0.name == "Chicken breast, cooked" }!, spokenEgg = everydayStore.foods.first { $0.name == "Egg" }!
        assert(Assistant.servings(nil, grams: nil, of: banana) == 1 && Assistant.servings(2.5, grams: nil, of: banana) == 2.5)
        assert(Assistant.servings(1, grams: 250, of: spokenBreast) == 2.5, "100 g serving, so 250 g is 2.5")
        assert(Assistant.servings(nil, grams: 59, of: spokenEgg) == 59.0 / 50.0)
        assert(Assistant.servings(0, grams: nil, of: banana) == nil && Assistant.servings(500, grams: nil, of: banana) == nil)
        assert(Assistant.servings(nil, grams: -5, of: banana) == nil && Assistant.servings(nil, grams: 0, of: spokenBreast) == nil)
        assert(Assistant.servings(nil, grams: 50, of: Food(name: "No weight", kj: 100, cal: 24, p: 1, serve: "1 piece")) == nil)
        assert(Assistant.loggedAnswer(food: banana, quantity: 1, mealTime: .snacks, caloriesLeft: 1200) == "Logged Banana to snacks: 105 Cal, 1.3 g protein. 1,200 Cal left today.")
        assert(Assistant.loggedAnswer(food: banana, quantity: 2, mealTime: .lunch, caloriesLeft: -50) == "Logged 2 × Banana to lunch: 210 Cal, 2.6 g protein. That's 50 Cal over today's target.")
        assert(Assistant.loggedAnswer(food: banana, quantity: 1, mealTime: .dinner, caloriesLeft: nil) == "Logged Banana to dinner: 105 Cal, 1.3 g protein.")

        let oldFormat = try JSONEncoder().encode(AppData())
        let reloadedOld = try JSONDecoder().decode(AppData.self, from: oldFormat)
        assert(reloadedOld.weights == nil && reloadedOld.isValid)

        // Weight goals: how far off, how far along, and when at the current pace.
        do {
            let cal = Calendar(identifier: .gregorian)
            let today = cal.startOfDay(for: Date())
            func weighIns(from start: Double, perWeek: Double, weeks: Int) -> [WeightEntry] {
                (0...(weeks * 7)).map { day in
                    WeightEntry(date: cal.date(byAdding: .day, value: day - weeks * 7, to: today)!, kg: start + perWeek / 7 * Double(day))
                }
            }
            let losing = WeightTrend.points(weighIns(from: 90, perWeek: -0.5, weeks: 4), calendar: cal)
            let goal = WeightGoal(kg: 80, startKg: 90, set: today)
            let status = WeightTrend.goalStatus(goal, points: losing, now: today, calendar: cal)!
            assert(status.direction == .lose && status.pace == .towards && status.projected != nil)
            assert(status.remaining > 7 && status.remaining < 9 && status.progress > 0.05 && status.progress < 0.3)
            let weeks = cal.dateComponents([.day], from: today, to: status.projected!).day! / 7
            assert((14...30).contains(weeks))   // about 8.6 kg to go; the trend lags a new history, so it reads a little under 0.5 kg a week
            // Gaining towards a higher goal, and a flat or wrong-way trend gives no date.
            let gaining = WeightTrend.points(weighIns(from: 60, perWeek: 0.4, weeks: 4), calendar: cal)
            let gainStatus = WeightTrend.goalStatus(WeightGoal(kg: 66, startKg: 60, set: today), points: gaining, now: today, calendar: cal)!
            assert(gainStatus.direction == .gain && gainStatus.pace == .towards && gainStatus.projected != nil)
            let wrong = WeightTrend.goalStatus(WeightGoal(kg: 85, startKg: 90, set: today), points: losing, now: today, calendar: cal)!
            assert(wrong.direction == .lose && wrong.pace == .towards)   // 85 is still below the trend
            let away = WeightTrend.goalStatus(WeightGoal(kg: 95, startKg: 90, set: today), points: losing, now: today, calendar: cal)!
            assert(away.direction == .gain && away.pace == .away && away.projected == nil)
            let flat = WeightTrend.points(weighIns(from: 80, perWeek: 0, weeks: 4), calendar: cal)
            assert(WeightTrend.goalStatus(WeightGoal(kg: 75, startKg: 80, set: today), points: flat, now: today, calendar: cal)!.pace == .flat)
            // Reached, not enough data, and nothing logged.
            // Reaching a goal is only marked when a new weigh-in does it, and only once.
            var before = AppData(); before.weights = [WeightEntry(date: today.addingTimeInterval(-86400), kg: 80.5)]
            before.weightGoal = WeightGoal(kg: 80, startKg: 90, set: today)
            var after = before; after.weights = (0..<30).map { WeightEntry(date: today.addingTimeInterval(Double(-$0) * 86400), kg: 80) }
            var marked = after
            assert(marked.markGoalReached(comparedTo: before) && marked.weightGoal?.reached != nil)
            var again = marked; again.weights = (again.weights ?? []) + [WeightEntry(date: today, kg: 80)]
            assert(!again.markGoalReached(comparedTo: marked))
            var unchanged = after
            assert(!unchanged.markGoalReached(comparedTo: after))
            var awayFromGoal = before; awayFromGoal.weightGoal?.kg = 70
            guard case .weighIn(let moved, let losing, _, _, _)? = awayFromGoal.weighInMoment else { fatalError("no weigh-in moment") }
            assert(moved == 9.5 && losing)
            var putOnWeight = before; putOnWeight.weightGoal = WeightGoal(kg: 90, startKg: 75, set: today)
            if case .weighIn(_, let losing, _, _, _)? = putOnWeight.weighInMoment { assert(!losing) } else { fatalError("no gain moment") }
            var noProgress = before; noProgress.weightGoal = WeightGoal(kg: 75, startKg: 80, set: today)
            assert(noProgress.weighInMoment == nil)

            // Targets are marked as a log brings them on target, once a day; milestones once ever.
            let food = Food(name: "Test", kj: 0, cal: 500, p: 80, c: 60, f: 10)
            let logging = { (data: AppData, day: Date) -> AppData in
                var next = data; next.logs[dayKey(day), default: []].append(LogEntry(name: "T", items: [Portion(food: food)], time: day)); return next
            }
            let first = logging(AppData(), today)
            var earned = first
            assert(earned.earnMoments(comparedTo: AppData(), now: today) == [.meals(1)])
            var second = logging(earned, today)
            let hits = second.earnMoments(comparedTo: earned, now: today)
            guard case .targets(let list)? = hits.first, list.map(\.name) == ["Protein"] else { fatalError("protein target not marked") }
            second.logs[dayKey(today)]?.removeLast(); let without = second
            var relogged = logging(without, today)
            assert(relogged.earnMoments(comparedTo: without, now: today).isEmpty)
            var streaking = AppData()
            for back in 1..<3 { streaking = logging(streaking, today.addingTimeInterval(Double(-back) * 86400)) }
            var third = logging(streaking, today)
            assert(third.earnMoments(comparedTo: streaking, now: today).contains(.streak(3)))
            var thirdAgain = logging(third, today)
            assert(!thirdAgain.earnMoments(comparedTo: third, now: today).contains(.streak(3)))
            // The last target of the day gets the "every target" card instead; the goal must have two to hit.
            let full = Food(name: "Full", kj: 0, cal: 500, p: 160, c: 250, f: 70)
            var allGoals = AppData(); allGoals.goalSets = [Goals(values: ["cal": 2200, "p": 150, "c": 250, "f": 70])]
            var allHit = allGoals; allHit.logs[dayKey(today)] = [LogEntry(name: "F", items: [Portion(food: full)], time: today)]
            let allEarned = allHit.earnMoments(comparedTo: allGoals, now: today)
            assert(allEarned.contains(.allTargets(3)) && !allEarned.contains { if case .targets = $0 { true } else { false } })
            // A missed day is marked as saved on the next log, once the streak is worth saving.
            var gapped = AppData()
            for back in 2...5 { gapped = logging(gapped, today.addingTimeInterval(Double(-back) * 86400)) }
            var resumed = logging(gapped, today)
            assert(resumed.earnMoments(comparedTo: gapped, now: today).contains(.streakSaved(5)))
            // The shelf counts what was reached before it existed, and shows the next of each kind.
            let shelf = thirdAgain.achievements(now: today)
            assert(shelf.contains { $0.moment == .streak(3) && $0.earned } && shelf.contains { $0.moment == .streak(7) && !$0.earned && $0.left == "4 days to go" })
            assert(shelf.contains { $0.moment == .meals(1) && $0.earned } && shelf.contains { $0.moment == .meals(10) && !$0.earned })
            assert(!shelf.contains { $0.moment == .streak(14) })
            // Restaurants: different brands and items tried, and days at each, counted from the logs; one brand across countries is one.
            let names = ["kfc": "KFC", "mcd": "McDonald's", "us-mcd": "McDonald's", "hj": "Hungry Jack's"]
            let zinger = Food(chain: "kfc", name: "Zinger", kj: 0, cal: 500, p: 30), bigMac = Food(chain: "mcd", name: "Big Mac", kj: 0, cal: 550, p: 25)
            let usBigMac = Food(chain: "us-mcd", name: "Big Mac", kj: 0, cal: 590, p: 25), whopper = Food(chain: "hj", name: "Whopper", kj: 0, cal: 650, p: 28)
            var eatingOut = AppData()
            for back in 0..<5 { eatingOut.logs[dayKey(today.addingTimeInterval(Double(-back - 1) * 86400))] = [LogEntry(name: "Z", items: [Portion(food: zinger), Portion(food: food)])] }
            eatingOut.logs[dayKey(today.addingTimeInterval(-86400)), default: []].append(LogEntry(name: "B", items: [Portion(food: bigMac), Portion(food: usBigMac)]))
            let places = eatingOut.restaurantLog(chainNames: names)
            assert(places.tried == 2 && places.menuItems == 2 && places.visits == ["KFC": 5, "McDonald's": 1])
            var eatingMore = eatingOut; eatingMore.logs[dayKey(today), default: []].append(LogEntry(name: "W", items: [Portion(food: whopper)]))
            let placesEarned = eatingMore.earnMoments(comparedTo: eatingOut, now: today, chainNames: names)
            assert(placesEarned.contains(.restaurants(3)) && !placesEarned.contains(.regular(name: "KFC", visits: 5)))
            var kfcAgain = eatingMore; kfcAgain.logs[dayKey(today), default: []].append(LogEntry(name: "Z", items: [Portion(food: zinger)]))
            assert(kfcAgain.earnMoments(comparedTo: eatingMore, now: today, chainNames: names).isEmpty)
            let placeShelf = eatingMore.achievements(now: today, chainNames: names)
            assert(placeShelf.contains { $0.moment == .restaurants(3) && $0.earned } && placeShelf.contains { $0.moment == .restaurants(5) && $0.left == "2 restaurants to go" })
            assert(placeShelf.contains { $0.moment == .regular(name: "KFC", visits: 5) && $0.earned }
                   && placeShelf.contains { $0.moment == .regular(name: "KFC", visits: 10) && !$0.earned && $0.left == "5 more visits to go" })
            assert(placeShelf.contains { $0.moment == .menuItems(10) && $0.left == "7 items to go" })
            assert(!AppData().achievements(now: today, chainNames: names).contains { $0.group == .restaurants || $0.group == .regulars })
            // The year's review: restaurants only for the favourite, the weight only towards the goal, December and January only.
            var yearData = AppData()
            let chicken = Food(chain: "kfc", name: "Chicken", kj: 0, cal: 400, p: 160)
            yearData.logs = ["2026-03-01": [LogEntry(name: "Chicken", items: [Portion(food: chicken)]), LogEntry(name: "Chicken", items: [Portion(food: chicken)])],
                             "2026-03-02": [LogEntry(name: "Test", items: [Portion(food: food)]), LogEntry(name: "Quick add", items: [Portion(food: food)])],
                             "2025-03-02": [LogEntry(name: "Old", items: [Portion(food: food)])]]
            yearData.weightGoal = WeightGoal(kg: 80, startKg: 90, set: today)
            yearData.weights = [WeightEntry(date: Water.date(of: "2026-02-01")!, kg: 90), WeightEntry(date: Water.date(of: "2026-06-01")!, kg: 85)]
            let year = YearReview.make(yearData, year: 2026, restaurants: ["kfc"])
            assert(year.meals == 4 && year.days == 2 && year.topMeal?.name == "Chicken" && year.topMeal?.count == 2 && year.topChain?.id == "kfc" && year.bestStreak == 2)
            assert(year.proteinDays == 2 && year.weight?.losing == true && (year.weight?.moved ?? 0) > 0)
            yearData.weightGoal = WeightGoal(kg: 95, startKg: 90, set: today)
            assert(YearReview.make(yearData, year: 2026).weight == nil)
            func dated(_ year: Int, _ month: Int) -> Date { cal.date(from: DateComponents(year: year, month: month, day: 15))! }
            assert(YearReview.showing(on: dated(2026, 12), calendar: cal) == 2026 && YearReview.showing(on: dated(2027, 1), calendar: cal) == 2026)
            assert(YearReview.showing(on: dated(2026, 11), calendar: cal) == nil)
            // Steps count only when the goal is passed while Leanr is running.
            assert(Moment.stepsReached(before: ["d": 7000], after: ["d": 8100], goal: 8000, day: "d") == .steps(8100, goal: 8000))
            assert(Moment.stepsReached(before: [:], after: ["d": 8100], goal: 8000, day: "d") == nil)
            assert(Moment.stepsReached(before: ["d": 8050], after: ["d": 8100], goal: 8000, day: "d") == nil)
            // The rating request: only after a proud moment, with five logged days, once per version and 120 days apart.
            assert(ReviewPrompt.isProud(.streak(7)) && !ReviewPrompt.isProud(.streak(3)))
            assert(ReviewPrompt.isProud(.meals(25)) && !ReviewPrompt.isProud(.meals(1)))
            assert(ReviewPrompt.isProud(.week(logged: 5, onTarget: 3, protein: 2)) && !ReviewPrompt.isProud(.week(logged: 5, onTarget: 2, protein: 5)))
            assert(!ReviewPrompt.isProud(.streakSaved(12)) && !ReviewPrompt.isProud(.steps(9000, goal: 8000)) && !ReviewPrompt.isProud(.year(2026)))
            assert(ReviewPrompt.shouldAsk(after: .allTargets(4), loggedDays: 5, lastAsked: nil, lastVersion: nil, version: "1.8", now: today, calendar: cal))
            assert(!ReviewPrompt.shouldAsk(after: .allTargets(4), loggedDays: 4, lastAsked: nil, lastVersion: nil, version: "1.8", now: today, calendar: cal))
            assert(!ReviewPrompt.shouldAsk(after: .streakSaved(9), loggedDays: 30, lastAsked: nil, lastVersion: nil, version: "1.8", now: today, calendar: cal))
            let asked = cal.date(byAdding: .day, value: -119, to: today)!
            assert(!ReviewPrompt.shouldAsk(after: .streak(14), loggedDays: 30, lastAsked: asked, lastVersion: "1.7", version: "1.8", now: today, calendar: cal))
            assert(ReviewPrompt.shouldAsk(after: .streak(14), loggedDays: 30, lastAsked: cal.date(byAdding: .day, value: -1, to: asked)!,
                                          lastVersion: "1.7", version: "1.8", now: today, calendar: cal))
            assert(!ReviewPrompt.shouldAsk(after: .streak(14), loggedDays: 30, lastAsked: cal.date(byAdding: .day, value: -400, to: today)!,
                                           lastVersion: "1.8", version: "1.8", now: today, calendar: cal))
            var reviewDays = AppData()
            for back in 0..<5 { reviewDays = logging(reviewDays, today.addingTimeInterval(Double(-back) * 86400)) }
            reviewDays.logs["2026-01-01"] = []
            assert(reviewDays.loggedDays == 5)
            // Last week's card: once per week, and only with enough logged days.
            var week = AppData()
            for back in 1...4 { week = logging(week, today.addingTimeInterval(Double(-back) * 86400)) }
            var weekOnce = week
            guard case .week(let logged, _, _)? = weekOnce.offerWeek(now: today, calendar: cal) else { fatalError("no week card") }
            assert(logged == 4 && weekOnce.offerWeek(now: today, calendar: cal) == nil)
            var thin = logging(logging(AppData(), today.addingTimeInterval(-86400)), today.addingTimeInterval(-2 * 86400))
            assert(thin.offerWeek(now: today, calendar: cal) == nil)
            // A recipe put with other foods gives way to its ingredients, scaled to the portion; alone it stays a recipe.
            let rice = Food(name: "Rice", kj: 0, cal: 200, p: 4), beef = Food(name: "Beef", kj: 0, cal: 300, p: 30), egg = Food(name: "Egg", kj: 0, cal: 70, p: 6)
            let bowl = Food(name: "Bowl", kj: 0, cal: 500, p: 34, ingredients: [Portion(food: rice, quantity: 2), Portion(food: beef)], recipeYield: 2)
            let doubled = Food(name: "Big bowl", kj: 0, cal: 500, p: 34, ingredients: [Portion(food: bowl, quantity: 2)], recipeYield: 1)
            assert(combined([Portion(food: bowl)]).map(\.food.name) == ["Bowl"])
            let lines = combined([Portion(food: bowl), Portion(food: egg), Portion(food: rice)])
            assert(lines.map(\.food.name) == ["Rice", "Beef", "Egg"] && lines[0].quantity == 2 && lines[1].quantity == 0.5)
            assert(Set(lines.map(\.id)).count == 3)
            assert(recipesBrokenUp([Portion(food: doubled)]).map(\.quantity) == [2, 1])
            // A logged recipe made from another recipe opens with that recipe's ingredients, scaled, and the same figures.
            let pizza = Food(name: "Pizza", kj: 0, cal: 800, p: 64, ingredients: [Portion(food: bowl, quantity: 2), Portion(food: egg)], recipeYield: 2)
            let opened = pizza.brokenIntoIngredients
            assert(opened.ingredients?.map(\.food.name) == ["Rice", "Beef", "Egg"] && opened.ingredients?.map(\.quantity) == [2, 1, 1])
            assert(opened.cal == pizza.cal && opened.id == pizza.id && Portion(food: opened).ingredientPortions?.map(\.quantity) == [1, 0.5, 0.5])
            assert(bowl.brokenIntoIngredients == bowl && egg.brokenIntoIngredients == egg)
            // A planned meal lists a recipe's ingredients like any other meal, and a recipe on its own stays one.
            var planned = AppData()
            MealPlan.add([Portion(food: pizza), Portion(food: rice)], name: "Dinner", mealTime: .dinner, on: "2026-11-01", to: &planned)
            MealPlan.add([Portion(food: bowl)], name: "Bowl", mealTime: .lunch, on: "2026-11-01", to: &planned)
            let plannedLines = planned.plans?["2026-11-01"]?.map { $0.items.map(\.food.name) }
            assert(plannedLines?.first == ["Rice", "Beef", "Egg"] && plannedLines?.last == ["Bowl"])

            var alreadyThere = after; alreadyThere.weightGoal = WeightGoal(kg: 80, startKg: 80, set: today)
            var alreadyBefore = before; alreadyBefore.weightGoal = alreadyThere.weightGoal
            assert(!alreadyThere.markGoalReached(comparedTo: alreadyBefore))
            let reached = WeightTrend.goalStatus(WeightGoal(kg: 79.95, startKg: 90, set: today), points: flat, now: today, calendar: cal)!
            assert(reached.direction == .reached && reached.progress == 1 && reached.projected == nil)
            let fewDays = WeightTrend.points(weighIns(from: 90, perWeek: -0.5, weeks: 0), calendar: cal)
            assert(WeightTrend.goalStatus(goal, points: fewDays, now: today, calendar: cal)!.pace == .unknown)
            assert(WeightTrend.goalStatus(goal, points: [], now: today, calendar: cal) == nil)
            // A pace you choose, and what it asks of your day.
            let aimed = WeightTrend.date(toCover: 5, kgPerWeek: 0.5, now: today, calendar: cal)!
            assert(cal.dateComponents([.day], from: today, to: aimed).day == 70)
            assert(WeightTrend.date(toCover: 5, kgPerWeek: 0, now: today, calendar: cal) == nil)
            assert(WeightTrend.date(toCover: 50, kgPerWeek: 0.1, now: today, calendar: cal) == nil)   // beyond five years
            assert(abs(WeightTrend.dailyCalorieDifference(kgPerWeek: 0.5) - 550) < 0.01)
            // Saved data from before goals loads, a goal survives a round trip, and the newest goal wins a merge.
            var data = AppData(); data.weightGoal = goal
            let decoded = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(data))
            assert(decoded.weightGoal == goal && decoded.isValid)
            var legacyJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppData())) as! [String: Any]
            legacyJSON["weightGoal"] = nil
            let legacy = try JSONDecoder().decode(AppData.self, from: JSONSerialization.data(withJSONObject: legacyJSON))
            assert(legacy.weightGoal == nil)
            var older = AppData(); older.weightGoal = WeightGoal(kg: 70, startKg: 80, set: today.addingTimeInterval(-86400))
            var newer = AppData(); newer.weightGoal = goal
            assert(AppStore.merged(older, newer).weightGoal == goal && AppStore.merged(newer, older).weightGoal == goal)
            var invalid = AppData(); invalid.weightGoal = WeightGoal(kg: 5, startKg: 80, set: today)
            assert(!invalid.isValid)
        }


        // Water: per-day totals, never below nothing, a daily limit, merges that only go up, and old data still loading.
        do {
            var water = AppData()
            Water.adding(250, on: "2026-10-13", to: &water)
            Water.adding(500, on: "2026-10-13", to: &water)
            assert(Water.total(water, on: "2026-10-13") == 750 && Water.target(water) == 2000 && Water.glass(water) == 250)
            Water.adding(-1000, on: "2026-10-13", to: &water)
            assert(water.water == nil && Water.total(water, on: "2026-10-13") == 0)
            Water.adding(99_999, on: "2026-10-13", to: &water)
            assert(Water.total(water, on: "2026-10-13") == Water.dayLimit && water.isValid)
            Water.adding(10, on: "not-a-day", to: &water); Water.adding(.nan, on: "2026-10-14", to: &water)
            assert(water.water?.count == 1)
            assert(Water.text(750) == "750 mL" && Water.text(1250) == "1.25 L" && Water.text(2000) == "2 L")
            assert(Water.quickAmounts(glass: 250) == [250, 500, 750, 1000] && Water.quickAmounts(glass: 500, recent: 330) == [500, 750, 330, 1000] && Water.quickAmounts(glass: 250, recent: 600) == [250, 500, 750, 600])
            assert(Water.progress(total: 500, target: 2000) == 0.25 && Water.progress(total: 3000, target: 2000) == 1 && Water.progress(total: 5, target: 0) == 0)
            var bad = AppData(); bad.water = ["2026-10-13": -5]; assert(!bad.isValid)
            bad.water = ["yesterday": 100]; assert(!bad.isValid)
            bad = AppData(); bad.waterTarget = 50; assert(!bad.isValid)
            bad = AppData(); bad.waterGlass = .infinity; assert(!bad.isValid)
            let store = AppStore(url: root.appending(path: "water.json"), catalogURL: nil, legacyURL: nil, everydayURL: nil)
            assert(store.addWater(250, on: day(1)) && store.addWater(250, on: day(1)) && Water.total(store.data, on: dayKey(day(1))) == 500)
            assert(!store.addWater(0) && !store.addWater(.nan) && !store.addWater(50_000))
            assert(store.setWater(target: 2500, glass: 300) && Water.target(store.data) == 2500 && Water.glass(store.data) == 300)
            assert(!store.setWater(target: 10, glass: 300) && Water.target(store.data) == 2500)
            // A merge keeps the larger total for a day, fills a missing target, and a copy from before water existed loads.
            var mine = AppData(); mine.water = ["2026-10-13": 500, "2026-10-12": 1500]
            var theirs = AppData(); theirs.water = ["2026-10-13": 750]; theirs.waterTarget = 3000
            let combined = AppStore.merged(mine, theirs)
            assert(combined.water == ["2026-10-13": 750, "2026-10-12": 1500] && combined.waterTarget == 3000)
            assert(AppStore.merged(theirs, mine).water?["2026-10-13"] == 750)
            let copy = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(combined))
            assert(copy.water == combined.water && copy.waterTarget == 3000 && copy.isValid)
            var legacyJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppData())) as! [String: Any]
            for key in ["water", "waterTarget", "waterGlass", "measurements", "stepGoal"] { legacyJSON[key] = nil }
            let legacy = try JSONDecoder().decode(AppData.self, from: JSONSerialization.data(withJSONObject: legacyJSON))
            assert(legacy.water == nil && legacy.measurementLog.isEmpty && legacy.isValid)
            assert(Water.date(of: "2026-10-13") != nil && Water.date(of: "nope") == nil)
            // Steps: only the goal is saved; averages skip days with nothing recorded.
            assert(Steps.goal(AppData()) == 8000 && Steps.text(6420.4) == "6,420" && Steps.progress(4000, goal: 8000) == 0.5 && Steps.progress(9000, goal: 8000) == 1)
            let stepDays = ["2026-10-10", "2026-10-11", "2026-10-12", "2026-10-13"]
            let walked = Steps.summary(["2026-10-10": 9000, "2026-10-11": 0, "2026-10-12": 5000], days: stepDays, goal: 8000)
            assert(walked.average == 7000 && walked.countedDays == 2 && walked.daysMet == 1 && walked.total == 14000 && walked.best == 9000)
            assert(Steps.summary([:], days: stepDays, goal: 8000).average == nil)
            var goalData = AppData(); goalData.stepGoal = 10_000
            assert(goalData.isValid && Steps.goal(goalData) == 10_000)
            goalData.stepGoal = 50; assert(!goalData.isValid)
            assert(store.setStepGoal(12_000) && Steps.goal(store.data) == 12_000 && !store.setStepGoal(10) && Steps.goal(store.data) == 12_000)
            var noGoal = AppData(), hasGoal = AppData(); hasGoal.stepGoal = 7_500
            assert(AppStore.merged(noGoal, hasGoal).stepGoal == 7_500 && AppStore.merged(hasGoal, noGoal).stepGoal == 7_500)
            noGoal.stepGoal = 9_000; assert(AppStore.merged(noGoal, hasGoal).stepGoal == 9_000)
            // Siri and Shortcuts: a glass is your glass, a bottle 500 mL, a litre a litre, and the answers read naturally.
            assert(Water.millilitres(.glass, glass: 300) == 300 && Water.millilitres(.bottle, glass: 300) == 500 && Water.millilitres(.litre, glass: 300) == 1000)
            assert(Water.Size(rawValue: "glass") == .glass && Water.singleLimit == 5000)
            assert(Water.loggedAnswer(added: 250, total: 1250, target: 2000) == "Logged 250 mL of water. 1.25 L of 2 L today.")
            assert(Water.loggedAnswer(added: 500, total: 2250, target: 2000) == "Logged 500 mL of water. 2.25 L of 2 L today. That's your 2 L target.")
            assert(Water.todayAnswer(total: 0, target: 2000) == "You haven't logged any water today. Your target is 2 L.")
            assert(Water.todayAnswer(total: 1250, target: 2000) == "You've had 1.25 L of water today, 750 mL to go.")
            assert(Water.todayAnswer(total: 2000, target: 2000) == "You've had 2 L of water today, which reaches your 2 L target.")
        }

        // Body measurements: one reading a day, changes against the last and first, sites in order, and sync merges by ID.
        do {
            let entries = [
                BodyMeasurement(date: day(0), values: ["waist": 90, "hips": 100]),
                BodyMeasurement(date: day(7), values: ["waist": 88.5]),
                BodyMeasurement(date: day(14).addingTimeInterval(60), values: ["waist": 87.9]),
                BodyMeasurement(date: day(14), values: ["waist": 91, "wrist": 17]),   // earlier the same day: the later one wins
            ]
            let waist = BodyMeasurements.readings(entries, site: "waist", calendar: calendar)
            assert(waist.map(\.cm) == [90, 88.5, 87.9])
            let change = BodyMeasurements.change(waist)!
            assert(abs(change.sinceLast! + 0.6) < 0.0001 && abs(change.sinceFirst! + 2.1) < 0.0001 && change.latest.cm == 87.9)
            assert(BodyMeasurements.change(BodyMeasurements.readings(entries, site: "hips", calendar: calendar))!.sinceLast == nil)
            assert(BodyMeasurements.change([]) == nil)
            assert(BodyMeasurements.sites(in: entries) == ["waist", "hips", "wrist"])
            assert(BodyMeasurements.title("arm") == "Upper arm" && BodyMeasurements.title("wrist") == "Wrist")
            assert(BodyMeasurements.signed(-3.54) == "−3.5 cm" && BodyMeasurements.signed(1) == "+1 cm" && BodyMeasurements.signed(0.01) == "no change")
            assert(BodyMeasurement(date: day(0), values: ["waist": 90]).isValid && BodyMeasurement(date: day(0), values: ["future": 20]).isValid)
            assert(!BodyMeasurement(date: day(0), values: [:]).isValid && !BodyMeasurement(date: day(0), values: ["waist": 2]).isValid)
            var data = AppData(); data.measurements = entries
            assert(data.isValid)
            data.measurements?.append(BodyMeasurement(date: day(1), values: ["waist": .nan])); assert(!data.isValid)
            var one = AppData(); one.measurements = [entries[0]]
            var two = AppData(); var edited = entries[0]; edited.values["waist"] = 89; two.measurements = [edited, entries[1]]
            let merged = AppStore.merged(one, two).measurementLog
            assert(merged.count == 2 && merged.first { $0.id == entries[0].id }?.values["waist"] == 89)
            let decoded = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(data.measurements == nil ? AppData() : { var d = AppData(); d.measurements = entries; return d }()))
            assert(decoded.measurementLog == entries && decoded.isValid)
        }

        // Progress photos: files on this device only, shrunk and upright, and deleted with everything else.
        do {
            func picture(_ width: Int, _ height: Int) -> Data {
                let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                let output = NSMutableData()
                let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)!
                CGImageDestinationAddImage(destination, context.makeImage()!, nil); CGImageDestinationFinalize(destination)
                return output as Data
            }
            func size(of data: Data) -> (Int, Int) {
                let source = CGImageSourceCreateWithData(data as CFData, nil)!
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
                return (image.width, image.height)
            }
            let files = ProgressPhotoFiles(directory: root.appending(path: "photos"))
            assert(files.load().isEmpty)
            let big = ProgressPhotoFiles.prepared(picture(3200, 2400))!
            assert(size(of: big) == (1600, 1200) && big.count < picture(3200, 2400).count)
            assert(size(of: ProgressPhotoFiles.prepared(picture(800, 600))!).0 <= 1600)
            assert(ProgressPhotoFiles.prepared(Data("not a picture".utf8)) == nil)
            let first = try files.add(jpeg: big, date: day(0), note: "Start")
            let second = try files.add(jpeg: big, date: day(14))
            assert(files.load().map(\.id) == [second.id, first.id] && files.load().last?.note == "Start")
            assert(files.thumbnail(first.id, longestSide: 200).map { max($0.width, $0.height) } == 200)
            assert(files.data(first.id) == big)
            var renamed = first; renamed.note = nil; renamed.date = day(3)
            try files.update(renamed)
            assert(files.load().map(\.id) == [second.id, first.id] && files.load().last?.note == nil && files.load().last?.date == day(3))
            try files.remove(first.id)
            assert(files.load().map(\.id) == [second.id] && files.data(first.id) == nil)
            // A record whose picture is gone is dropped rather than shown empty.
            try FileManager.default.removeItem(at: root.appending(path: "photos/\(second.id.uuidString).jpg"))
            assert(files.load().isEmpty)
            let third = try files.add(jpeg: big, date: day(1))
            files.removeAll()
            assert(files.load().isEmpty && files.data(third.id) == nil)
            // Photos aren't part of the app data, so they can't reach backups, iCloud or exports.
            let json = String(decoding: try JSONEncoder().encode(AppData()), as: UTF8.self)
            assert(!json.lowercased().contains("photo"))
        }

        // Weekly review: fibre and sodium count only days where every food lists them, against a target or the guide.
        do {
            let oats = Food(id: "oats", name: "Oats", kj: 1200, cal: 300, p: 10, nut: ["fibre": 10, "sodium": 100])
            let sausage = Food(id: "sausage", name: "Sausage roll", kj: 1500, cal: 360, p: 12, nut: ["fibre": 2, "sodium": 1500])
            let plainToast = Food(id: "plain", name: "Plain toast", kj: 1000, cal: 240, p: 8)   // lists neither
            var data = AppData()
            data.logs[dayKey(day(0))] = [LogEntry(name: "Mix", items: [Portion(food: oats), Portion(food: sausage)], time: day(0))]               // 12 g, 1,600 mg
            data.logs[dayKey(day(1))] = [LogEntry(name: "Mix", items: [Portion(food: oats, quantity: 2), Portion(food: sausage, quantity: 2)], time: day(1))]   // 24 g, 3,200 mg
            data.logs[dayKey(day(2))] = [LogEntry(name: "Mix", items: [Portion(food: oats), Portion(food: plainToast)], time: day(2))]            // gaps: not counted
            let review = WeeklyReview.make(data, goals: Goals(), ending: day(6), calendar: calendar)
            assert(review.loggedDays == 3 && review.fibre.countedDays == 2 && review.sodium.countedDays == 2)
            assert(review.fibre.average == 18 && review.sodium.average == 2400)
            assert(review.fibre.targetIsGuide && review.fibre.target == 25 && review.fibre.isMinimum && review.fibre.daysMet == 0)
            assert(review.sodium.targetIsGuide && review.sodium.target == 2000 && !review.sodium.isMinimum && review.sodium.daysMet == 1)
            assert(!review.fibre.onTarget && !review.sodium.onTarget)
            assert(review.nudges.count == 2 && review.nudges[0].contains("18 g") && review.nudges[0].contains("guide of 25 g"))
            assert(review.nudges[1].contains("2,400 mg") && review.nudges[1].contains("over it on 1 of 2 days"))
            // Your own targets replace the guide, and being close reads differently from being far off.
            var goals = Goals(); goals.values["fibre"] = 20; goals.values["sodium"] = 3000
            let own = WeeklyReview.make(data, goals: goals, ending: day(6), calendar: calendar)
            assert(!own.fibre.targetIsGuide && own.fibre.target == 20 && own.fibre.isMinimum && own.fibre.daysMet == 1)
            assert(own.nudges[0].contains("a little under your 20 g target") && own.sodium.onTarget && own.nudges[1].contains("within your 3,000 mg target"))
            // One counted day, or none, says nothing.
            var single = AppData(); single.logs[dayKey(day(0))] = data.logs[dayKey(day(0))]
            assert(WeeklyReview.make(single, goals: Goals(), ending: day(6), calendar: calendar).nudges.isEmpty)
            var gaps = AppData(); gaps.logs[dayKey(day(0))] = [LogEntry(name: "Toast", items: [Portion(food: plainToast)], time: day(0))]
            let none = WeeklyReview.make(gaps, goals: Goals(), ending: day(6), calendar: calendar)
            assert(none.fibre.average == nil && none.sodium.average == nil && none.nudges.isEmpty)
        }

        // What fits what's left: your own foods first, a restaurant you use, everyday foods to fill, and nothing when there's nothing to close.
        do {
            let shake = Food(id: "shake", name: "Protein shake", kj: 670, cal: 160, p: 30)
            let yoghurt = Food(id: "yoghurt", name: "Greek yoghurt", kj: 500, cal: 120, p: 17)
            let bar = Food(id: "bar", name: "Muesli bar", kj: 630, cal: 150, p: 3)
            let feast = Food(id: "feast", name: "Burger feast", kj: 2900, cal: 700, p: 45)
            let noonNow = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day(5))!
            let eveningNow = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day(5))!
            var data = AppData()
            data.logs[dayKey(day(4))] = [LogEntry(name: "Snacks", items: [shake, yoghurt, bar, feast].map { Portion(food: $0) }, time: day(4), mealTime: .snacks)]
            data.logs[dayKey(day(5))] = [LogEntry(name: "Toast", items: [Portion(food: toast)], time: day(5), mealTime: .breakfast)]
            let names = ["kfc": "KFC"]
            let found = Assistant.suggestions(data, goals: Goals(), pinned: [], everyday: everyday, restaurantFoods: [], chainNames: names, now: noonNow, calendar: calendar)
            assert(found.count == 3)
            // Protein per calorie decides it: the shake, then the yoghurt. The bar has too little protein; the feast doesn't fit a meal.
            assert(found.map(\.name).prefix(2) == ["Protein shake", "Greek yoghurt"])
            assert(!found.map(\.name).contains("Muesli bar") && !found.map(\.name).contains("Burger feast"))
            // One meal's worth: no suggestion is bigger than a typical meal, however much is left in the day.
            assert(found.allSatisfy { $0.calories <= Goals().mealCal })
            assert(found[2].source == .everyday && found[2].calories <= 500 && !found[2].name.lowercased().contains("raw"))
            assert(found.allSatisfy { $0.calories <= 500 && $0.protein >= 10 && !$0.items.isEmpty })
            // After 4 pm fewer meals are left to come, so a meal can be half as big again: 700 Cal fits then, not at noon.
            let late = Assistant.suggestions(data, goals: Goals(), pinned: [], everyday: [], restaurantFoods: [], chainNames: names, now: eveningNow, calendar: calendar)
            assert(late.map(\.name).contains("Burger feast"))
            // A pinned food is labelled as pinned and listed once.
            let pinnedFirst = Assistant.suggestions(data, goals: Goals(), pinned: [yoghurt], everyday: [], restaurantFoods: [], chainNames: names, now: noonNow, calendar: calendar)
            assert(pinnedFirst.filter { $0.name == "Greek yoghurt" }.count == 1 && pinnedFirst.first { $0.name == "Greek yoghurt" }?.source == .pinned)
            // A saved meal is offered as the meal, with fresh item IDs.
            var withMeal = data; let chickenSalad = Food(id: "salad", name: "Chicken salad", kj: 1250, cal: 300, p: 40)
            withMeal.meals = [SavedMeal(name: "Chicken salad", items: [Portion(food: chickenSalad)])]
            let mealFound = Assistant.suggestions(withMeal, goals: Goals(), pinned: [], everyday: [], restaurantFoods: [], chainNames: names, now: noonNow, calendar: calendar)
            let offered = mealFound.first { $0.name == "Chicken salad" }
            assert(offered?.source == .savedMeal && offered?.items.first?.id != withMeal.meals[0].items[0].id)
            // Dietary needs apply to pinned, recent and saved things too, not only to everyday and restaurant foods.
            let chickenItem = catalog.foods.first { $0.diet?.meat?.contains("chicken") == true && $0.cal >= 150 && $0.cal <= 450 && $0.p >= 15 }!
            var dietData = data; dietData.meals = [SavedMeal(name: "Chicken meal", items: [Portion(food: chickenItem)])]
            dietData.logs[dayKey(day(3))] = [LogEntry(name: "Recent", items: [Portion(food: chickenItem)], time: day(3), mealTime: .lunch)]
            let unfiltered = Assistant.suggestions(dietData, goals: Goals(), pinned: [chickenItem], everyday: [], restaurantFoods: [], chainNames: names, now: noonNow, calendar: calendar, limit: 20)
            assert(unfiltered.contains { $0.items.contains { $0.food.id == chickenItem.id } })
            let vegOnly = Assistant.suggestions(dietData, goals: Goals(), pinned: [chickenItem], everyday: [], restaurantFoods: [], chainNames: names,
                                                diet: DietFilter(options: [.vegetarian]), now: noonNow, calendar: calendar, limit: 20)
            assert(!vegOnly.contains { $0.items.contains { $0.food.id == chickenItem.id } } && vegOnly.contains { $0.name == "Protein shake" }, "your own foods still fit")
            // The restaurant you've been logging most turns up as an order there.
            let kfcFood = catalog.foods.first { $0.chain == "kfc" && $0.cat == "main" }!
            var atKFC = data
            atKFC.logs[dayKey(day(3))] = [LogEntry(name: kfcFood.name, items: [Portion(food: kfcFood)], time: day(3), mealTime: .dinner)]
            assert(Assistant.usualChain(logs: atKFC.logs, now: noonNow, calendar: calendar) == "kfc")
            assert(Assistant.usualChain(logs: data.logs, now: noonNow, calendar: calendar) == nil)
            let restaurantFound = Assistant.suggestions(atKFC, goals: Goals(), pinned: [], everyday: everyday, restaurantFoods: catalog.foods, chainNames: names, now: noonNow, calendar: calendar)
            assert(restaurantFound.count == 3 && restaurantFound.contains { $0.source == .restaurant("KFC") })
            assert(restaurantFound.first { $0.source == .restaurant("KFC") }.map { $0.calories <= 500 && $0.protein >= 10 } == true)
            // Nothing when the protein target is met or the calories are used up.
            var proteinMet = data
            proteinMet.logs[dayKey(day(5))] = [LogEntry(name: "Lots", items: [Portion(food: Food(id: "lots", name: "Lots", kj: 4000, cal: 800, p: 160))], time: day(5))]
            assert(Assistant.suggestions(proteinMet, goals: Goals(), pinned: [], everyday: everyday, restaurantFoods: [], chainNames: names, now: noonNow, calendar: calendar).isEmpty)
            var caloriesUsed = data
            caloriesUsed.logs[dayKey(day(5))] = [LogEntry(name: "Big", items: [Portion(food: Food(id: "big", name: "Big", kj: 9200, cal: 2150, p: 20))], time: day(5))]
            assert(Assistant.suggestions(caloriesUsed, goals: Goals(), pinned: [], everyday: everyday, restaurantFoods: [], chainNames: names, now: noonNow, calendar: calendar).isEmpty)
            assert(Assistant.leftText(data, goals: Goals(), now: noonNow) == "142 g protein · 1,960 Cal")
            assert(Assistant.leftText(proteinMet, goals: Goals(), now: noonNow) == "1,400 Cal")
            var noTargets = Goals(); noTargets.values = [:]
            assert(Assistant.leftText(data, goals: noTargets, now: noonNow) == nil)
        }


        // Progress breakdown: averages over logged days, a macro split, meal times, contributors, water and weight change.
        do {
            let oats = Food(id: "oats", name: "Oats", kj: 1200, cal: 400, p: 20, c: 60, f: 10, nut: ["fibre": 8, "sodium": 100])
            let chicken = Food(id: "chicken", name: "Chicken wrap", kj: 2000, cal: 600, p: 40, c: 50, f: 20, nut: ["fibre": 4, "sodium": 1200])
            let mystery = Food(id: "mystery", name: "Mystery bowl", kj: 1000, cal: 240, p: 10, c: nil, f: nil)
            var data = AppData()
            data.logs[dayKey(day(0))] = [LogEntry(name: "Oats", items: [Portion(food: oats)], time: day(0), mealTime: .breakfast),
                                         LogEntry(name: "Wrap", items: [Portion(food: chicken)], time: day(0), mealTime: .lunch)]       // 1,000 Cal, 60 g
            data.logs[dayKey(day(1))] = [LogEntry(name: "Wrap", items: [Portion(food: chicken, quantity: 2)], time: day(1), mealTime: .dinner)]   // 1,200 Cal, 80 g
            data.logs[dayKey(day(3))] = [LogEntry(name: "Bowl", items: [Portion(food: mystery)], time: day(3))]                                   // 240 Cal, no carbs/fat
            data.water = [dayKey(day(0)): 1000, dayKey(day(1)): 2000]
            data.weights = [WeightEntry(date: day(-5), kg: 82), WeightEntry(date: day(2), kg: 81)]
            let result = ProgressBreakdown.make(data, goals: Goals(), days: 7, ending: day(6), calendar: calendar)
            assert(result.days == 7 && result.points.count == 7 && result.loggedDays == 3)
            assert(result.points[0].calories == 1000 && result.points[2].calories == nil && result.points[3].calories == 240)
            assert(abs(result.averageCalories! - 813.333) < 0.01 && result.calorieTarget == 2200 && result.calorieDays == 3 && result.proteinDays == 0)
            // Carbs and fat skip the day with gaps; fibre and sodium too, since that food lists neither.
            assert(result.carbs.countedDays == 2 && result.carbs.value == 105 && result.fat.value == 35)
            assert(result.fibre.countedDays == 2 && result.fibre.value == 10 && result.sodium.value == 1850)
            // 4 × 110 + ... : the split is of calories from the three macros, and says it's approximate.
            let share = result.share!
            assert(abs(share.protein + share.carbs + share.fat - 1) < 0.0001 && !result.shareComplete)
            assert(result.mealTimes.map(\.mealTime) == [.breakfast, .lunch, .dinner, nil])
            assert(abs(result.mealTimes[0].averageCalories - 400.0 / 3) < 0.01 && result.mealTimes.last?.title == "Unassigned")
            assert(result.topFoods.first?.name == "Chicken wrap" && result.topFoods.first?.servings == 3 && result.topFoods.first?.calories == 1800)
            assert(result.water.value == 1500 && result.water.countedDays == 2)
            assert(result.startTrend == 82 && result.endTrend.map { abs($0 - (82 + 0.0)) > 0 } == true && result.weightChange! < 0)
            // A longer range reaches further back; nothing logged gives empty averages, not zeros.
            assert(ProgressBreakdown.make(data, goals: Goals(), days: 30, ending: day(6), calendar: calendar).points.count == 30)
            let empty = ProgressBreakdown.make(AppData(), goals: Goals(), days: 30, ending: day(6), calendar: calendar)
            assert(empty.loggedDays == 0 && empty.averageCalories == nil && empty.share == nil && empty.topFoods.isEmpty && empty.weightChange == nil)
            // A day's own target is used for "on target", not today's.
            var strict = data; var tight = Goals(); tight.values["cal"] = 900
            strict.dayGoals[dayKey(day(0))] = tight
            assert(ProgressBreakdown.make(strict, goals: Goals(), days: 7, ending: day(6), calendar: calendar).calorieDays == 2)
        }

        // Meals in words and recipe ingredient lines.
        do {
            let breakfast = FoodPhrase.meal("Two eggs, toast with butter and a flat white")
            assert(breakfast.map(\.name) == ["eggs", "toast", "butter", "flat white"])
            assert(breakfast.map(\.amount) == [2, nil, nil, 1])
            // Matched against everyday foods: toast is bread, not French toast.
            let generic = try JSONDecoder().decode([Food].self, from: Data(contentsOf: URL(fileURLWithPath: "ios/MacroMenu/GenericFoods.json"))).filter(\.isEveryday)
            let genericNames = [Food.everyday: "Everyday foods"]
            func firstMatch(_ phrase: FoodPhrase) -> String? { MealPhoto.matches(for: phrase.seen, in: generic, chainNames: genericNames).first?.name }
            assert(firstMatch(breakfast[0]) == "Egg" && firstMatch(breakfast[1]) == "White bread" && firstMatch(breakfast[2]) == "Butter")
            assert(firstMatch(FoodPhrase.ingredient("1/2 tsp baking soda")!) == nil && firstMatch(FoodPhrase.ingredient("1 cup plain flour")!) != "Plain")
            assert(firstMatch(FoodPhrase.ingredient("Dash of white pepper ((or black))")!) == nil)
            assert(firstMatch(FoodPhrase.ingredient("1 1/2 tbsp vegetable oil ((or other cooking oil))")!) == "Canola oil")
            let choy = FoodPhrase.ingredient("5 - 6  stems choy sum ((or other Asian greens))")!
            assert(choy.name == "choy sum" && choy.amount == 5 && choy.unit == .each)
            let cornflour = FoodPhrase.ingredient("1 tbsp cornflour / corn starch")!
            assert(cornflour.name == "cornflour" && cornflour.alternatives == ["corn starch"])
            assert(firstMatch(FoodPhrase.ingredient("1 1/2 tbsp light soy sauce (, or all purpose soy (Note 3))")!) == "Soy sauce")
            assert(MealPhoto.matches(for: FoodPhrase.ingredient("350 g chicken breast")!.seen, in: generic, chainNames: genericNames, limit: 6).contains { $0.name == "Chicken breast, raw" })
            let maccas = FoodPhrase.meal("a big mac and large fries from Maccas")
            assert(maccas.map(\.name) == ["big mac", "large fries"] && maccas.allSatisfy { $0.brand == "maccas" })
            assert(maccas[1].seen.alternatives == ["fries"])
            let spoken = FoodPhrase.meal("I had 2 maccas cheeseburgers for lunch")
            assert(spoken.count == 1 && spoken[0].name == "cheeseburgers" && spoken[0].amount == 2 && spoken[0].brand == "maccas")
            let weighed = FoodPhrase.meal("200g chicken breast + 1.5 cups rice")
            assert(weighed[0].name == "chicken breast" && weighed[0].amount == 200 && weighed[0].unit == .gram)
            assert(weighed[1].name == "rice" && weighed[1].amount == 1.5 && weighed[1].unit == .cup)
            assert(FoodPhrase.meal("eggs x2")[0].amount == 2 && FoodPhrase.meal("half a sandwich")[0].amount == 0.5)
            assert(FoodPhrase.meal("a can of coke")[0].name == "coke" && FoodPhrase.meal("a can of coke")[0].unit == .each)
            assert(FoodPhrase.meal("a double cheeseburger")[0].name == "double cheeseburger")
            // Words that name one food stay together.
            assert(FoodPhrase.meal("bacon and egg mcmuffin", known: { $0 == "bacon and egg mcmuffin" }).count == 1)
            assert(FoodPhrase.meal("bacon and egg mcmuffin").count == 2)
            let flour = FoodPhrase.ingredient("2 cups (300 g) plain flour, sifted")!
            assert(flour.name == "plain flour" && flour.amount == 300 && flour.unit == .gram)
            let tomatoes = FoodPhrase.ingredient("2 x 400g cans diced tomatoes")!
            assert(tomatoes.name == "tomatoes" && tomatoes.amount == 800 && tomatoes.unit == .gram)
            let salt = FoodPhrase.ingredient("Salt and pepper, to taste")!
            assert(salt.name == "salt and pepper" && salt.amount == nil)
            let garlic = FoodPhrase.ingredient("3 cloves garlic, crushed")!
            assert(garlic.name == "garlic" && garlic.amount == 3 && garlic.unit == .each)
            let oil = FoodPhrase.ingredient("1½ tbsp extra virgin olive oil")!
            assert(oil.amount == 1.5 && oil.unit == .tablespoon && oil.name == "virgin olive oil")
            assert(FoodPhrase.ingredient("") == nil && FoodPhrase.ingredient("2-3 carrots")?.amount == 2)
            // Servings from the food's own serving size.
            let breast = Food(name: "Chicken breast", kj: 700, cal: 165, p: 31, serve: "100 g")
            assert(weighed[0].servings(of: breast) == (2, true))
            let rice = Food(name: "Rice", kj: 900, cal: 205, p: 4, serve: "1 cup (158 g)")
            assert(weighed[1].servings(of: rice) == (1.5, true))
            assert(FoodPhrase(name: "x", amount: 100, unit: .gram, original: "").servings(of: Food(name: "Bar", kj: 1, cal: 1, p: 0)).sure == false)
            // A count of pieces picks the item sold as that many, not that many boxes of the first size found.
            assert(FoodPhrase.pieces(in: "10 Wicked Wings") == 10 && FoodPhrase.pieces(in: "Chicken McNuggets (6 pc)") == 6)
            assert(FoodPhrase.pieces(in: "3 Pieces of Chicken") == 3 && FoodPhrase.pieces(in: "BK Chicken Nuggets (9 pack)") == 9)
            assert(FoodPhrase.pieces(in: "3 Layer Queso Nachos") == nil && FoodPhrase.pieces(in: "1889 Margherita (Large)") == nil)
            assert(FoodPhrase.pieces(in: "Go Bucket 2 Wicked Wings") == nil && FoodPhrase.pieces(in: "Big Mac") == nil)
            // A size, flavour or plate, not pieces.
            assert(FoodPhrase.pieces(in: "12 oz. Ribeye") == nil && FoodPhrase.pieces(in: "3 Berry Smoothie") == nil)
            assert(FoodPhrase.pieces(in: "2 eggs, potatoes") == nil && FoodPhrase.pieces(in: "10 Count Garlic Parmesan Chicken Wings") == 10)
            func wings(_ n: String) -> Food { Food(chain: "kfc", name: "\(n) Wicked Wings", kj: 1, cal: 1, p: 0) }
            let boxes = [wings("10"), wings("6"), wings("3"), Food(chain: "kfc", name: "Go Bucket 2 Wicked Wings", kj: 1, cal: 1, p: 0)]
            let kfcNames = ["kfc": "KFC"]
            let three = FoodPhrase.meal("3 wicked wings from KFC")[0]
            assert(three.pieceMatch(in: boxes, chainNames: kfcNames)?.name == "3 Wicked Wings")
            assert(three.servings(of: wings("3")) == (1, true) && three.servings(of: wings("10")) == (0.3, false))
            assert(FoodPhrase.meal("12 wicked wings from KFC")[0].pieceMatch(in: boxes, chainNames: kfcNames)?.name == "6 Wicked Wings")
            assert(FoodPhrase.meal("12 wicked wings from KFC")[0].servings(of: wings("6")) == (2, true))
            // Not pieces: one box, servings, a number in the name, or an item not sold by the piece.
            assert(FoodPhrase.meal("wicked wings from KFC")[0].pieceMatch(in: boxes, chainNames: kfcNames) == nil)
            assert(FoodPhrase.meal("2 serves of wicked wings")[0].servings(of: wings("10")) == (2, true))
            assert(FoodPhrase.meal("2 big macs")[0].servings(of: Food(chain: "mcd", name: "Big Mac", kj: 1, cal: 1, p: 0)).servings == 2)
        }

        // Recipes from a web page's schema.org block.
        do {
            let page = """
                <html><head><script type="application/ld+json">{"@context":"https://schema.org","@graph":[{"@type":"WebPage","name":"Page"},
                {"@type":["Recipe"],"name":"Chicken &amp; leek pie","recipeYield":["6","6 servings"],
                "recipeIngredient":["500 g chicken thigh fillets, diced","2 leeks, sliced","<b>1 cup</b> (250 ml) chicken stock"],
                "nutrition":{"@type":"NutritionInformation","calories":"1,674 kJ","proteinContent":"32 g","fatContent":"21.5g","sodiumContent":"0.6 g","fiberContent":"3 g"}}]}
                </script></head><body></body></html>
                """
            let recipe = RecipeImport.recipes(inHTML: page).first!
            assert(recipe.name == "Chicken & leek pie" && recipe.servings == 6 && recipe.ingredients.count == 3 && recipe.ingredients[2] == "1 cup (250 ml) chicken stock")
            assert(abs(recipe.nutrition["cal"]! - 400.1) < 0.1 && recipe.nutrition["p"] == 32 && recipe.nutrition["f"] == 21.5 && recipe.nutrition["sodium"] == 600)
            var sourced = recipe; sourced.source = URL(string: "https://www.example.com/pie")
            let food = sourced.food!
            assert(food.cal == 400 && food.c == nil && food.nut?["fibre"] == 3 && food.note == "From example.com" && food.isValid)
            assert(FoodPhrase.ingredient(recipe.ingredients[2])?.amount == 250 && FoodPhrase.ingredient(recipe.ingredients[2])?.unit == .millilitre)
            assert(RecipeImport.recipes(inHTML: "<script type='application/ld+json'>{\"@type\":\"Article\",\"name\":\"x\"}</script>").isEmpty)
            assert(RecipeImport.servings("Serves 4") == 4 && RecipeImport.servings(8) == 8 && RecipeImport.servings("lots") == nil)
            assert(RecipeImport.link(in: "Look at this https://www.taste.com.au/recipes/pie/abc great")?.host() == "www.taste.com.au")
            assert(RecipeImport.link(in: "recipetineats.com/lasagna")?.scheme == "https" && RecipeImport.link(in: "pie") == nil)
            assert(RecipeImport.link(in: "http://example.com/pie")?.absoluteString == "https://example.com/pie" && RecipeImport.link(in: "ftp://example.com/pie") == nil)
            assert(RecipeImport.link(in: "Great recipe. https://www.recipetineats.com/lasagna")?.host() == "www.recipetineats.com")
            assert(RecipeImport.link(in: "From taste.com.au: https://www.taste.com.au/recipes/pie/abc")?.path() == "/recipes/pie/abc")
            assert(RecipeImport.link(in: "Great recipe.") == nil)
        }

        // Weekly check-in: maintenance from four weeks of logging and a falling trend, then a target for the pace asked for.
        do {
            let today = calendar.date(from: DateComponents(year: 2026, month: 9, day: 29, hour: 9))!
            func ago(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: today)! }
            var data = AppData()
            let meal = Food(id: "meal", name: "Meal", kj: 8368, cal: 2000, p: 150)
            for n in 1...28 { data.logs[dayKey(ago(n))] = [LogEntry(name: "Day", items: [Portion(food: meal)], time: ago(n))] }
            data.weights = (0...40).map { WeightEntry(date: ago(40 - $0), kg: 85 - Double($0) * 0.5 / 7) }
            var goals = Goals(); goals.values = ["cal": 2200, "p": 150, "c": 200, "f": 70]
            assert(CheckIn.readiness(data, now: today, calendar: calendar).daysNeeded == 0)
            let suggestion = CheckIn.suggestion(data, goals: goals, pace: -0.5, now: today, calendar: calendar)!
            assert((2400...2700).contains(suggestion.maintenance) && suggestion.weeklyChange! < -0.3)
            assert(suggestion.calories.truncatingRemainder(dividingBy: 10) == 0 && abs(suggestion.calories - (suggestion.maintenance - 550)) < 10)
            // Protein stays; carbs and fat share the rest as before.
            assert(suggestion.values["p"] == nil && suggestion.values["c"]! > 0 && abs(suggestion.values["c"]! * 4 + suggestion.values["f"]! * 9 - (suggestion.calories - 600)) < 10)
            // A big change is taken a step at a time, never below the floor.
            let gain = CheckIn.suggestion(data, goals: goals, pace: 0.5, now: today, calendar: calendar)!
            assert(gain.limitedByStep && gain.calories == 2500)
            var low = goals; low.values["cal"] = 1250
            let floor = CheckIn.suggestion(data, goals: low, pace: -1, now: today, calendar: calendar)!
            assert(floor.calories >= CheckIn.lowest && floor.paceIsFast && !suggestion.paceIsFast)
            assert(CheckIn.suggestion(AppData(), goals: goals, pace: 0, now: today, calendar: calendar) == nil)
            assert(CheckIn.readiness(AppData(), now: today, calendar: calendar).daysNeeded == 10)
            // Due once a week.
            assert(CheckIn.isDue(data, now: today, calendar: calendar))
            CheckIn.record(suggestion, accepted: true, now: today, into: &data)
            assert(!CheckIn.isDue(data, now: ago(-6), calendar: calendar) && CheckIn.isDue(data, now: ago(-7), calendar: calendar))
            assert(data.isValid && CheckIn.headline(suggestion).hasPrefix("You're losing"))
            // The pace follows a weight goal until one is chosen.
            data.weightGoal = WeightGoal(kg: 75, startKg: 85, set: ago(40))
            assert(CheckIn.pace(data, now: today) == -0.5)
            data.checkInPace = -0.25
            assert(CheckIn.pace(data, now: today) == -0.25)
            data.checkInPace = -3
            assert(!data.isValid)
        }

        // Meal plans: planned meals count for nothing until logged, then move into the log.
        do {
            let today = calendar.date(from: DateComponents(year: 2026, month: 10, day: 13, hour: 9))!
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
            var data = AppData()
            let oats = Food(id: "oats", name: "Oats", kj: 1600, cal: 380, p: 14)
            MealPlan.add([Portion(food: oats)], name: "Oats", mealTime: .breakfast, on: dayKey(tomorrow), to: &data)
            MealPlan.add([Portion(food: oats, quantity: 2)], name: "More oats", mealTime: .lunch, on: dayKey(tomorrow), to: &data)
            assert(data.isValid && MealPlan.entries(data, on: dayKey(tomorrow)).count == 2 && data.logs.isEmpty)
            assert(MealPlan.summary(MealPlan.entries(data, on: dayKey(tomorrow)), goals: Goals()) == "1,140 of 2,200 Cal · 42 of 150 g protein")
            assert(MealPlan.asLogged(data, day: dayKey(tomorrow)).logs[dayKey(tomorrow)]?.count == 2)
            let first = MealPlan.entries(data, on: dayKey(tomorrow))[0]
            MealPlan.log([first.id], on: dayKey(tomorrow), at: tomorrow, goals: Goals(), into: &data)
            assert(data.logs[dayKey(tomorrow)]?.map(\.name) == ["Oats"] && data.logs[dayKey(tomorrow)]?[0].mealTime == .breakfast)
            assert(MealPlan.entries(data, on: dayKey(tomorrow)).map(\.name) == ["More oats"] && data.dayGoals[dayKey(tomorrow)] != nil)
            MealPlan.remove(MealPlan.entries(data, on: dayKey(tomorrow))[0].id, on: dayKey(tomorrow), from: &data)
            assert(data.plans == nil)
            MealPlan.add([Portion(food: oats)], name: "Old", mealTime: .dinner, on: dayKey(calendar.date(byAdding: .day, value: -2, to: today)!), to: &data)
            MealPlan.pruned(&data, now: today)
            assert(data.plans == nil && MealPlan.days(from: today, calendar: calendar).count == 7)
            // Plans and check-ins merge across devices.
            var other = AppData()
            MealPlan.add([Portion(food: oats)], name: "Oats", mealTime: .breakfast, on: dayKey(tomorrow), to: &other)
            other.checkInPace = -0.5
            let merged = AppStore.merged(data, other)
            assert(merged.plans?[dayKey(tomorrow)]?.count == 1 && merged.checkInPace == -0.5 && merged.isValid)
        }

        // iCloud merge when both devices changed: this device's edits since the last sync win, the other device's win elsewhere.
        do {
            let rice = Food(id: "rice", name: "Rice", kj: 840, cal: 200, p: 4)
            var base = AppData()
            let edited = LogEntry(name: "Lunch", items: [Portion(food: rice)], time: Date(timeIntervalSince1970: 1_790_000_000))
            let untouched = LogEntry(name: "Dinner", items: [Portion(food: rice)], time: Date(timeIntervalSince1970: 1_790_020_000))
            let moved = LogEntry(name: "Snack", items: [Portion(food: rice)], time: Date(timeIntervalSince1970: 1_790_030_000))
            base.logs["2026-10-01"] = [edited, untouched, moved]
            base.foods = [Food(id: "mine-1", name: "Shake", kj: 840, cal: 200, p: 30)]
            base.water = ["2026-10-01": 1000]
            // Here: lunch doubled, the snack moved to the next day, the shake renamed and water taken off.
            var local = base
            local.logs["2026-10-01"]![0].items[0].quantity = 2
            local.logs["2026-10-01"]!.removeAll { $0.id == moved.id }
            local.logs["2026-10-02"] = [moved]
            local.foods[0].name = "Protein shake"
            local.water = ["2026-10-01": 500]
            // The other device: dinner halved, and an unchanged copy of everything else.
            var remote = base
            remote.logs["2026-10-01"]![1].items[0].quantity = 0.5
            let merged = AppStore.keepingLocalEdits(AppStore.merged(local, remote), local: local, base: base)
            let day = merged.logs["2026-10-01"] ?? []
            assert(day.first { $0.id == edited.id }?.items[0].quantity == 2, "this device's edit kept")
            assert(day.first { $0.id == untouched.id }?.items[0].quantity == 0.5, "the other device's edit kept")
            assert(!day.contains { $0.id == moved.id } && merged.logs["2026-10-02"]?.map(\.id) == [moved.id], "moved, not copied")
            assert(merged.foods.map(\.name) == ["Protein shake"] && merged.water?["2026-10-01"] == 500 && merged.isValid)
            // Without this device's changes, the other device's copy wins as before.
            assert(AppStore.keepingLocalEdits(AppStore.merged(base, remote), local: base, base: base).logs["2026-10-01"]?[1].items[0].quantity == 0.5)
        }

        // Insights: patterns from the log, only when there's enough to go on.
        do {
            let monday = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1))!
            func on(_ n: Int, _ hour: Int) -> Date { calendar.date(byAdding: .hour, value: hour, to: calendar.date(byAdding: .day, value: n, to: monday)!)! }
            let oats = Food(id: "oats", name: "Oats", kj: 1670, cal: 400, p: 40), plate = Food(id: "plate", name: "Chicken and rice", kj: 3350, cal: 800, p: 60)
            let zinger = Food(id: "kfc:zinger", chain: "kfc", name: "Zinger Box", kj: 5440, cal: 1300, p: 40), pizza = Food(id: "pizza", name: "Pizza", kj: 5440, cal: 1300, p: 60)
            var data = AppData()
            for n in 0..<28 {
                let weekend = calendar.isDateInWeekend(on(n, 0))
                data.logs[dayKey(on(n, 0))] = weekend
                    ? [LogEntry(name: "Zinger", items: [Portion(food: zinger)], time: on(n, 13), mealTime: .lunch),
                       LogEntry(name: "Pizza", items: [Portion(food: pizza)], time: on(n, 19), mealTime: .dinner)]
                    : [LogEntry(name: "Oats", items: [Portion(food: oats)], time: on(n, 8), mealTime: .breakfast),
                       LogEntry(name: "Lunch", items: [Portion(food: plate)], time: on(n, 12), mealTime: .lunch),
                       LogEntry(name: "Dinner", items: [Portion(food: plate)], time: on(n, 18), mealTime: .dinner)]
            }
            let found = Insights.make(data, goals: Goals(), days: 28, ending: on(27, 0), calendar: calendar)
            assert(found.count == 4 && found[0].id == "breakfast")
            assert(found[0].text == "Days you log breakfast, you hit your protein target 100% of the time, against 0% without.")
            assert(found.contains { $0.id == "over-food" && $0.text.hasSuffix("is on 8 of the 8 days you went over your calories.") })
            let all = Insights.make(data, goals: Goals(), days: 28, ending: on(27, 0), calendar: calendar, limit: 10)
            assert(all.contains { $0.text == "Weekends average 600 Cal more than weekdays." })
            assert(all.contains { $0.text == "Days with takeaway average 600 Cal more than days without." })
            assert(all.contains { $0.id == "weekday" && $0.text.contains("biggest day, averaging 2,600 Cal") })
            assert(!all.contains { $0.id == "late" || $0.id == "low-protein" })
            // Late eating shows once a quarter of calories come after 8 pm.
            var late = data
            for n in 0..<28 where calendar.isDateInWeekend(on(n, 0)) { late.logs[dayKey(on(n, 0))]?[1].time = on(n, 21) }
            for n in 0..<28 where !calendar.isDateInWeekend(on(n, 0)) { late.logs[dayKey(on(n, 0))]?[2].time = on(n, 21) }
            assert(Insights.make(late, goals: Goals(), days: 28, ending: on(27, 0), calendar: calendar, limit: 10).contains { $0.text == "45% of your calories come after 8 pm." })
            // Too little logged: nothing to say. Steady days: nothing either.
            var few = AppData(); few.logs = Dictionary(uniqueKeysWithValues: data.logs.sorted { $0.key < $1.key }.prefix(4).map { ($0.key, $0.value) })
            assert(Insights.make(few, goals: Goals(), days: 28, ending: on(27, 0), calendar: calendar).isEmpty)
            var steady = AppData()
            for n in 0..<28 { steady.logs[dayKey(on(n, 0))] = [LogEntry(name: "Lunch", items: [Portion(food: plate)], time: on(n, 12), mealTime: .lunch)] }
            assert(Insights.make(steady, goals: Goals(), days: 28, ending: on(27, 0), calendar: calendar).isEmpty)
        }

        // Apple Watch: today's totals and the Log again options, and the requests it sends back.
        do {
            let root2 = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root2) }
            let watchStore = AppStore(url: root2.appending(path: "state.json"), catalogURL: nil, legacyURL: nil, everydayURL: nil)
            let bar = Food(id: "bar", name: "Protein bar", kj: 840, cal: 200, p: 20)
            watchStore.togglePin(bar)
            let now = Date()
            watchStore.log([Portion(food: bar)], name: "Protein bar", date: now, mealTime: .snacks)
            watchStore.addWater(500, on: now)
            let snapshot = watchStore.watchSnapshot(now: now)
            assert(snapshot.day == dayKey(now) && snapshot.calories == 200 && snapshot.protein == 20 && snapshot.calorieTarget == 2200 && snapshot.caloriesLeft == 2000)
            assert(snapshot.water == 500 && snapshot.waterTarget == Water.defaultTarget && snapshot.glass == Water.defaultGlass)
            let pin = snapshot.options.first { $0.id == "pin:bar" }!
            assert(pin.protein == 20 && pin.loggedToday)
            // Round trip through the application context.
            assert(WatchSnapshot(context: snapshot.context) == snapshot && WatchSnapshot(context: [:]) == nil)
            // Shown straight away on the watch, and a new day starts from nothing.
            let logged = snapshot.logging(WatchSnapshot.Option(id: "pin:bar", name: "Protein bar", calories: 200, protein: 20, loggedToday: false))
            assert(logged.calories == 400 && logged.protein == 40)
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
            let fresh = snapshot.current(on: tomorrow)
            assert(fresh.calories == 0 && fresh.water == 0 && fresh.options.allSatisfy { !$0.loggedToday } && fresh.calorieTarget == 2200)
            assert(snapshot.current(on: now) == snapshot && snapshot.addingWater(-1000).water == 0)
            // Calories burnt reach the watch for the complication, and only from today.
            assert(snapshot.energy == nil)
            watchStore.updateActiveEnergy([dayKey(now): 412.4, dayKey(tomorrow): 99], now: now)
            let burntSnapshot = watchStore.watchSnapshot(now: now)
            assert(burntSnapshot.energy == 412.4 && WatchSnapshot(context: burntSnapshot.context) == burntSnapshot)
            assert(burntSnapshot.current(on: tomorrow).energy == nil && WatchStorage.complicationsDiffer(snapshot, burntSnapshot))
            assert(WatchRequest(message: WatchRequest.log("pin:bar").message) == .log("pin:bar"))
            assert(WatchRequest(message: WatchRequest.water(250).message) == .water(250))
            // One tap sent two ways, as when a message fails and falls back to the queue, only counts once.
            assert(WatchRequest(message: WatchRequest.water(250).message(id: "a")) == .water(250))
            var handled = WatchRequestLog()
            assert(handled.isNew("a") && !handled.isNew("a") && handled.isNew("b") && handled.isNew(nil) && handled.isNew(nil))
            // Complication updates are limited, so they're only spent when a figure on the watch face changes.
            assert(WatchStorage.complicationsDiffer(nil, snapshot) && !WatchStorage.complicationsDiffer(snapshot, snapshot))
            var optionsOnly = snapshot; optionsOnly.options = []
            assert(!WatchStorage.complicationsDiffer(snapshot, optionsOnly) && WatchStorage.complicationsDiffer(snapshot, logged))
            assert(WatchStorage.complicationsDiffer(snapshot, snapshot.addingWater(250)) && WatchStorage.complicationsDiffer(snapshot, fresh))
            // The app and protein colours go to the watch, survive the day turning over, and redraw the complications when changed.
            var coloured = snapshot; coloured.accent = "#FF6B6B"; coloured.proteinColour = "#5AC8FA"
            assert(WatchSnapshot(context: coloured.context) == coloured && coloured.current(on: tomorrow).accent == "#FF6B6B")
            assert(WatchStorage.complicationsDiffer(snapshot, coloured) && coloured.addingWater(250).proteinColour == "#5AC8FA")
            // The Planned widget: today's plan in meal order, logged by its option, and gone once logged.
            let toast = Food(id: "toast", name: "Toast", kj: 630, cal: 150, p: 5)
            watchStore.plan([Portion(food: bar)], name: "Bar for dinner", mealTime: .dinner, on: now)
            watchStore.plan([Portion(food: toast)], name: "Toast", mealTime: .breakfast, on: now)
            let plannedNow = watchStore.plannedOptions(now: now)
            assert(plannedNow.map(\.name) == ["Toast", "Bar for dinner"] && plannedNow[0].calories == 150 && plannedNow[0].id.hasPrefix("plan:"))
            var widgetSnapshot = watchStore.data.widgetCalories
            widgetSnapshot.planned = plannedNow; widgetSnapshot.plannedDay = dayKey(now)
            assert(widgetSnapshot.plannedMeals(on: now).count == 2 && widgetSnapshot.plannedMeals(on: tomorrow).isEmpty)
            // Tomorrow's plan rides along, so the widget isn't empty after midnight.
            watchStore.plan([Portion(food: toast)], name: "Toast tomorrow", mealTime: .breakfast, on: tomorrow)
            widgetSnapshot.plannedNext = watchStore.plannedOptions(now: tomorrow); widgetSnapshot.plannedNextDay = dayKey(tomorrow)
            assert(widgetSnapshot.plannedMeals(on: tomorrow).map(\.name) == ["Toast tomorrow"] && widgetSnapshot.plannedMeals(on: now).count == 2)
            let tomorrowTap = widgetSnapshot.plannedNext![0].id
            assert(widgetSnapshot.applying(tomorrowTap, at: tomorrow)?.plannedMeals(on: tomorrow).isEmpty == true)
            assert(widgetSnapshot.kindsChanged(from: { var old = widgetSnapshot; old.plannedNext = nil; return old }()) == [WidgetCalories.plannedKind])
            let before = watchStore.data.logs[dayKey(now)]?.count ?? 0
            assert(watchStore.logAgain(plannedNow[0].id, at: now))
            assert(watchStore.data.logs[dayKey(now)]?.count == before + 1 && watchStore.plannedOptions(now: now).map(\.name) == ["Bar for dinner"])
            assert(!watchStore.logAgain(plannedNow[0].id, at: now) && !watchStore.logAgain("plan:not-an-id", at: now))
            assert(WatchRequest(message: ["water": 99999.0]) == nil && WatchRequest(message: ["log": ""]) == nil && WatchRequest(message: [:]) == nil)
            // The Fasting widget: start and end buttons, shown on the widget at once and logged by Leanrrr from the queue.
            assert(WidgetCalories.fastStartTime(WidgetCalories.fastStartOption(), tappedAt: now) == now)
            let planned = now.addingTimeInterval(-3600)
            assert(abs(WidgetCalories.fastStartTime(WidgetCalories.fastStartOption(from: planned), tappedAt: now)!.timeIntervalSince(planned)) < 1)
            assert(WidgetCalories.fastStartTime(WidgetCalories.fastStartOption(from: now.addingTimeInterval(60)), tappedAt: now) == nil)
            assert(WidgetCalories.fastStartTime(WidgetCalories.fastStartOption(from: now.addingTimeInterval(-3 * 86400)), tappedAt: now) == nil)
            assert(WidgetCalories.fastStartTime("water:250", tappedAt: now) == nil && WidgetCalories.waterAmount("fast:start") == nil)
            var fastSnapshot = watchStore.data.widgetCalories
            fastSnapshot.fastGoal = 14; fastSnapshot.fastFrom = 20 * 60
            let fasting = fastSnapshot.applying("fast:start", at: now)!
            assert(fasting.fastStart == now && fasting.fastGoalHours == 14 && fasting.fastPlanName == "14:10")
            assert(fasting.fastGoalTime == now.addingTimeInterval(14 * 3600) && fasting.fastDue(at: now) == nil)
            assert(fasting.applying("fast:start", at: now) == nil && fastSnapshot.applying("fast:end", at: now) == nil)
            assert(fasting.kindsChanged(from: fastSnapshot) == [WidgetCalories.fastingKind])
            let ended = fasting.applying("fast:end", at: now.addingTimeInterval(3600))!
            assert(ended.fastStart == nil && ended.fastGoalHours == nil && ended.fastLastEnd == now.addingTimeInterval(3600))
            assert(fasting.applying("fast:end", at: now.addingTimeInterval(30))?.fastLastEnd == nil)   // a mis-tap isn't a fast
            fastSnapshot.fastingAllowed = false
            assert(fastSnapshot.applying("fast:start", at: now) == nil)
            // Between fasts, the planned start is offered until the planned fast would be over.
            fastSnapshot.fastingAllowed = nil
            let eightPM = Calendar.current.startOfDay(for: now).addingTimeInterval(20 * 3600)
            assert(fastSnapshot.fastDue(at: eightPM.addingTimeInterval(1800)) == eightPM)
            assert(fastSnapshot.fastDue(at: eightPM.addingTimeInterval(-1800)) == nil)
            assert(fastSnapshot.fastDue(at: eightPM.addingTimeInterval(15 * 3600)) == nil)
            assert(fastSnapshot.fastChanges(after: eightPM.addingTimeInterval(-1800)).first == eightPM.addingTimeInterval(60))
            if Fasting.current(watchStore.data) == nil {
                assert(watchStore.logAgain(WidgetCalories.fastStartOption(from: planned), at: now) && Fasting.current(watchStore.data)?.start == Date(timeIntervalSince1970: planned.timeIntervalSince1970.rounded(.down)))
                assert(!watchStore.logAgain("fast:start", at: now) && watchStore.logAgain("fast:end", at: now) && Fasting.current(watchStore.data) == nil)
                assert(!watchStore.logAgain("fast:end", at: now))
            }
            // The Water widget's button adds a glass to the day it's tapped; odd amounts are refused.
            assert(WidgetCalories.waterOption(250) == "water:250" && WidgetCalories.waterAmount("water:250") == 250)
            assert(WidgetCalories.waterAmount("water:0") == nil && WidgetCalories.waterAmount("water:5000") == nil && WidgetCalories.waterAmount("pin:x") == nil)
            let waterBefore = Water.total(watchStore.data, on: dayKey(now))
            assert(watchStore.logAgain("water:250", at: now) && Water.total(watchStore.data, on: dayKey(now)) == waterBefore + 250)
            var waterSnapshot = watchStore.data.widgetCalories
            waterSnapshot.water = [dayKey(now): 750]; waterSnapshot.waterTarget = 2000
            assert(waterSnapshot.isValid && waterSnapshot.waterDrunk(on: now) == 750 && waterSnapshot.waterDrunk(on: tomorrow) == 0)
            waterSnapshot.water = [dayKey(now): -1]
            assert(!waterSnapshot.isValid)
        }

        rowFoldChecks()

        print("App checks passed: catalogue, migration, persistence, backups, recipes, history, label parsing, finder, weight trend, calculator units, quick log, search, Siri answers, reminders, weekly review, CSV export, menu updates, undo, pinned foods, the Log again widget, saving scans, late-night reminders, delivery, iCloud health rules, deleting all data, the policies, everyday foods, customised orders, photo and Visual Intelligence matching, widget goal colours, Premium access rules, Siri logging and editing saved and logged meals, water, measurements, progress photos, fibre and sodium nudges, steps, the progress breakdown, what fits what's left, meals in words, recipe ingredients, recipe pages, weekly check-ins, meal plans, Apple Watch, insights, the Planned and Water widgets, dietary needs, Ask Leanr and no prices (\(Date().timeIntervalSince(start).formatted())s).")
    }
}


/// The fold on a partly open iPhone Duo: the numbers are the inner screen's 40 pt fold in a row 805 pt wide.
private func rowFoldChecks() {
    // A fold that misses the row, or leaves too little room on one side, is left alone.
    assert(RowFold(left: 100, right: 140, rowWidth: 805) == nil)
    assert(RowFold(left: 900, right: 940, rowWidth: 805) == nil)
    assert(RowFold(left: 415, right: 455, rowWidth: 600) == nil)
    guard let fold = RowFold(left: 415, right: 455, rowWidth: 805) else { return assertionFailure() }

    // Four views split evenly and meet the fold's edges; an odd count keeps the extra one on the left.
    let four = fold.columns(width: 805, count: 4, spacing: 10)
    assert(four.count == 4 && abs(four[1].x + four[1].width - 415) < 0.01 && four[2].x == 455 && abs(four[3].x + four[3].width - 805) < 0.01)
    let three = fold.columns(width: 805, count: 3, spacing: 10)
    assert(three.count == 3 && three[2].x == 455 && three[1].x < 415)
    assert(fold.columns(width: 805, count: 1, spacing: 10).count == 1)
    assert(fold.columns(width: 805, count: 0, spacing: 10).isEmpty)

    // Zero and unbounded proposals still give real, non-negative sizes.
    for proposed in [nil, 0, CGFloat.infinity] as [CGFloat?] {
        let width = fold.width(proposed: proposed)
        assert(width.isFinite && width >= 455)
        assert(fold.columns(width: width, count: 4, spacing: 10).allSatisfy { $0.x.isFinite && $0.width.isFinite && $0.width >= 0 })
    }
    assert(fold.columns(width: 0, count: 4, spacing: 10).allSatisfy { $0.x.isFinite && $0.width >= 0 })
    assert(fold.columns(width: .infinity, count: 4, spacing: 10).allSatisfy { $0.x.isFinite && $0.width.isFinite })

    // A middle label near the fold moves away from it, and the control never outgrows the row.
    assert(fold.middleLabelFit?.leading == true && fold.middleLabelFit?.width == 734)
    let mirrored = RowFold(left: 339, right: 379, rowWidth: 805)
    assert(mirrored?.middleLabelFit?.leading == false && mirrored?.middleLabelFit?.width == 756)
    assert(RowFold(left: 415, right: 455, rowWidth: 650)?.middleLabelFit == nil)
    for left in stride(from: CGFloat(180), through: 585, by: 5) {
        if let fit = RowFold(left: left, right: left + 40, rowWidth: 805)?.middleLabelFit { assert(fit.width > 0 && fit.width <= 805) }
    }
}


private extension FeatureTipState {
    /// This state with a tip having been put up `day` days after day 0.
    func applyingShown(_ tip: FeatureTip, at day: Int, _ date: (Int) -> Date) -> FeatureTipState {
        var copy = self; copy.shownAt[tip.rawValue] = date(day); return copy
    }
}
