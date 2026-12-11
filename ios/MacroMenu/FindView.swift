import SwiftUI

struct FindView: View {
    @Environment(AppStore.self) private var store
    @Environment(Navigator.self) private var nav
    @Environment(LocationStore.self) private var location
    @State private var query = FindQuery()
    @State private var matches: [MealMatch] = []
    @State private var searching = false
    @State private var initialized = false
    @State private var searchID = UUID()
    @State private var asking: String?
    @State private var searchingFoods = false
    @State private var browsing = false
    @State private var spinning = false
    @State private var cooking = false
    @State private var moreOpen = false
    @AppStorage(DietFilter.storageKey) private var dietRaw = ""
    @AppStorage(RestaurantOrder.storageKey) private var restaurantOrder = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        LeanrList {
            Section {
                // Search foods: looks like a search box and opens the food search with the keyboard up.
                Button { searchingFoods = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.tint).accessibilityHidden(true)
                        Text("Food, product or restaurant").foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 4).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search foods")
                .accessibilityHint("Macros for menu items, everyday foods and packaged products")
            }
            // One scrolling line of shortcuts instead of tiles, so the order finder starts higher up the screen.
            Section {
                ChipRow {
                    // Ask Leanr: a question in plain words, answered by the order finder.
                    ActionPill(title: String(localized: "Ask Leanrrr"), systemImage: "sparkles") { asking = "" }
                        .accessibilityHint("Ask for something like high protein, no dairy and get matching orders")
                    ActionPill(title: String(localized: "Best choices"), systemImage: "chart.bar.xaxis") { browsing = true }
                        .accessibilityHint("Browse foods ranked by protein or calories")
                    ActionPill(title: String(localized: "Takeaway roulette"), systemImage: "dice") { spinning = true }
                        .accessibilityHint("Spin a wheel for a dinner that fits what's left today")
                    if store.region.hasCopycatKitchen {
                        ActionPill(title: String(localized: "Copycat Kitchen"), systemImage: "frying.pan") { cooking = true }
                            .accessibilityHint("Home versions of takeaway favourites, compared to the real thing")
                    }
                }
            }
            Section {
                // Set here rather than on a change of value, so a restaurant opened from elsewhere keeps its choice.
                if !store.supermarketChains.isEmpty {
                    Picker("Where from", selection: Binding(get: { query.supermarket }, set: { query.supermarket = $0; query.chains = [] })) {
                        Text("Takeaway").tag(false); Text("Supermarket").tag(true)
                    }.pickerStyle(.segmented)
                        .listRowSeparator(.hidden)
                }
                // Pairs sit side by side, and stack at the largest text sizes so numbers and labels stay whole.
                let big = typeSize.isAccessibilitySize
                FoldRow { fold in
                    let pair = big ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout.columns(spacing: 10, fold: fold)
                    pair {
                        StatField(title: String(localized: "Calories up to"), unit: String(localized: "Cal", comment: "Abbreviation for calories"), value: $query.calories)
                        StatField(title: String(localized: "Protein target"), unit: String(localized: "g", comment: "Abbreviation for grams"), value: $query.protein)
                    }
                }
                .listRowSeparator(.hidden)
                (big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())) {
                    Picker("Items per order", selection: $query.maxItems) { ForEach(1...3, id: \.self) { Text("Up to \($0) items").tag($0) } }
                    if !big { Spacer() }
                    Picker("Rank by", selection: $query.sort) {
                        Text("Closest fit").tag("fit"); Text("Lowest calories").tag("lean"); Text("Most protein").tag("protein")
                    }
                }.pickerStyle(.menu).labelsHidden()
                DisclosureGroup(isExpanded: $moreOpen) {
                    if !query.supermarket {
                        Toggle(isOn: $query.customise) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Customise items to fit")
                                Text("Take off sauce or cheese, or add another patty or fillet").font(.roboto(.caption)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    OptionalNumberField(title: String(localized: "Carbs up to (g)"), value: $query.carbs)
                    OptionalNumberField(title: String(localized: "Fat up to (g)"), value: $query.fat)
                    Text("Macro limits leave out items with missing values.").font(.roboto(.caption)).foregroundStyle(.secondary)
                    NavigationLink { DietNeedsView() } label: {
                        LabeledContent {
                            Text(query.diet.isEmpty ? String(localized: "None") : query.diet.summary).lineLimit(2).multilineTextAlignment(.trailing)
                        } label: { Label("Dietary needs", systemImage: "leaf") }
                    }
                } label: {
                    LabeledContent("More options", value: moreSummary)
                }
            } header: {
                HStack {
                    Text(query.supermarket ? "Ready meals and snacks that fit" : "An order that fits")
                    Spacer()
                    Button { useRemaining() } label: { Label("Use what's left today", systemImage: "arrow.down.forward.circle") }
                        .font(.roboto(.subheadline, weight: .medium)).textCase(nil)
                }
            }
            Section {
                ChipRow {
                    Chip(title: String(localized: "All"), selected: query.chains.isEmpty) { query.chains = [] }
                    ForEach(query.supermarket ? store.supermarketChains : RestaurantOrder.sorted(store.catalog.chains, raw: restaurantOrder)) { chain in
                        Chip(title: chain.name, selected: query.chains.contains(chain.id)) {
                            if query.chains.contains(chain.id) { query.chains.remove(chain.id) } else { query.chains.insert(chain.id) }
                        }
                    }
                }
            } header: { Text(query.supermarket ? "Supermarkets" : "Restaurants") }
            if searching {
                ForEach(0..<3, id: \.self) { index in
                    Section {
                        OrderCardSkeleton().skeleton(String(localized: "Finding orders"))
                    } header: {
                        if index == 0 { Text("Finding combinations…") }
                    }
                }
            } else if matches.isEmpty {
                Section("No suggestions") {
                    ContentUnavailableView("No matching orders", systemImage: "magnifyingglass",
                                           description: Text(emptyMessage))
                }
            } else {
                ForEach(Array(matches.enumerated()), id: \.element.id) { index, match in
                    Section {
                        OrderMatchCard(match: match, protein: query.protein)
                    } header: {
                        if index == 0 { Text("\(matches.count) suggested orders") }
                    }
                }
            }
        }
        .navigationTitle("Find a meal")
        .navigationDestination(isPresented: $searchingFoods) { BrowseView(startSearching: true) }
        .navigationDestination(isPresented: $browsing) { BrowseView() }
        .navigationDestination(isPresented: $spinning) { RouletteView() }
        .navigationDestination(isPresented: $cooking) { CopycatKitchenView() }
        .navigationDestination(item: $asking) { text in AskLeanrView(question: text).onAppear { FeatureTips.markUsed(.askLeanr) } }
        .toolbar { NavigationLink { SourcesView() } label: { Image(systemName: "info.circle") }.accessibilityLabel("Menu sources") }
        .onAppear { if !initialized { query.calories = store.goals.mealCal; query.protein = store.goals.mealProtein; initialized = true } }
        .onChange(of: dietRaw, initial: true) { query.diet = DietFilter(raw: dietRaw) }
        .onChange(of: nav.findChain, initial: true) { if let chain = nav.findChain { query.supermarket = false; query.chains = [chain]; nav.findChain = nil } }
        .onChange(of: store.data.foods) { searchID = UUID() }
        // Another country's menus: restaurants picked from the old ones no longer exist.
        .onChange(of: store.region) { query.supermarket = false; query.chains = []; searchID = UUID() }
        .task(id: SearchKey(query: query, refresh: searchID)) { await search() }
        // The closest restaurant of each chain, once location is allowed (it's never asked for here).
        .task(id: location.location?.timestamp) {
            if location.isAuthorized { await location.load(Array(Set(matches.map(\.chain)))) }
        }
    }
    private struct SearchKey: Equatable { var query: FindQuery; var refresh: UUID }
    private var emptyMessage: String {
        if query.supermarket {
            return query.diet.isEmpty ? String(localized: "Try more calories or a lower protein target.") : String(localized: "Supermarket products aren't checked against dietary needs, so turn those off in More options to see them.")
        }
        return query.diet.isEmpty ? String(localized: "Try more calories or different restaurants.")
            : String(localized: "Try more calories or different restaurants. Dietary needs leave out items whose restaurant doesn't say what's in them.")
    }
    /// What is set inside "More options", so a closed section still tells you when a filter is on.
    private var moreSummary: String {
        var parts: [String] = []
        if !query.customise && !query.supermarket { parts.append(String(localized: "No customising")) }
        if query.carbs != nil || query.fat != nil { parts.append(String(localized: "Macro limits")) }
        if !query.diet.isEmpty { parts.append(String(localized: "Dietary needs")) }
        return parts.isEmpty ? (query.supermarket ? String(localized: "None") : String(localized: "Customising")) : parts.joined(separator: ", ")
    }

    private func useRemaining() {
        let total = Nutrition((store.data.logs[dayKey(Date())] ?? []).flatMap(\.items))
        query.calories = max(0, (store.goals.values["cal"] ?? 2200) - total.cal)
        query.protein = max(0, (store.goals.values["p"] ?? 150) - total.p)
    }
    private func search() async {
        searching = true
        let request = query, foods = store.orderFoods(for: request)
        let work = Task.detached(priority: .userInitiated) { MealFinder.find(foods, query: request) }
        let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        if !Task.isCancelled {
            matches = result; searching = false
            if location.isAuthorized, request.supermarket { await location.load(Array(Set(result.map(\.chain)))) }
        }
    }
}

/// One suggested order: where, what, whether it meets protein, and buttons to log or share it.
struct OrderMatchCard: View {
    @Environment(AppStore.self) private var store
    let match: MealMatch
    /// The protein target, for the "met" or "short" badge; nil hides it.
    let protein: Double?
    /// The meal "Log it" goes to; nil goes by the clock.
    var mealTime: MealTime?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(store.chainName(match.chain).uppercased()).font(.roboto(.caption, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if let protein {
                    let met = match.total.p >= protein
                    Text(met ? "Protein target met" : "\((protein - match.total.p).number) g short")
                        .font(.roboto(.caption, weight: .medium)).foregroundStyle(met ? .green : .orange)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background((met ? Color.green : Color.orange).opacity(0.15), in: Capsule())
                }
            }
            NavigationLink { OrderDetailView(match: match) } label: {
                Text(match.items.map { $0.food.name }.joined(separator: " + ")).font(.roboto(.headline)).balanced()
            }
            if match.customised > 0 {
                Label("Ask for these changes when you order", systemImage: "slider.horizontal.3")
                    .font(.roboto(.caption)).foregroundStyle(.secondary)
            }
            NearestPlaceLine(chain: match.chain)
            NutritionView(total: match.total, details: false)
            HStack {
                let name = match.items.map(\.food.name).joined(separator: " + ")
                Button("Log it") { store.logNow(match.items, name: name, mealTime: mealTime ?? .suggested()) }.buttonStyle(.borderedProminent)
                    .contextMenu { YesterdayMenu { store.logNow(match.items, name: name, mealTime: $0, yesterday: true) } }
                Button("Add to meal") { store.add(match.items) }.buttonStyle(.bordered)
                ShareLink(item: mealText(String(localized: "Suggested order"), match.items)) { Image(systemName: "square.and.arrow.up") }.buttonStyle(.bordered).accessibilityLabel("Share order")
            }
        }.padding(.vertical, 6)
    }
}

struct BrowseView: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @State private var chain = "all"
    @State private var category = "all"
    @State private var sort = "density"
    @AppStorage(RecentSearches.storageKey) private var recent = ""
    @AppStorage(DietFilter.storageKey) private var dietRaw = ""
    @AppStorage(RestaurantOrder.storageKey) private var restaurantOrder = ""
    var pick: ((Portion) -> Void)?
    /// What choosing a food does, for the button on its details, e.g. "Log to Lunch".
    var pickTitle = String(localized: "Use this portion")
    /// What the "+" on a row does, for VoiceOver.
    var quickAddLabel = String(localized: "Log")
    /// Opens with the keyboard up, for the Search foods row.
    var startSearching = false
    /// Words to search for straight away, such as a food seen in a photo.
    var initialSearch = ""
    /// A restaurant to open on, such as the one the meal being built comes from.
    var startChain: String?
    @State private var startedOnChain = false
    @State private var searchShown = false
    /// Bumped by the keyboard's Search key when nothing on a menu matches, to search packaged foods instead.
    @State private var searchPackaged = 0
    /// The Search key was pressed before the menu results were ready; decide once they are.
    @State private var submitted = false
    static let categories = [("all", String(localized: "All items")), ("main", String(localized: "Mains")), ("breakfast", String(localized: "Breakfast")), ("side", String(localized: "Sides")), ("snack", String(localized: "Snacks")), ("drink", String(localized: "Drinks")), ("sweet", String(localized: "Desserts")), ("extra", String(localized: "Extras"))]
    /// Where the "+" on a row logs to, when nothing else is choosing the food.
    @State private var yesterday = false
    @State private var meal = MealTime.suggested()
    @State private var logNote: LogNote?
    @State private var rows: [Food] = []
    /// Matches left out by the dietary needs, when none are left.
    @State private var hidden = 0
    /// The request the rows were worked out for; nil until the first list is ready.
    @State private var shown: FoodSearch.Browse?
    private var request: FoodSearch.Browse { .init(search: search, chain: chain, category: category, sort: sort, mineFirst: true) }
    /// Also redo the list when your own foods change or the menu loads.
    private struct Key: Equatable { var request: FoodSearch.Browse; var custom: [Food]; var catalog: String; var diet: String; var community: Int }

    private func update(_ request: FoodSearch.Browse) async {
        // Wait for a pause in typing so each keystroke doesn't start a new search.
        if let shown, shown.search != request.search, !request.search.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }
        guard !Task.isCancelled else { return }
        // Dietary needs from Find leave out items that don't fit, or whose restaurant doesn't say.
        let diet = DietFilter(raw: dietRaw)
        let all = store.searchFoods
        let foods = diet.isEmpty ? all : all.filter(diet.allows)
        let names = store.searchChainNames
        let work = Task.detached(priority: .userInitiated) {
            let found = FoodSearch.browse(foods, chainNames: names, request: request)
            // When the needs leave nothing, say so, rather than suggest a spelling mistake.
            let hidden = found.isEmpty && !diet.isEmpty && !request.search.isEmpty ? FoodSearch.browse(all, chainNames: names, request: request).count : 0
            return (found, hidden)
        }
        let (result, hiddenCount) = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        if !Task.isCancelled {
            rows = result; shown = request; hidden = hiddenCount
            if submitted { submitted = false; if result.isEmpty { searchPackaged += 1 } }
        }
    }

    /// One serving, without opening the food: handed to whoever is choosing, or logged to today.
    private func quickAdd(_ food: Food) {
        recent = RecentSearches.adding(shown?.search ?? search, to: recent)
        let go = { if let pick { pick(Portion(food: food)) } else { store.logNow([Portion(food: food)], name: food.name, mealTime: meal, yesterday: yesterday) } }
        if let note = store.logNote(for: [Portion(food: food)], then: go) { logNote = note } else { go() }
    }

    var body: some View {
        LeanrList {
            if pick == nil {
                Section {
                    LogTargetPicker(yesterday: $yesterday, meal: $meal)
                } footer: { Text("Tap + on a food to log it there. Pick Yesterday for something you forgot.") }
            }
            Section {
                // Opened on a restaurant: its chip leads the row, so it's clear why the list is narrowed.
                let places = store.supermarketChains + store.catalog.chains
                let lead = places.first { $0.id == startChain }
                // Then the restaurants you put first in Settings, ahead of everything else.
                let favourites = RestaurantOrder.favourites(store.catalog.chains, raw: restaurantOrder).filter { $0.id != lead?.id }
                let rest = places.filter { place in place.id != lead?.id && !favourites.contains { $0.id == place.id } }
                ChipRow {
                    if let lead { Chip(title: lead.name, selected: chain == lead.id) { chain = chain == lead.id ? "all" : lead.id } }
                    Chip(title: String(localized: "All"), selected: chain == "all") { chain = "all" }
                    ForEach(favourites) { item in Chip(title: item.name, selected: chain == item.id) { chain = chain == item.id ? "all" : item.id } }
                    Chip(title: String(localized: "Everyday foods"), selected: chain == Food.everyday) { chain = chain == Food.everyday ? "all" : Food.everyday }
                    if !store.community.isEmpty {
                        Chip(title: String(localized: "Community"), selected: chain == Food.community) { chain = chain == Food.community ? "all" : Food.community }
                    }
                    ForEach(rest) { item in Chip(title: item.name, selected: chain == item.id) { chain = chain == item.id ? "all" : item.id } }
                }
                ChipRow {
                    ForEach(BrowseView.categories, id: \.0) { tag, label in Chip(title: label, selected: category == tag) { category = tag } }
                }
            }
            if search.isEmpty && chain == "all" && category == "all" {
                let pinned = store.pinnedFoods
                if !pinned.isEmpty {
                    Section {
                        ForEach(pinned) { food in
                            NavigationLink { FoodDetailView(food: food, pick: pick, pickTitle: pickTitle, logYesterday: yesterday, logMeal: pick == nil ? meal : nil) } label: {
                                FoodRow(food: food, quickAdd: { quickAdd(food) }, quickAddLabel: quickAddLabel)
                            }
                            .contextMenu { PinButton(food: food) }
                            .swipeActions { Button("Unpin", systemImage: "pin.slash") { store.togglePin(food) }.tint(.orange) }
                        }
                    } header: { Label("Pinned", systemImage: "pin.fill") }
                }
                // Pinned foods already sit above, so they don't repeat here.
                let recentFoods = QuickLog.recentFoods(logs: store.data.logs).filter { food in !pinned.contains { $0.id == food.id } }
                if !recentFoods.isEmpty {
                    Section {
                        ForEach(recentFoods) { food in
                            NavigationLink { FoodDetailView(food: food, pick: pick, pickTitle: pickTitle, logYesterday: yesterday, logMeal: pick == nil ? meal : nil) } label: {
                                FoodRow(food: food, quickAdd: { quickAdd(food) }, quickAddLabel: quickAddLabel)
                            }
                            .contextMenu { PinButton(food: food) }
                        }
                    } header: { Text("Recently logged") } footer: {
                        if pinned.isEmpty { Text("Touch and hold a food to pin it here, so your regulars stay at the top.") }
                    }
                }
            }
            PackagedFoodsSection(search: search, trigger: searchPackaged, pick: pick, pickTitle: pickTitle, logYesterday: yesterday, logMeal: meal)
            Section {
                if shown == request && rows.isEmpty {
                    if hidden > 0 {
                        ContentUnavailableView("Nothing that fits", systemImage: "leaf",
                                               description: Text("\(hidden) matches left out by your dietary needs (\(DietFilter(raw: dietRaw).summary)). Change them in Find → Dietary needs."))
                    } else {
                        ContentUnavailableView("No menu matches", systemImage: "magnifyingglass", description: Text("Search packaged foods above, or check the spelling."))
                    }
                }
                ForEach(rows) { food in
                    NavigationLink {
                        FoodDetailView(food: food, pick: pick, pickTitle: pickTitle, logYesterday: yesterday, logMeal: pick == nil ? meal : nil).onAppear { recent = RecentSearches.adding(shown?.search ?? search, to: recent) }
                    } label: { FoodRow(food: food, quickAdd: { quickAdd(food) }, quickAddLabel: quickAddLabel) }
                    .contextMenu { PinButton(food: food) }
                }
            } header: {
                HStack {
                    if shown != nil { Text("\(rows.count) foods") }
                    Spacer()
                    Picker("Sort", selection: $sort) {
                        Text("Protein per calorie").tag("density"); Text("Most protein").tag("protein"); Text("Lowest calories").tag("calories")
                        Text("Name").tag("name")
                    }.pickerStyle(.menu).labelsHidden().textCase(nil).font(.roboto(.subheadline)).fixedSize()
                }
            } footer: {
                if !dietRaw.isEmpty {
                    NavigationLink { DietNeedsView() } label: {
                        Text("Showing what fits: \(DietFilter(raw: dietRaw).summary). Change in Dietary needs.").font(.roboto(.caption))
                    }
                }
            }
        }.searchable(text: $search, isPresented: $searchShown, prompt: "Food, product or restaurant")
            .onAppear {
                if search.isEmpty && !initialSearch.isEmpty { search = initialSearch }
                // Only the first time, so tapping All and coming back from a food keeps All.
                if !startedOnChain, let startChain { chain = startChain; startedOnChain = true }
                if startSearching && search.isEmpty { searchShown = true }
            }
            .task(id: Key(request: request, custom: store.data.foods, catalog: store.catalog.revision ?? String(store.catalog.foods.count), diet: dietRaw, community: store.communityRevision)) { await update(request) }
            .searchSuggestions {
                if search.isEmpty && !recent.isEmpty {
                    Section("Recent searches") {
                        ForEach(RecentSearches.list(recent), id: \.self) { text in
                            Label(text, systemImage: "clock.arrow.circlepath").searchCompletion(text)
                        }
                        Button("Clear recent searches", role: .destructive) { recent = "" }
                    }
                }
            }
            .onSubmit(of: .search) {
                recent = RecentSearches.adding(search, to: recent)
                if shown == request { if rows.isEmpty { searchPackaged += 1 } } else { submitted = true }
            }
            .logNoteAlert($logNote, store: store)
            .navigationTitle(pick == nil ? (startSearching ? "Search foods" : "Best choices") : "Choose a food")
            .toolbar { if pick == nil { NavigationLink { SourcesView() } label: { Image(systemName: "info.circle") }.accessibilityLabel("Menu sources") } }
    }
}

/// Packaged foods from Open Food Facts for what's typed, fetched only when asked so nothing is sent while typing.
struct PackagedFoodsSection: View {
    let search: String
    /// Searches when it changes, as if the button were tapped.
    var trigger = 0
    var pick: ((Portion) -> Void)?
    var pickTitle = String(localized: "Use this portion")
    var logYesterday = false
    var logMeal: MealTime?
    /// What was searched for and what came back. Nil hits while waiting.
    private struct Results: Equatable { var terms: String; var hits: [ProductHit]?; var failed: String?; var attempt = UUID() }
    @State private var results: Results?
    /// Searches already made this session, so going back and forth doesn't ask again.
    @MainActor private static var cache: [String: [ProductHit]] = [:]

    var body: some View {
        let terms = ProductSearch.terms(search)
        if !terms.isEmpty {
            Section {
                if let results, results.terms == terms {
                    if let failed = results.failed {
                        Text(failed).foregroundStyle(.secondary)
                        Button("Try again") { start(terms) }
                    } else if let hits = results.hits {
                        if hits.isEmpty { Text("No packaged foods with nutrition found for “\(search)”.").foregroundStyle(.secondary) }
                        ForEach(hits) { hit in
                            NavigationLink {
                                ProductDetailView(hit: hit, pick: pick, pickTitle: pickTitle, logYesterday: logYesterday, logMeal: logMeal)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(hit.product.food.name).font(.roboto(.headline))
                                    Text("\(hit.product.food.cal.rounded().number) Cal · \(hit.product.food.p.tenth.number) g protein per 100 \(hit.product.unit)")
                                        .font(.roboto(.subheadline)).foregroundStyle(.secondary)
                                    ProteinScoreTag(protein: hit.product.food.p, calories: hit.product.food.cal)
                                }.padding(.vertical, 4)
                            }
                        }
                    } else {
                        ForEach(0..<3, id: \.self) { _ in RowSkeleton().skeleton(String(localized: "Searching Open Food Facts")) }
                    }
                } else {
                    Button { start(terms) } label: { Label("Search packaged foods for “\(search.trimmingCharacters(in: .whitespaces))”", systemImage: "barcode") }
                }
            } header: { Text("Packaged foods") } footer: {
                Text("From Open Food Facts, a free database anyone can edit. Only your search words are sent, and only when you tap search. Check the package before logging.")
            }
            .task(id: results?.attempt) { await run() }
            .onChange(of: trigger) { if results?.terms != terms { start(terms) } }
        }
    }

    private func start(_ terms: String) {
        results = Results(terms: terms, hits: Self.cache[terms])
    }

    private func run() async {
        guard let pending = results, pending.hits == nil, pending.failed == nil else { return }
        do {
            let hits = try await ProductSearch.search(pending.terms)
            guard !Task.isCancelled, results?.attempt == pending.attempt else { return }
            Self.cache[pending.terms] = hits
            results?.hits = hits
        } catch {
            guard !Task.isCancelled, results?.attempt == pending.attempt else { return }
            results?.failed = (error as? BarcodeLookupError)?.errorDescription ?? String(localized: "Couldn't connect to Open Food Facts. Check your internet connection and try again.")
        }
    }
}

/// One packaged food from a search: its full label from Open Food Facts, with how much you had and Log.
struct ProductDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let hit: ProductHit
    var pick: ((Portion) -> Void)?
    var pickTitle = String(localized: "Use this portion")
    var logYesterday = false
    var logMeal: MealTime?
    /// The full product page, which has serving sizes the search doesn't. Nil until it arrives, or if it can't be fetched.
    @State private var full: BarcodeProduct?
    @State private var loading = true

    var body: some View {
        let product = full ?? hit.product
        let saved = BarcodeLookup.match(hit.code, in: store.data.foods)
        let food = saved ?? product.food
        let meal = logMeal ?? MealTime.suggested()
        LeanrForm {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(food.name).font(.display(.title2)).balanced()
                    Text(saved != nil ? "In My foods · \(food.serve)" : product.per100 ? "Nutrition per 100 \(product.unit)" : "Nutrition per \(food.serve)")
                        .foregroundStyle(.secondary)
                }.padding(.vertical, 4)
                if loading { ProgressView("Getting the full label…").font(.roboto(.caption)) }
            }
            Section {
                BarcodeQuickActions(food: food, per100: saved == nil && product.per100, inMyFoods: saved != nil,
                                    mode: .log { portion in
                                        if let pick { pick(portion); return true }
                                        return store.logNow([portion], name: portion.food.name, mealTime: meal, yesterday: logYesterday)
                                    },
                                    actionTitle: pick != nil ? pickTitle : logYesterday ? String(localized: "Log to yesterday’s \(meal.title.lowercased())") : String(localized: "Log to \(meal.title)"),
                                    nutrition: .full) {
                    if pick == nil { dismiss() }
                }
                .id(food.serve + (saved?.id ?? ""))
            } footer: {
                Text("Check this matches the package. Open Food Facts is edited by volunteers.")
            }
            Section {
                Link("Source: Open Food Facts · ODbL", destination: product.sourceURL)
            }
        }
        .navigationTitle("Product").navigationBarTitleDisplayMode(.inline)
        .task {
            full = try? await BarcodeLookup.fetch(code: hit.code)
            loading = false
        }
    }
}
