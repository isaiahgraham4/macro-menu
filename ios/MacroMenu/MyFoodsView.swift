import SwiftUI
import PhotosUI
import Vision
import ImageIO
import UIKit
import UniformTypeIdentifiers
import VisionKit
import AVFoundation

struct MyFoodsView: View {
    @Environment(AppStore.self) private var store
    @State private var adding = false
    @State private var barcode = false
    @State private var recipe = false
    @State private var customising = false
    @State private var importing = false
    @State private var showPremium = false
    @State private var editing: Food?
    @State private var editingRecipe: Food?
    @State private var search = ""
    var rows: [Food] {
        let digits = search.filter(\.isNumber)
        if digits.count >= 4, digits.count == search.filter({ !$0.isWhitespace }).count {
            return store.data.foods.filter { $0.barcode?.contains(digits) == true }
        }
        return FoodSearch.filter(store.data.foods, query: search) { $0.name }
    }
    var body: some View {
        LeanrList {
            Section {
                TileRow {
                    Button { adding = true } label: { TileLabel(title: String(localized: "Add or scan food"), systemImage: "plus.viewfinder") }
                    Button { recipe = true } label: { TileLabel(title: String(localized: "Build a recipe"), systemImage: "carrot") }
                    Button { customising = true } label: { TileLabel(title: String(localized: "Customise an order"), systemImage: "slider.horizontal.3") }
                }
            }
            // Its own group: sharing the tile row's section broke the cell's rounded shape.
            Section {
                Button { barcode = true } label: { Label("Scan product barcode", systemImage: "barcode.viewfinder") }
                // Part of Even Leanrrr: without it, the row opens the Even Leanrrr screen instead.
                Button { if Premium.isUnlocked { importing = true } else { showPremium = true } } label: {
                    HStack {
                        Label("Import a recipe from a link", systemImage: "link")
                        if !Premium.isUnlocked {
                            Spacer()
                            Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Color(.secondaryLabel)).accessibilityLabel("Even Leanrrr")
                        }
                    }
                }
                if store.region.hasCopycatKitchen {
                    NavigationLink { CopycatKitchenView() } label: { Label("Copycat Kitchen", systemImage: "frying.pan") }
                }
            }
            Section("Saved foods & recipes") {
                if rows.isEmpty { ContentUnavailableView("Your own menu", systemImage: "bookmark", description: Text("Save foods, recipes and custom orders. They appear throughout the app.")) }
                ForEach(rows) { food in
                    NavigationLink { FoodDetailView(food: food) } label: {
                        FoodRow(food: food, quickAdd: { store.logNow([Portion(food: food)], name: food.name) })
                    }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { if food.ingredients != nil { editingRecipe = food } else { editing = food } }
                            PinButton(food: food); YesterdayMenu { store.logNow([Portion(food: food)], name: food.name, mealTime: $0, yesterday: true) } }
                        .swipeActions(edge: .leading) {
                            Button("Edit") { if food.ingredients != nil { editingRecipe = food } else { editing = food } }.tint(.blue)
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { store.change(undo: String(localized: "Deleted \(food.name)", comment: "Undo label")) { $0.foods.removeAll { $0.id == food.id } } }
                            Button("Edit") { if food.ingredients != nil { editingRecipe = food } else { editing = food } }.tint(.blue)
                        }
                }
            }
        }.navigationTitle("My foods").searchable(text: $search)
            .sheet(isPresented: $barcode) { BarcodeFoodFlow { store.saveFood($0) } }
            .navigationDestination(isPresented: $customising) { BrowseView() }
            .sheet(isPresented: $adding) { NavigationStack { FoodEditor(food: nil) { store.saveFood($0) } } }
            .sheet(item: $editing) { food in NavigationStack { FoodEditor(food: food) { store.saveFood($0) } } }
            .sheet(isPresented: $recipe) { NavigationStack { RecipeEditor() } }
            .sheet(isPresented: $importing) { NavigationStack { RecipeImportView() } }
            .sheet(isPresented: $showPremium) { PremiumView() }
            .sheet(item: $editingRecipe) { food in NavigationStack { RecipeEditor(food: food) } }
    }
}

/// Export and import of all app data, shown in Settings.
struct BackupSection: View {
    @Environment(AppStore.self) private var store
    @State private var importing = false
    /// The file being saved, its type and suggested name.
    @State private var export: (document: FoodDocument, type: UTType, name: String)?
    @State private var pending: AppData?
    @State private var confirm = false
    /// Shown here because the main screen's alerts can't appear over the Settings sheet.
    @State private var message: String?
    var body: some View {
        Section {
            Button {
                do { export = (FoodDocument(data: try store.export()), .json, "Leanrrr-\(dayKey(Date()))") }
                catch { message = error.localizedDescription }
            } label: { Label("Export all app data", systemImage: "square.and.arrow.up") }
            Button { importing = true } label: { Label("Import backup", systemImage: "square.and.arrow.down") }
            Button {
                export = (csvFile(LogExport.items(store.data, chainName: store.chainName)), .commaSeparatedText, "Leanrrr food log \(dayKey(Date()))")
            } label: { Label("Export food log (CSV)", systemImage: "tablecells") }
            Button {
                export = (csvFile(LogExport.days(store.data)), .commaSeparatedText, "Leanrrr daily totals \(dayKey(Date()))")
            } label: { Label("Export daily totals (CSV)", systemImage: "calendar") }
        } header: {
            Text("Your data")
        } footer: {
            Text("Foods, recipes, saved meals, daily logs, targets and your current meal are saved on this device. Export a backup to transfer them. Backups from the earlier web version also import, without daily history. CSV files open in Numbers, Excel or Google Sheets; figures a food didn't list are left blank.")
        }
        .disabled(store.loadError != nil)
        .fileExporter(isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }), document: export?.document,
                      contentType: export?.type ?? .json, defaultFilename: export?.name) { result in
            if case .failure(let error) = result { message = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get(), accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                pending = try store.decodeBackup(Data(contentsOf: url)); confirm = true
            } catch { message = String(localized: "Couldn’t import this backup. \(error.localizedDescription)") }
        }
        .confirmationDialog("Merge this backup?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Import backup") {
                if let pending { message = store.merge(pending, premium: Premium.isUnlocked) ? String(localized: "Backup imported.") : (store.errorMessage ?? String(localized: "Couldn’t import this backup.")); store.errorMessage = nil }
                pending = nil
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text("Import \(pending?.foods.count ?? 0) foods, \(pending?.meals.count ?? 0) saved meals and \(pending?.logs.count ?? 0) days. Existing entries are kept; matching IDs are updated. A nonempty current meal is kept. Importing never shares a food with the community.")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") { message = nil } }
    }
    /// A byte-order mark so Excel reads names with accents correctly.
    private func csvFile(_ text: String) -> FoodDocument { FoodDocument(data: Data(("\u{FEFF}" + text).utf8)) }
}

struct FoodEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @State private var draft: Food
    let save: (Food) -> Bool
    let savePortion: ((Portion) -> Bool)?
    /// The confirm button's words when handing back a portion, e.g. "Plan" from Plan ahead.
    let logTitle: String
    @State private var servings = 1.0
    /// Logging by weight: how many grams or mL were eaten, instead of a number of servings.
    @State private var byWeight = false
    @State private var weight = 100.0
    @State private var scanBasisConfirmed = true
    @State private var per100 = false
    @State private var servingSize = 100.0
    @State private var servingUnit = "g"
    @State private var energyUnit = "Cal"
    @State private var energy = 0.0
    @State private var photo: PhotosPickerItem?
    @State private var capturingPhoto = false
    @State private var takingPhoto = false
    @State private var cameraDenied = false
    @State private var scanPreview: UIImage?
    @State private var scanning = false
    @State private var scannedText = ""
    @State private var scanError: String?
    @State private var scanColumn = 0
    @State private var saveFailed = false
    @State private var barcodeLookup = false
    @State private var capturingBarcode = false
    @State private var customNutrient = ""
    @State private var customUnit = "mg"
    @State private var customValue = 0.0
    /// When logging, also keep the food in My foods. On for barcode products (remembered, shared with the scan screen), off for one-offs.
    @State private var keepInMyFoods: Bool
    static let keepKey = "barcode.saveToMyFoods"
    /// Sharing: the first-time agreement, and why iCloud can't share right now.
    @State private var askingToShare = false
    @State private var checkingShare = false
    @State private var shareCheck: String?
    init(food: Food?, scannedProduct: BarcodeProduct? = nil, barcode: String? = nil, savePortion: ((Portion) -> Bool)? = nil, logTitle: String = String(localized: "Log food"), save: @escaping (Food) -> Bool) {
        var initial = scannedProduct?.food ?? food ?? Food(name: "", kj: 0, cal: 0, p: 0, c: nil, f: nil)
        if let barcode { initial.barcode = barcode }
        // A food someone shared is edited as your own copy.
        if initial.isCommunity { initial.chain = "mine"; initial.id = UUID().uuidString; initial.contributor = nil }
        _draft = State(initialValue: initial); _energy = State(initialValue: initial.cal); self.save = save
        _per100 = State(initialValue: scannedProduct?.per100 ?? false)
        _servingUnit = State(initialValue: scannedProduct?.unit ?? "g")
        self.savePortion = savePortion; self.logTitle = logTitle
        // Per-100 figures with no pack serving: log by weight, so the grams eaten can be typed straight in.
        _byWeight = State(initialValue: scannedProduct?.per100 == true && savePortion != nil)
        _keepInMyFoods = State(initialValue: initial.barcode != nil && (UserDefaults.standard.object(forKey: Self.keepKey) as? Bool ?? true))
    }
    /// Already one of your foods, so logging it doesn't need to save it again.
    private var inMyFoods: Bool { store.data.foods.contains { $0.id == draft.id } }
    /// What one serving weighs, when that's known: the size entered for per-100 figures, or a weight in the serving text.
    var servingWeight: (amount: Double, unit: String)? {
        if per100 { return servingSize.isFinite && servingSize > 0 ? (servingSize, servingUnit) : nil }
        return draft.servingWeight.map { ($0.0, $0.1) }
    }
    /// Servings to log: typed directly, or worked out from the weight eaten.
    var quantity: Double {
        if byWeight, let servingWeight { return weight / servingWeight.amount }
        return servings
    }
    var result: Food {
        var value = draft
        value.name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let ratio = per100 ? servingSize / 100 : 1
        value.cal = (energyUnit == "kJ" ? energy / 4.184 : energy) * ratio
        value.kj = value.cal * 4.184; value.p *= ratio; value.c = value.c.map { $0 * ratio }; value.f = value.f.map { $0 * ratio }
        value.nut = value.nut?.mapValues { $0 * ratio }
        // Saved foods keep one decimal place, like everywhere they're shown.
        value.cal = value.cal.tenth; value.kj = value.cal * 4.184; value.p = value.p.tenth
        value.c = value.c?.tenth; value.f = value.f?.tenth; value.nut = value.nut?.mapValues(\.tenth)
        if per100 { value.serve = "\(servingSize.number) \(servingUnit)" }
        value.barcode = barcodeCode
        return value
    }
    /// The entered barcode's digits, or nil when there's none or it isn't a valid product barcode.
    var barcodeCode: String? { draft.barcode.flatMap { try? BarcodeLookup.validatedCode($0) } }
    var barcodeInvalid: Bool { !(draft.barcode ?? "").isEmpty && barcodeCode == nil }
    /// Everything typed into this food that others could read: its name, serving and any nutrient you named.
    var namedTexts: [String] { [draft.name, draft.serve] + (draft.nut ?? [:]).keys }
    var body: some View {
        LeanrForm {
            if draft.name.isEmpty {
                RecentBarcodeSection { applyBarcode($0) }
            }
            Section("Food") {
                TextField("Name", text: $draft.name)
                if !per100 { TextField("Serving size (e.g. 150 g)", text: $draft.serve) }
                OffensiveTextNote(namedTexts)
                Toggle("Enter nutrition per 100 g / mL", isOn: $per100)
                    // Per-100 figures are logged by the weight eaten unless you switch back to servings.
                    .onChange(of: per100) { if savePortion != nil { byWeight = per100 } }
                if per100 {
                    NumberField(title: String(localized: "Size of one serving"), value: $servingSize)
                    Picker("Unit", selection: $servingUnit) { Text("g").tag("g"); Text("mL").tag("mL") }.pickerStyle(.segmented)
                    Text("Leave this at 100 to keep the label's figures, or enter the pack's serving size.").font(.roboto(.caption)).foregroundStyle(.secondary)
                    Button("Convert to per serving") {
                        let converted = result
                        draft = converted
                        energy = energyUnit == "kJ" ? converted.kj : converted.cal
                        per100 = false
                    }.disabled(!servingSize.isFinite || servingSize <= 0)
                }
            }
            if savePortion != nil {
                Section("How much you had") {
                    if let servingWeight {
                        Picker("Measure in", selection: $byWeight) {
                            Text("Servings").tag(false); Text(servingWeight.unit == "g" ? "Grams" : "mL").tag(true)
                        }.pickerStyle(.segmented)
                        if byWeight {
                            NumberField(title: String(localized: "Amount (\(servingWeight.unit))", comment: "Amount eaten; the unit is g or mL"), value: $weight)
                            Text("\(weight.number) \(servingWeight.unit) is \(quantity.formatted(.number.precision(.fractionLength(0...2)))) × the \(servingWeight.amount.number) \(servingWeight.unit) serving.")
                                .font(.roboto(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    if !byWeight || servingWeight == nil {
                        NumberField(title: String(localized: "Number of servings"), value: $servings, places: 2)
                        Text(servingWeight == nil ? "Add a weight to the serving size, like 150 g, to enter grams instead." : "For example, 0.5 for half a serving or 2 for two servings.")
                            .font(.roboto(.caption)).foregroundStyle(.secondary)
                    }
                    if !inMyFoods {
                        Toggle("Save to My foods", isOn: Binding(get: { keepInMyFoods }, set: { value in
                            keepInMyFoods = value
                            if draft.barcode != nil { UserDefaults.standard.set(value, forKey: Self.keepKey) }
                        }))
                    }
                }
            }
            Section {
                HStack {
                    Label { TextField("Barcode number", text: Binding(get: { draft.barcode ?? "" }, set: { draft.barcode = $0.isEmpty ? nil : $0 }))
                        .keyboardType(.numberPad).monospacedDigit() } icon: { Image(systemName: "barcode") }
                    if draft.barcode != nil {
                        Button { draft.barcode = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("Remove barcode")
                    }
                    Button { capturingBarcode = true } label: { Image(systemName: "camera.viewfinder").frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.borderless).accessibilityLabel("Scan barcode")
                }
                if barcodeInvalid {
                    Text("Check the digits. Product barcodes have 8, 12, 13 or 14 digits.").font(.roboto(.caption)).foregroundStyle(.orange)
                } else if let code = barcodeCode, let other = BarcodeLookup.match(code, in: store.data.foods.filter { $0.id != draft.id }) {
                    Text("\(other.name) already has this barcode. Scanning it will open that food.").font(.roboto(.caption)).foregroundStyle(.orange)
                }
            } header: { Text("Barcode") } footer: {
                Text("Add the barcode when scanning doesn't find this product. Next time you scan it, Leanrrr opens this food.")
            }
            Section("Find a packaged food") {
                Button { barcodeLookup = true } label: { Label("Scan product barcode", systemImage: "barcode.viewfinder") }
                    .disabled(scanning)
                if let note = draft.note, note.hasPrefix("Source: Open Food Facts") || note.hasPrefix("Source: USDA FoodData Central") {
                    Text(note).font(.roboto(.caption)).foregroundStyle(.secondary)
                    Text("Confirm the nutrition basis and serving amount below before saving.").font(.roboto(.caption)).foregroundStyle(.secondary)
                }
            }
            Section("Read a nutrition label") {
                Button { openScanner() } label: {
                    Label("Scan nutrition label", systemImage: "viewfinder")
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                }.buttonStyle(.borderedProminent)
                    .disabled(scanning || !VNDocumentCameraViewController.isSupported)
                Text("Fit the nutrition panel in the frame. Capture one label, adjust its corners, then tap Save to review.")
                    .font(.roboto(.caption)).foregroundStyle(.secondary)
                PhotosPicker(selection: $photo, matching: .images) { Label("Choose existing photo", systemImage: "photo") }
                    .disabled(scanning)
                Button { openScanner(directPhoto: true) } label: { Label("Take photo", systemImage: "camera.fill") }
                    .disabled(scanning || !UIImagePickerController.isSourceTypeAvailable(.camera))
                Text("When calories aren’t listed, Leanrrr converts kilojoules to calories automatically (kJ ÷ 4.184).")
                    .font(.roboto(.caption)).foregroundStyle(.secondary)
                if scanning { ProgressView("Reading label…") }
                if let scanError { Text(scanError).foregroundStyle(.red).font(.roboto(.caption)) }
                if !scannedText.isEmpty {
                    if let scanPreview {
                        Image(uiImage: scanPreview).resizable().scaledToFit().frame(maxHeight: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    Text("Check every number and whether the column is per serving or per 100 g before saving. Text recognition can misread labels.").font(.roboto(.caption)).foregroundStyle(.orange)
                    DisclosureGroup("Recognised text") { Text(scannedText).font(.roboto(.caption)).textSelection(.enabled) }
                    Picker("Numeric column", selection: $scanColumn) { Text("First").tag(0); Text("Second").tag(1) }.pickerStyle(.segmented)
                        .onChange(of: scanColumn) { fillScannedNutrition() }
                    if !scanBasisConfirmed {
                        Text("The column heading wasn't recognised. Check the selected column and the per-100 toggle before confirming.").font(.roboto(.caption)).foregroundStyle(.orange)
                        Button("I've checked the nutrition basis") { scanBasisConfirmed = true }
                    }
                    // The same figures the button fills in, so what's listed is what you get.
                    let recognised = LabelParser.servingSuggestions(scannedText, column: scanColumn)
                    Text(per100 ? String(localized: "Per 100 \(servingUnit)") : servingWeight.map { String(localized: "Per serving (\($0.amount.number) \($0.unit))") } ?? String(localized: "Per serving"))
                        .font(.roboto(.caption, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(nutrientNames.filter { recognised[$0.key] != nil }, id: \.key) { nutrient in
                        LabeledContent(nutrient.label, value: "\(recognised[nutrient.key]!.number) \(nutrient.unit)")
                    }
                    Button("Fill recognised numbers for review") { fillScannedNutrition() }
                        .disabled(recognised.isEmpty || scanning)
                    if recognised.isEmpty { Text("No nutrition values found in this column. Try the other column or scan again closer to the label.").font(.roboto(.caption)).foregroundStyle(.secondary) }
                } else { Text("Reads text on your device. No image upload or account is needed.").font(.roboto(.caption)).foregroundStyle(.secondary) }
            }
            Section(per100 ? "Nutrition per 100 \(servingUnit)" : "Nutrition per serving") {
                Picker("Energy unit", selection: Binding(get: { energyUnit }, set: { new in
                    guard new != energyUnit else { return }
                    energy = new == "kJ" ? energy * 4.184 : energy / 4.184
                    energyUnit = new
                })) { Text("Calories").tag("Cal"); Text("Kilojoules").tag("kJ") }
                NumberField(title: String(localized: "Energy (\(energyUnit))", comment: "The unit is Cal or kJ"), value: $energy)
                NumberField(title: String(localized: "Protein (g)"), value: $draft.p)
                OptionalNumberField(title: String(localized: "Carbs (g)"), value: $draft.c)
                OptionalNumberField(title: String(localized: "Fat (g)"), value: $draft.f)
            }
            Section("Optional nutrients") {
                ForEach(nutrientNames.dropFirst(4), id: \.key) { n in
                    OptionalNumberField(title: "\(n.label) (\(n.unit))", value: Binding(get: { draft.nut?[n.key] }, set: { value in
                        if draft.nut == nil { draft.nut = [:] }; draft.nut?[n.key] = value
                    }))
                }
                ForEach((draft.nut ?? [:]).keys.filter { key in !nutrientNames.contains { $0.key == key } }.sorted(), id: \.self) { key in
                    OptionalNumberField(title: key, value: Binding(get: { draft.nut?[key] }, set: { draft.nut?[key] = $0 }))
                }
                DisclosureGroup("Another nutrient") {
                    TextField("Nutrient name", text: $customNutrient)
                    Picker("Unit", selection: $customUnit) { ForEach(["g","mg","µg","%"], id: \.self) { Text($0) } }
                    NumberField(title: String(localized: "Amount"), value: $customValue)
                    OffensiveTextNote(customNutrient)
                    Button("Add nutrient") {
                        if draft.nut == nil { draft.nut = [:] }
                        draft.nut?["\(customNutrient) (\(customUnit))"] = customValue; customNutrient = ""; customValue = 0
                    }.disabled(customNutrient.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || customValue < 0 || ContentFilter.flags([customNutrient]))
                }
            }
            Section("Per-serving preview") { NutritionView(total: Nutrition([Portion(food: result)])) }
            if savePortion == nil, AppServices.community.available {
                Section {
                    Toggle(isOn: Binding(get: { draft.shared == true }, set: { on in
                        if on { Task { await turnOnSharing() } } else { draft.shared = nil; shareCheck = nil }
                    })) { Label("Share with other Leanrrr users", systemImage: "person.2") }
                        .disabled(checkingShare)
                    if draft.shared == true, let problem = SharingRules.problem(result) {
                        Text("Can't be shared yet. \(problem)").font(.roboto(.caption)).foregroundStyle(.orange)
                    }
                    if let shareCheck { Text(shareCheck).font(.roboto(.caption)).foregroundStyle(.orange) }
                } header: { Text("Sharing") } footer: {
                    Text("Others find shared foods in search and when they scan the barcode. Your name isn't shown. Turn this off or delete the food to take it down.")
                }
            }
            if savePortion != nil {
                Section(byWeight && servingWeight != nil ? "Total for \(weight.number) \(servingWeight?.unit ?? "g")" : "Total for \(servings.number) servings") {
                    NutritionView(total: Nutrition([Portion(food: result, quantity: quantity.isFinite && quantity > 0 ? quantity : 0)]))
                }
            }
        }.navigationTitle("Food details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(savePortion == nil ? String(localized: "Save") : logTitle) {
                        let succeeded: Bool
                        if let savePortion {
                            var item = result
                            if keepInMyFoods && !inMyFoods, let kept = store.saveToMyFoods(item) { item = kept }
                            succeeded = savePortion(Portion(food: item, quantity: quantity))
                        } else { succeeded = save(sharable(result)) }
                        if succeeded { dismiss() } else { saveFailed = true }
                    }.disabled(!result.isValid || ContentFilter.flags(namedTexts) || barcodeInvalid || servingSize <= 0 || scanning || !scanBasisConfirmed || !quantity.isFinite || quantity <= 0 || quantity > 10000)
                }
            }
            .alert("Share this food with everyone?", isPresented: $askingToShare) {
                Button("Share") { UserDefaults.standard.set(true, forKey: CommunityFoods.agreedKey); draft.shared = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Anyone using Leanrrr can see foods you share, without your name. Only share real figures from the label or another trusted source, and nothing offensive. Foods that break the terms of use are taken down.")
            }
            .alert("Couldn’t save food", isPresented: $saveFailed) { Button("OK", role: .cancel) {} } message: { Text("Your data was not changed. Check available storage and any data recovery message in the app.") }
            .sheet(isPresented: $barcodeLookup) {
                BarcodeScanView(manualEntry: { code in
                    if let code { draft.barcode = code }
                    barcodeLookup = false
                }) { product in
                    applyBarcode(product)
                }
            }
            .sheet(isPresented: $capturingBarcode) { BarcodeCaptureView { draft.barcode = $0 } }
            .fullScreenCover(isPresented: $capturingPhoto) {
                CameraPicker { image in
                    capturingPhoto = false
                    scan(image: image)
                } onCancel: {
                    capturingPhoto = false
                } onError: {
                    capturingPhoto = false
                    scanError = String(localized: "The camera couldn’t capture this label. Try again or choose an existing photo.")
                }
                .ignoresSafeArea()
            }
            .alert("Camera access is off", isPresented: $cameraDenied) {
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Allow camera access for Leanrrr in Settings to scan a nutrition label.") }
            .fullScreenCover(isPresented: $takingPhoto) {
                NutritionPhotoCamera { image in
                    takingPhoto = false
                    scan(image: image)
                } onCancel: { takingPhoto = false }
                    .ignoresSafeArea()
            }
            .onChange(of: photo) { _, selected in
                Task {
                    do {
                        guard let bytes = try await selected?.loadTransferable(type: Data.self) else { return }
                        scanPreview = UIImage(data: bytes)
                        scan(data: bytes)
                    } catch { scanError = String(localized: "Couldn’t read this image. \(error.localizedDescription)") }
                }
            }
    }

    /// Checks iCloud, then asks once for agreement to the sharing rules.
    private func turnOnSharing() async {
        checkingShare = true; defer { checkingShare = false }
        if let problem = await AppServices.community.canShare() { shareCheck = problem; return }
        shareCheck = nil
        if UserDefaults.standard.bool(forKey: CommunityFoods.agreedKey) { draft.shared = true } else { askingToShare = true }
    }

    /// The food to save: still marked shared only if it passes the sharing rules, with a notice saying why when it doesn't.
    private func sharable(_ food: Food) -> Food {
        var value = food
        if value.shared == true, let problem = SharingRules.problem(value) {
            value.shared = nil
            store.notice = String(localized: "Saved, but not shared. \(problem)")
        }
        return value
    }

    private func applyBarcode(_ product: BarcodeProduct) {
        let existingID = draft.id, existingBarcode = draft.barcode, wasShared = draft.shared
        draft = product.food; draft.id = existingID; draft.shared = wasShared
        if product.food.isCommunity { draft.chain = "mine"; draft.contributor = nil }
        if draft.barcode == nil { draft.barcode = existingBarcode }
        per100 = product.per100; servingSize = 100; servingUnit = product.unit
        servings = 1; scanBasisConfirmed = true
        byWeight = product.per100 && savePortion != nil; weight = 100
        if draft.barcode != nil { keepInMyFoods = UserDefaults.standard.object(forKey: Self.keepKey) as? Bool ?? true }
        energyUnit = "Cal"; energy = product.food.cal
        scannedText = ""; scanPreview = nil; scanError = nil; scanColumn = 0
    }
    private func scan(data: Data) {
        scanning = true; scanError = nil; scannedText = ""; scanColumn = 0
        Task {
            do {
                let text = try await Task.detached(priority: .userInitiated) { try LabelReader.read(data) }.value
                await MainActor.run {
                    scanning = false
                    scannedText = text
                    let layout = LabelParser.layout(text)
                    scanColumn = layout.servingColumn ?? layout.per100Column ?? 0
                    fillScannedNutrition()
                    if text.isEmpty { scanError = String(localized: "No text found. Try a sharper, better-lit photo.") }
                }
            } catch {
                await MainActor.run {
                    scanning = false
                    scanError = String(localized: "Couldn’t read this image. Try a sharper, better-lit photo.")
                }
            }
        }
    }

    private func scan(image: UIImage) {
        // Render upright before encoding; OCR runs off the main thread for both sources.
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let upright = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        guard let data = upright.jpegData(compressionQuality: 0.95) else { scanError = String(localized: "Couldn’t read this photo. Try again."); return }
        scanPreview = upright
        scan(data: data)
    }

    private func fillScannedNutrition() {
        let layout = LabelParser.layout(scannedText)
        let values = LabelParser.servingSuggestions(scannedText, column: scanColumn)
        let hundred = layout.per100Column == scanColumn
        per100 = hundred && layout.amount == nil
        // Per-100 figures with no serving size on the label: keep them per 100, and log by the weight eaten.
        servingSize = layout.amount ?? 100
        servingUnit = layout.unit
        draft.serve = layout.servingDescription ?? (per100 ? "100 \(layout.unit)" : "1 serving")
        byWeight = per100 && savePortion != nil
        if let amount = layout.amount { weight = amount }
        scanBasisConfirmed = layout.servingColumn == scanColumn || hundred
        let calories = values["cal"] ?? 0
        energy = energyUnit == "kJ" ? calories * 4.184 : calories
        draft.p = values["p"] ?? 0
        draft.c = values["c"]; draft.f = values["f"]
        draft.nut = values.filter { !["cal", "p", "c", "f"].contains($0.key) }
        servings = 1
        scanError = values["cal"] == nil ? String(localized: "Energy wasn't recognised. Check the column or enter the label's energy manually.") : nil
    }

    private func openScanner(directPhoto: Bool = false) {
        Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            if allowed {
                if directPhoto { takingPhoto = true } else { capturingPhoto = true }
            } else { cameraDenied = true }
        }
    }
}

enum LabelReader {
    static func read(_ data: Data) throws -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { throw CocoaError(.fileReadCorruptFile) }
        let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString: Any]
        let orientation = CGImagePropertyOrientation(rawValue: properties?[kCGImagePropertyOrientation] as? UInt32 ?? 1) ?? .up
        return try read(image, orientation: orientation)
    }

    static func read(_ image: UIImage) throws -> String {
        guard let cgImage = image.cgImage else { throw CocoaError(.fileReadCorruptFile) }
        return try read(cgImage, orientation: image.cgImageOrientation)
    }

    private static func read(_ image: CGImage, orientation: CGImagePropertyOrientation) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0.01
        try VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:]).perform([request])
        // Vision often returns the nutrient name and each value as separate boxes.
        // Reassemble horizontal rows before parsing, preserving left-to-right columns.
        var rows: [[VNRecognizedTextObservation]] = []
        for observation in (request.results ?? []).sorted(by: { $0.boundingBox.midY > $1.boundingBox.midY }) {
            if let index = rows.firstIndex(where: { row in
                guard let anchor = row.first else { return false }
                return abs(anchor.boundingBox.midY - observation.boundingBox.midY) < min(anchor.boundingBox.height, observation.boundingBox.height) * 0.55
            }) { rows[index].append(observation) }
            else { rows.append([observation]) }
        }
        return rows.map { row in
            row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                .compactMap { $0.topCandidates(1).first?.string }.joined(separator: "  ")
        }.joined(separator: "\n")
    }
}

private extension UIImage {
    var cgImageOrientation: CGImagePropertyOrientation {
        switch imageOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}

private struct NutritionPhotoCamera: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.cameraCaptureMode = .photo
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: NutritionPhotoCamera
        init(_ parent: NutritionPhotoCamera) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            else { parent.onCancel() }
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.onCancel() }
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    let onCancel: () -> Void
    let onError: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let picker = VNDocumentCameraViewController()
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    @MainActor final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            if scan.pageCount > 0 { parent.onImage(scan.imageOfPage(at: 0)) } else { parent.onCancel() }
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.onCancel() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { parent.onError() }
    }
}

struct RecipeEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var food: Food?
    /// True for a recipe filled in from a web page: new, though it already has a name and ingredients.
    var imported = false
    /// Called after saving, as well as closing this screen.
    var saved: (() -> Void)? = nil
    @State private var name = ""
    @State private var servings = 1.0
    @State private var ingredients: [Portion] = []
    @State private var picking = false
    @State private var own = false
    @State private var editingItem: Portion?
    var recipe: Food {
        var value = Nutrition(ingredients).food(name: name, servings: max(servings,0.001), ingredients: ingredients)
        value.id = food?.id ?? value.id; value.serve = "1 of \(servings.number) servings"; value.note = food?.note
        return value
    }
    var body: some View {
        LeanrForm {
            Section { TextField("Recipe name", text: $name); NumberField(title: String(localized: "Recipe makes (servings)"), value: $servings, places: 2) }
            Section {
                ForEach(ingredients) { item in
                    VStack(alignment: .leading) {
                        Button { editingItem = item } label: {
                            HStack {
                                Text(item.food.name).font(.roboto(.headline))
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens it to change the amount or options")
                        NumberField(title: String(localized: "Servings of ingredient"), value: Binding(get: { ingredients.first { $0.id == item.id }?.quantity ?? 1 }, set: { quantity in
                            if let i = ingredients.firstIndex(where: { $0.id == item.id }) { ingredients[i].quantity = quantity }
                        }), places: 2)
                    }
                }.onDelete { ingredients.remove(atOffsets: $0) }
                Button("Choose a food") { picking = true }
                Button("Enter ingredient nutrition") { own = true }
            } header: { Text("Ingredients") } footer: {
                if !ingredients.isEmpty { Text("Tap an ingredient to change it. Swipe to remove it.") }
            }
            if !ingredients.isEmpty {
                Section("Whole recipe") { NutritionView(total: Nutrition(ingredients), details: false) }
                Section("Per serving") { NutritionView(total: Nutrition([Portion(food: recipe)])) }
            }
        }.navigationTitle(food == nil || imported ? "Build a recipe" : "Edit recipe")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if store.saveFood(recipe) { store.notice = String(localized: "Saved \(recipe.name)"); dismiss(); saved?() } }.disabled(!recipe.isValid || ingredients.isEmpty || servings <= 0) }
            }
            .onAppear { if let food, ingredients.isEmpty { name = food.name; servings = food.recipeYield ?? 1; ingredients = recipesBrokenUp(food.ingredients ?? []) } }
            .sheet(isPresented: $picking) { NavigationStack { BrowseView(pick: { portion in ingredients = recipesBrokenUp(ingredients + [portion]); picking = false }, pickTitle: String(localized: "Add to recipe"), quickAddLabel: String(localized: "Add")).toolbar { Button("Done") { picking = false } } } }
            .sheet(isPresented: $own) { NavigationStack { FoodEditor(food: nil) { ingredients.append(Portion(food: $0)); own = false; return true } } }
            .sheet(item: $editingItem) { item in
                PortionEditSheet(item: item, title: String(localized: "Update ingredient")) { changed in
                    guard let i = ingredients.firstIndex(where: { $0.id == item.id }) else { return }
                    ingredients[i] = changed
                    ingredients = recipesBrokenUp(ingredients)
                }
            }
    }
}
