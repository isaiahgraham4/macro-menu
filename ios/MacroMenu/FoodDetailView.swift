import SwiftUI

struct FoodDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private let initial: Food
    /// One of your own foods or recipes shows its latest figures, so an edit appears here at once.
    var food: Food { initial.chain == "mine" ? (store.data.foods.first { $0.id == initial.id } ?? initial) : initial }
    var pick: ((Portion) -> Void)?
    var pickTitle = String(localized: "Use this portion")
    /// Where the log button goes by default: yesterday instead of today, and a meal other than the one the clock suggests.
    var logYesterday = false
    var logMeal: MealTime?
    @State private var editing = false
    @State private var sharingImage = false
    @State private var reporting = false
    @State private var confirmingHide = false
    @State private var logNote: LogNote?

    /// `editing` reopens a portion already in a meal or recipe, with its amount and options as they were.
    /// Pass the food from `AppStore.baseFood(for:)`, so a custom order shows its menu item's options.
    init(food: Food, editing: Portion? = nil, pick: ((Portion) -> Void)? = nil, pickTitle: String = String(localized: "Use this portion"), logYesterday: Bool = false, logMeal: MealTime? = nil) {
        initial = food; self.pick = pick; self.pickTitle = pickTitle; self.logYesterday = logYesterday; self.logMeal = logMeal
        guard let editing else { return }
        _quantity = State(initialValue: editing.quantity)
        if editing.setup?.byWeight == true, let serving = food.servingWeight {
            _useWeight = State(initialValue: true)
            _weight = State(initialValue: (serving.0 * editing.quantity).tenth)
        }
        // Options only make sense on the menu item they came from; if it couldn't be found, the food already has them in.
        if let setup = editing.setup, setup.baseID == food.id, food.id != editing.food.id {
            _changes = State(initialValue: setup.changes)
            _ownAdjustment = State(initialValue: setup.own)
            _subtract = State(initialValue: setup.subtract)
            _customName = State(initialValue: setup.name)
        }
    }
    /// True for a food or recipe you made yourself and can still change.
    private var editable: Bool { food.chain == "mine" && store.data.foods.contains { $0.id == food.id } }
    @State private var quantity = 1.0
    @State private var useWeight = false
    @State private var weight = 100.0
    @State private var changes: [String: Double] = [:]
    @State private var customName = ""
    @State private var ownAdjustment: Food?
    @State private var editingAdjustment = false
    @State private var subtract = false
    /// The custom order pinned from this screen, so the pin button can show it and unpin it.
    @State private var pinnedCustom: Food?
    /// What pinning a custom order saves: the order as set up now, under its own ID.
    private var pinnable: Food {
        if let pinnedCustom, pinnedCustom.name == adjusted.name, pinnedCustom.kj == adjusted.kj { return pinnedCustom }
        var value = adjusted; value.id = UUID().uuidString; return value
    }
    private var nameFlagged: Bool { ContentFilter.flags([customName]) }
    var adjusted: Food { food.customised(changes, adding: ownAdjustment, subtract: subtract, name: customName) }
    var amount: Double { useWeight ? weight / (food.servingWeight?.0 ?? 100) : quantity }
    var portion: Portion { Portion(food: adjusted, quantity: amount) }
    /// "McDonald's", "Hungry Jack's" or "KFC's", for "… energy" and "… figures".
    var owner: String { store.chainName(food.chain).possessive }
    /// Keeps a shared food as one of your own, so it's yours to edit and doesn't change if they edit theirs.
    private func saveCopy() {
        if store.saveToMyFoods(food) != nil { store.notice = String(localized: "Saved to My foods") }
    }
    var customized: Bool { changes.values.contains { $0 > 0 } || ownAdjustment != nil }
    var body: some View {
        LeanrForm {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(food.name).font(.display(.title2)).balanced()
                    Text(adjusted.serve.isEmpty ? store.chainName(food.chain) : "\(store.chainName(food.chain)) · \(adjusted.serve)").foregroundStyle(.secondary)
                }.padding(.vertical, 4)
                if let note = food.note { Text(note).font(.roboto(.caption)) }
                if food.mismatch { Label("Published energy doesn’t match the listed macros.", systemImage: "exclamationmark.triangle").font(.roboto(.caption)).foregroundStyle(.orange) }
            }
            if food.isCommunity {
                Section {
                    Button("Save a copy to My foods", systemImage: "bookmark") { saveCopy() }
                    // Where Community foods is off (EU), nothing is sent to the shared list, reports included.
                    if AppServices.community.available { Button("Report this food", systemImage: "flag") { reporting = true } }
                    Button("Hide foods from this person", systemImage: "eye.slash", role: .destructive) { confirmingHide = true }
                } header: { Text("Shared by a Leanrrr user") } footer: {
                    Text("Leanrrr hasn't checked these figures. Compare them with the label before relying on them.")
                }
            } else if editable && food.shared == true {
                Section {
                    Label("Shared with other Leanrrr users", systemImage: "person.2").font(.roboto(.subheadline))
                } footer: { Text("Edit the food to stop sharing it. Deleting it takes it down too.") }
            }
            Section("Nutrition for your portion") { NutritionView(total: Nutrition([portion])) }
            if let ingredients = portion.ingredientPortions {
                Section {
                    IngredientRows(ingredients: recipesBrokenUp(ingredients))
                } header: { Text("Ingredients in your portion") } footer: {
                    if let servings = food.recipeYield, servings != 1 { Text("The whole recipe makes \(servings.number) servings.") }
                }
            }
            Section("Portion") {
                if let serving = food.servingWeight {
                    Picker("Measure in", selection: $useWeight) {
                        Text("Servings").tag(false); Text(serving.1 == "g" ? "Grams" : "mL").tag(true)
                    }.pickerStyle(.segmented)
                        // Start from one serving's weight, so switching doesn't change the portion.
                        .onChange(of: useWeight) { if useWeight { weight = (serving.0 * quantity).tenth } else { quantity = ((weight / serving.0) * 100).rounded() / 100 } }
                    if useWeight { NumberField(title: String(localized: "Amount (\(serving.1))"), value: $weight) }
                    else { NumberField(title: String(localized: "Servings"), value: $quantity, places: 2) }
                } else { NumberField(title: String(localized: "Servings"), value: $quantity, places: 2) }
                Text("\(amount.number) × \(adjusted.serve)").font(.roboto(.caption)).foregroundStyle(.secondary)
            }
            if food.chain != "mine" && !food.isEveryday && !food.isCommunity {
                let removals = (food.modifiers ?? []).filter { $0.kind == "r" }
                if !removals.isEmpty {
                    Section {
                        ForEach(removals, id: \.key) { mod in
                            Toggle(isOn: selection(mod)) {
                                HStack {
                                    Text(mod.name)
                                    Spacer()
                                    Text("\((mod.kj / 4.184).rounded().number) Cal").font(.roboto(.subheadline)).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                        }
                    } header: {
                        Text("Remove ingredients")
                    } footer: {
                        if food.chain == "grilld" {
                            Text("Sauce removals are estimates: Grill'd's own figures for that sauce sold as a dip, for about 15 g, since Grill'd doesn't publish how much goes on each burger. Other removals are the difference between burgers Grill'd publishes.")
                        } else if removals.contains(where: { $0.est == true }) {
                            Text("Calories for each ingredient are from \(store.chainName(food.chain)). For parts it doesn't sell on their own, protein, carbs and fat are estimated from the ingredient type and other nutrients stay as listed.")
                        } else if food.chain == "grilld" {
                            Text("Worked out from Grill'd figures for burgers published with and without it.")
                        } else if ["hj", "kfc", "rr", "oporto"].contains(food.chain) {
                            Text("Worked out from \(owner) figures for the same item with and without it.")
                        } else {
                            Text("Nutrition for each ingredient is from \(owner) published figures.")
                        }
                    }
                }
                let additions = (food.modifiers ?? []).filter { $0.kind == "f" || $0.kind == "a" }
                let slots = food.comboSlots
                let slotted = Set(slots.map(\.id))
                if !slots.isEmpty {
                    Section {
                        ComboSlotRows(slots: slots, changes: $changes)
                    } header: { Text("What's in your meal") } footer: {
                        Text("Tap a part to swap it. Each choice shows how much it changes the meal.")
                    }
                }
                Section {
                    ForEach([("f", String(localized: "Extra filling")), ("a", String(localized: "Extras")), ("s", String(localized: "Swaps"))], id: \.0) { kind, label in
                        // A meal's drink and sides have their own rows above.
                        let mods = (food.modifiers ?? []).filter { $0.kind == kind && !slotted.contains($0.id) }
                        if !mods.isEmpty {
                            DisclosureGroup(label) {
                                ForEach(mods, id: \.key) { mod in
                                    if kind == "s" {
                                        Toggle(mod.name, isOn: selection(mod))
                                    } else {
                                        Stepper(value: Binding(get: { changes[mod.key] ?? 0 }, set: { changes[mod.key] = $0 }), in: 0...5) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("\(mod.name) · \((changes[mod.key] ?? 0).number)")
                                                Text("+\((mod.kj / 4.184).rounded().number) Cal each").font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if let ownAdjustment {
                        HStack {
                            (subtract ? Text("Without \(ownAdjustment.name)") : Text("Extra \(ownAdjustment.name)"))
                            Spacer()
                            Button("Undo", role: .destructive) { self.ownAdjustment = nil }.buttonStyle(.borderless)
                        }
                    } else {
                        Button { subtract = true; editingAdjustment = true } label: { Label("Remove something else", systemImage: "minus.circle") }
                        Button { subtract = false; editingAdjustment = true } label: { Label("Add something else", systemImage: "plus.circle") }
                    }
                    if customized {
                        TextField("Name this custom order", text: $customName)
                        OffensiveTextNote(customName)
                    }
                } header: {
                    Text("Customise your order")
                } footer: {
                    if additions.contains(where: { $0.est == true }) {
                        Text("Extras use \(owner) energy for that ingredient. For parts it doesn't sell on their own, protein, carbs and fat are estimated from the ingredient type.")
                    } else if food.chain == "grilld" && (food.modifiers ?? []).contains(where: { $0.kind == "s" }) {
                        Text("Bun and patty swaps and extras are the difference between burgers Grill'd publishes. Grill'd doesn't publish single ingredients, so use Remove something else for anything else.")
                    } else if food.chain == "nandos" && (food.modifiers ?? []).contains(where: { $0.kind == "s" }) {
                        Text("Swaps are the difference between Nando's own figures for this item with each protein and style. Extras use Nando's figures for each one.")
                    } else if ["hj", "kfc", "rr", "oporto"].contains(food.chain) && additions.contains(where: { !$0.key.hasPrefix("item:") }) {
                        Text("Extras are the difference between two \(store.chainName(food.chain)) items sold with and without them.")
                    } else if additions.contains(where: { $0.key.hasPrefix("item:") && $0.kind == "f" }) {
                        Text("Extra fillets use \(owner) figures for the fillet sold on its own.")
                    }
                }
            }
            if pick == nil, let copycat = CopycatBook.bundled.comparisons(menu: [food]).first {
                Section {
                    NavigationLink { CopycatRecipeView(item: copycat) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Make it at home", systemImage: "frying.pan")
                            Text("\(copycat.recipe.name) · \(copycat.home.cal.rounded().number) Cal for \(copycat.recipe.serving)").font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
            DietSection(food: food)
            if pick == nil { NearestPlaceSection(chain: food.chain) }
            if let chain = store.chain(food.chain), chain.id != "mine" { FoodSourceSection(chain: chain) }
            if food.isEveryday { EverydaySourceSection(food: food) }
            if food.isSupermarket { SupermarketSourceSection(food: food) }
            if customized {
                Section {
                    Button { saveCustom() } label: { Label("Save custom order to My foods", systemImage: "bookmark") }.disabled(!adjusted.isValid || nameFlagged)
                }
            }
        }
        .confirmationDialog("Why are you reporting it?", isPresented: $reporting, titleVisibility: .visible) {
            ForEach(ShareReportReason.allCases) { reason in
                Button(reason.title) {
                    Task {
                        let sent = await AppServices.community.report(food, reason: reason)
                        store.notice = sent ? String(localized: "Thanks for reporting it. It's hidden for you now.") : String(localized: "It's hidden for you. The report couldn't be sent, so try again later.")
                    }
                    dismiss()
                }
            }
        } message: { Text("It's hidden for you straight away. Foods reported by several people are hidden for everyone and checked.") }
        .alert("Hide this person's foods?", isPresented: $confirmingHide) {
            Button("Hide", role: .destructive) { AppServices.community.block(food); store.notice = String(localized: "You won't see foods from this person."); dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("You won't see anything they share. Bring them back in Settings → Shared foods.") }
        .logNoteAlert($logNote, store: store)
        .navigationTitle("Food details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if editable {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { editing = true } label: { Text(food.ingredients != nil ? "Edit recipe" : "Edit") }
                            .accessibilityLabel(food.ingredients != nil ? "Edit this recipe" : "Edit this food")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // A custom order is pinned as it's set up now, as its own food.
                    let target = customized ? pinnable : food
                    let pinned = store.isPinned(target)
                    Button(pinned ? "Unpin" : "Pin to top", systemImage: pinned ? "pin.fill" : "pin") {
                        store.togglePin(target); if customized { pinnedCustom = pinned ? nil : target }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Share as image", systemImage: "photo") { sharingImage = true }
                        ShareLink("Share as text", item: mealText(adjusted.name, [portion]))
                    } label: { Label("Share", systemImage: "square.and.arrow.up") }
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    if pick != nil {
                        Button { addPortion() } label: { Text("\(pickTitle) · \(Nutrition([portion]).cal.number) Cal").frame(maxWidth: .infinity) }
                            .disabled(!portion.isValid || nameFlagged)
                    } else {
                        let suggested = logMeal ?? MealTime.suggested()
                        HStack(spacing: 10) {
                            Button { logPortion(suggested, yesterday: logYesterday) } label: {
                                (logYesterday ? Text("Log to yesterday’s \(suggested.title.lowercased()) · \(Nutrition([portion]).cal.number) Cal")
                                    : Text("Log to \(suggested.title) · \(Nutrition([portion]).cal.number) Cal"))
                                    .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                            }
                            Menu {
                                Section("Today") {
                                    ForEach(MealTime.allCases.filter { logYesterday || $0 != suggested }) { meal in
                                        Button(meal.title) { logPortion(meal, yesterday: false) }
                                    }
                                }
                                YesterdayMenu { logPortion($0, yesterday: true) }
                                Divider()
                                Button("Add to the meal I'm building", systemImage: "fork.knife") { addPortion() }
                            } label: { Image(systemName: "ellipsis").frame(width: 24, height: 22) }
                                .buttonStyle(.bordered).accessibilityLabel("More ways to add")
                        }.disabled(!portion.isValid || nameFlagged)
                    }
                }
            }
            .sheet(isPresented: $editing) {
                NavigationStack {
                    if food.ingredients != nil { RecipeEditor(food: food) }
                    else { FoodEditor(food: food) { store.saveFood($0) } }
                }
            }
            .sheet(isPresented: $sharingImage) {
                NavigationStack { MealSharePreview(name: adjusted.name, items: [portion]) }
            }
            .sheet(isPresented: $editingAdjustment) {
                NavigationStack { FoodEditor(food: nil) { value in ownAdjustment = value; editingAdjustment = false; return true } }
            }
    }
    /// On/off options (removals and swaps); turning one on clears others in the same group.
    private func selection(_ mod: Modifier) -> Binding<Bool> {
        Binding(get: { (changes[mod.key] ?? 0) > 0 }, set: { enabled in
            if enabled, let group = mod.group {
                for other in food.modifiers ?? [] where other.group == group { changes[other.key] = 0 }
            }
            changes[mod.key] = enabled ? 1 : 0
        })
    }
    /// The portion as it goes into a meal or log, with how it was set up so it can be opened again.
    private var finished: Portion {
        var value = portion
        if customized { value.food.id = UUID().uuidString }
        if customized || useWeight {
            value.setup = PortionSetup(baseID: food.id, changes: changes.filter { $0.value > 0 }, own: ownAdjustment, subtract: subtract, name: customName, byWeight: useWeight)
        }
        return value
    }
    private func addPortion() {
        let value = finished
        let go = { if let pick { pick(value) } else { store.add([value]); dismiss() } }
        if let note = store.logNote(for: [value], then: go) { logNote = note } else { go() }
    }
    private func logPortion(_ mealTime: MealTime, yesterday: Bool) {
        let value = finished
        let go = { if store.logNow([value], name: value.food.name, mealTime: mealTime, yesterday: yesterday) { dismiss() } }
        if let note = store.logNote(for: [value], then: go) { logNote = note } else { go() }
    }
    private func saveCustom() {
        var value = adjusted; value.id = UUID().uuidString; value.chain = "mine"
        if store.saveFood(value) { store.notice = String(localized: "Custom order saved") }
    }
}

extension View {
    /// Shows a waiting `LogNote` once: OK logs as asked, Cancel doesn't, and either way it won't be shown again.
    func logNoteAlert(_ note: Binding<LogNote?>, store: AppStore) -> some View {
        alert(note.wrappedValue?.title ?? "", isPresented: Binding(get: { note.wrappedValue != nil }, set: { if !$0 { note.wrappedValue = nil } }),
              presenting: note.wrappedValue) { pending in
            Button("OK") { store.markLogNoteSeen(pending.chain); pending.proceed() }
            Button("Cancel", role: .cancel) { store.markLogNoteSeen(pending.chain) }
        } message: { pending in Text(pending.message) }
    }
}

extension AppStore {
    /// The food to open when changing a portion: the menu item a custom order was made from, if it's still on the menu.
    func baseFood(for portion: Portion) -> Food {
        guard let setup = portion.setup, setup.baseID != portion.food.id, !setup.changes.isEmpty || setup.own != nil,
              let base = foods.first(where: { $0.id == setup.baseID }) else { return portion.food }
        return base
    }
}

/// Where an everyday food's figures come from.
struct EverydaySourceSection: View {
    let food: Food
    var body: some View {
        Section {
            LabeledContent("From", value: "USDA FoodData Central")
            if let url = food.everydaySource { Link("View this food at FoodData Central", destination: url) }
        } header: { Text("Source") } footer: {
            Text("Average figures for this kind of food from the U.S. Department of Agriculture (public domain). Brands, varieties and cooking change them, so use the label when there is one.")
        }
    }
}

/// Where a supermarket product's figures come from. They're read off the pack by volunteers, not published by the supermarket.
struct SupermarketSourceSection: View {
    let food: Food
    var body: some View {
        Section {
            LabeledContent("From", value: "Open Food Facts")
            if let url = food.productSource { Link("View this product at Open Food Facts", destination: url) }
        } header: { Text("Source") } footer: {
            Text("Label figures entered by Open Food Facts volunteers, available under the Open Database License (ODbL). Recipes change and stores vary, so check the pack. Leanrrr isn't affiliated with Coles or Woolworths.")
        }
    }
}

/// Where a restaurant food's figures come from, so every number can be traced to the chain's own information.
struct FoodSourceSection: View {
    @Environment(AppStore.self) private var store
    let chain: Chain
    var body: some View {
        Section {
            if let how = chain.how { LabeledContent("From", value: how) }
            if let src = chain.src { Text(src).font(.roboto(.caption)).foregroundStyle(.secondary) }
            if let date = store.menuDate { LabeledContent("Menu snapshot", value: date.formatted(date: .abbreviated, time: .omitted)) }
            if let url = chain.link { Link("View \(chain.name.possessive) nutrition information", destination: url) }
        } header: { Text("Source") } footer: {
            Text("Figures are \(chain.name.possessive) own published information, as at the snapshot date. Leanrrr isn't affiliated with \(chain.name). Spot something wrong? Let me know through \(AppInfo.contactText).")
        }
    }
}
