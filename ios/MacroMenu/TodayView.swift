import SwiftUI
import Combine

struct TodayView: View {
    @Environment(AppStore.self) private var store
    @State private var date = Date()
    @AppStorage(MacroColours.proteinKey) private var proteinColour = "blue"
    @AppStorage(MacroColours.carbsKey) private var carbsColour = "orange"
    @AppStorage(MacroColours.fatKey) private var fatColour = "red"
    @State private var quick = false
    @State private var quickAdd = false
    @State private var barcode = false
    @State private var choosing = false
    @State private var photo = false
    @State private var describing = false
    @State private var scanningMenu = false
    @State private var showPremium = false
    @State private var editing: LogEntry?
    @State private var editingTargets = false
    @State private var showingCalendar = false
    @State private var now = Date()
    @State private var mealTime = MealTime.suggested()
    @State private var sharing: MealShareRequest?
    @State private var tip: FeatureTip?
    @State private var planning = false
    @State private var breakdown = false
    /// The day the calorie bank row was closed on; it's back the next day.
    @AppStorage("calorieBank.hiddenDay") private var bankHiddenDay = ""
    @Environment(HealthSync.self) private var health
    @Environment(Navigator.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    var key: String { dayKey(date) }
    var entries: [LogEntry] { store.data.logs[key] ?? [] }
    var total: Nutrition { Nutrition(entries.flatMap(\.items)) }
    /// The total the figures show. It waits while a sheet is up, so a new meal rolls in once the sheet has gone, where you can see it.
    @State private var held: Nutrition?
    private var shown: Nutrition { held ?? total }
    private var covered: Bool { quick || quickAdd || barcode || choosing || photo || describing || editing != nil }
    /// The calories just added, while they rise off the ring.
    @State private var gained: (id: UUID, calories: Double)?
    private struct DayFigure: Equatable { var day: String; var calories: Double }
    var goals: Goals { key == dayKey(now) ? store.goals : store.data.dayGoals[key] ?? store.goals }
    var isToday: Bool { key == dayKey(now) }
    /// What the calorie bank adds to this day's target (on a day it was opened or went over), and what it holds going into today.
    var bankExtra: Double { CalorieBank.extra(store.data, goals: goals, on: date) }
    var bankBalance: Double { CalorieBank.balance(store.data, goals: store.goals, before: date) }
    var calorieTarget: Double? { goals.values["cal"].map { $0 + bankExtra } }
    /// Targets other than calories, split into the three macros and everything else.
    var macroKeys: [String] { ["p", "c", "f"].filter { goals.values[$0] != nil } }
    var otherKeys: [String] { nutrientNames.map(\.key).filter { !["cal", "p", "c", "f"].contains($0) && goals.values[$0] != nil } }
    var partialNames: [String] {
        guard !entries.isEmpty else { return [] }
        return nutrientNames.filter { n in
            goals.values[n.key] != nil && (total.isPartial(n.key) || (!["cal", "p", "c", "f"].contains(n.key) && total.nut[n.key] == nil))
        }.map(\.label)
    }
    private func ringStat(_ title: LocalizedStringKey, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.roboto(.caption)).foregroundStyle(.secondary)
            CountingNumber(value) { String(localized: "\($0.number) Cal") }.font(.roboto(.headline, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                .figureChange(value, animation: .counting)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    /// The link fills the space under the bars beside the ring, unless more rows follow below the ring.
    private var breakdownBesideRing: Bool {
        goals.values["cal"] != nil && !typeSize.isAccessibilitySize && otherKeys.isEmpty && partialNames.isEmpty
    }
    private var breakdownLink: some View {
        HStack(spacing: 4) {
            Spacer(minLength: 0)
            Text("Full breakdown")
            Image(systemName: "chevron.right").imageScale(.small)
        }
        .font(.roboto(.caption, weight: .medium)).foregroundStyle(.tint)
        .accessibilityHidden(true)
    }
    /// Does what a feature tip's button offers, then retires the tip.
    private func act(on action: FeatureTip.Action, tip shown: FeatureTip) {
        close(shown)
        switch action {
        case .describe: describing = true
        case .scan: barcode = true
        case .photo: photo = true
        case .plan: planAhead()
        case .settings: nav.requestedSheet = .settings
        case .reminders: nav.requestedSheet = .reminders
        case .find: nav.tab = .find
        case .progress: nav.tab = .progress
        }
    }
    private func close(_ shown: FeatureTip) {
        FeatureTips.finish(shown)
        withAnimation { tip = nil }
    }
    var body: some View {
        LeanrList {
            if let tip {
                Section {
                    FeatureTipCard(tip: tip, act: { act(on: $0, tip: tip) }, dismiss: { close(tip) })
                }
            }
            Section {
                let previous = Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("Previous day")
                let next = Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle()) }.disabled(isToday).accessibilityLabel("Next day")
                let picker = DatePicker("Day", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden().controlSize(.small)
                FoldRow { fold in
                    if typeSize.isAccessibilitySize {
                        // At the largest text sizes the date needs the whole row, so the arrows go underneath.
                        VStack(spacing: 4) { picker.leftOfFold(fold); HStack { previous; Spacer(); next } }
                    } else {
                        // The date sits in the middle of the row, or against the fold on a partly open iPhone Duo.
                        ZStack {
                            HStack { previous; Spacer(); next }
                            picker.frame(maxWidth: fold == nil ? nil : .infinity, alignment: .trailing).leftOfFold(fold)
                        }
                    }
                }
                .buttonStyle(.borderless)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                // The day sits straight on the background, under the title, rather than in a card of its own.
                .listRowBackground(Color.clear)
                if !isToday {
                    Button("Jump to today") { date = Date() }.font(.roboto(.subheadline, weight: .medium)).frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
            }
            .listSectionSpacing(.custom(8))
            Section {
                VStack(spacing: 18) {
                    // The ring sits above the bars at the largest text sizes, so neither gets squeezed.
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 20)) : AnyLayout(HStackLayout(spacing: 20))
                    layout {
                        if let cal = calorieTarget {
                            CalorieRing(eaten: shown.cal, target: cal).overlay(alignment: .top) {
                                if let gained { GainedFigure(amount: gained.calories).id(gained.id) }
                            }
                        }
                        VStack(spacing: 14) {
                            if let cal = calorieTarget {
                                // Eaten and target beside the ring, so the ring's "left" figure has its working.
                                // Side by side normally; stacked at larger sizes so "2,200 Cal" stays on one line.
                                let statLayout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 16))
                                statLayout { ringStat("Eaten", shown.cal); ringStat("Target", cal) }
                                    .accessibilityElement(children: .combine)
                            } else if macroKeys.isEmpty {
                                CountingNumber(shown.cal) { String(localized: "\($0.number) Cal eaten") }.font(.roboto(.title3, weight: .bold))
                                    .figureChange(shown.cal, animation: .counting).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ForEach(macroKeys, id: \.self) { key in bar(key) }
                            if breakdownBesideRing { breakdownLink.padding(.top, 2) }
                        }
                    }
                    if !otherKeys.isEmpty {
                        LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 14) {
                            ForEach(otherKeys, id: \.self) { key in bar(key) }
                        }
                    }
                    if !partialNames.isEmpty {
                        Text("Partial data for \(partialNames.joined(separator: ", ")): some logged items don't list them.")
                            .font(.roboto(.caption)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !breakdownBesideRing { breakdownLink }
                }
                .padding(.vertical, 6)
                // The whole card opens the day's breakdown: every food, macro and micronutrient.
                .contentShape(Rectangle())
                .onTapGesture { breakdown = true }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Shows everything logged on this day, with micronutrients.")
                .accessibilityAction { breakdown = true }
                if CalorieBank.isOn(store.data), isToday, bankHiddenDay != key, goals.values["cal"] != nil { bankRow }
            } header: {
                HStack {
                    Text(goals.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix("targets") ? goals.displayName : String(localized: "\(goals.displayName) targets"))
                    Spacer()
                    Button("Edit") { editingTargets = true }.font(.roboto(.subheadline, weight: .medium)).textCase(nil)
                }
            }
            Section("Log food") {
                Picker("Log to", selection: $mealTime) {
                    ForEach(MealTime.allCases) { Text($0.title).tag($0) }
                }
                // The three ways to add food sit side by side; at the largest text sizes they stack so no label breaks.
                FoldRow { fold in
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10))
                        : typeSize >= .xLarge ? AnyLayout(TwoColumnLayout(spacing: 10, fold: fold))
                        : AnyLayout.columns(spacing: 10, fold: fold)
                    layout {
                        LogMethodButton(title: "Scan", label: "Scan product barcode", systemImage: "barcode.viewfinder") { barcode = true }
                        if MealPhoto.canOffer {
                            LogMethodButton(title: "Photo", label: "Photo of your meal", systemImage: "camera.viewfinder") { photo = true }
                        }
                        LogMethodButton(title: "Describe", label: "Describe your meal", systemImage: "text.bubble") { describing = true }
                        LogMethodButton(title: "Quick add", label: "Quick add calories and macros", systemImage: "plusminus") { quickAdd = true }
                    }
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                Button { scanMenu() } label: {
                    HStack {
                        Label("Scan a menu", systemImage: "menucard")
                        if !Premium.isUnlocked {
                            Spacer()
                            Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Color(.secondaryLabel)).accessibilityLabel("Even Leanrrr")
                        }
                    }
                }
                Button { planAhead() } label: {
                    HStack {
                        Label("Plan ahead", systemImage: "calendar.badge.plus")
                        Spacer()
                        Image(systemName: Premium.isUnlocked ? "chevron.right" : "lock.fill")
                            .font(.footnote.weight(Premium.isUnlocked ? .semibold : .regular)).foregroundStyle(Color(Premium.isUnlocked ? .tertiaryLabel : .secondaryLabel))
                            .accessibilityHidden(Premium.isUnlocked)
                            .accessibilityLabel("Even Leanrrr")
                    }
                }
            }
            PlannedSection(date: date)
            ForEach(MealTime.allCases) { category in
                let meals = entries.filter { $0.mealTime == category }
                Section {
                    ForEach(meals) { entry in logRow(entry) }
                } header: {
                    HStack {
                        NavigationLink {
                            MealTimeDetailView(mealTime: category, date: date)
                        } label: {
                            // An empty meal is just its header, not a cell repeating "nothing yet".
                            let calories = Nutrition(meals.flatMap(\.items)).cal
                            let status = (meals.isEmpty
                                ? Text("Nothing yet").foregroundStyle(.secondary)
                                : Text("\(calories.number) Cals").monospacedDigit()).rolling(calories)
                            HStack {
                                if typeSize.isAccessibilitySize {
                                    // At the largest sizes the status goes under the name, so neither breaks mid-word.
                                    VStack(alignment: .leading, spacing: 2) { Text(category.title); status }
                                    Spacer(minLength: 0)
                                } else {
                                    Text(category.title)
                                    Spacer()
                                    status
                                }
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("View \(category.title) calories and macros")
                        Menu {
                            let pinned = store.pinnedFoods
                            if !pinned.isEmpty {
                                Section("Pinned") {
                                    ForEach(pinned) { food in
                                        Button("\(food.name) · \(food.cal.number) Cal", systemImage: "pin") {
                                            if store.log([Portion(food: food)], name: food.name, date: date, mealTime: category) {
                                                store.notice = String(localized: "Logged to \(category.title.lowercased())")
                                            }
                                        }
                                    }
                                }
                            }
                            Button("Scan barcode") { mealTime = category; barcode = true }
                            if MealPhoto.canOffer { Button("Photo of your meal") { mealTime = category; photo = true } }
                            Button("Describe your meal") { mealTime = category; describing = true }
                            if Premium.isUnlocked {
                                Button("Scan a menu") { mealTime = category; scanMenu() }
                            } else {
                                Button("Scan a menu", systemImage: "lock.fill") { mealTime = category; scanMenu() }
                            }
                            Button("Quick add calories and macros") { mealTime = category; quickAdd = true }
                            Button("Enter a food / scan label") { mealTime = category; quick = true }
                            Button("Choose menu item") { mealTime = category; choosing = true }
                        } label: { Image(systemName: "plus.circle").font(.title3).padding(4) } primaryAction: {
                            // A tap goes straight to the menu; holding shows the other ways to add.
                            mealTime = category; choosing = true
                        }
                            .accessibilityLabel("Add to \(category.title)")
                            .accessibilityHint("Opens the menu. Hold for pinned foods, barcode, photo, describing it and quick add.")
                    }
                }
                // Empty meals sit close together as a short list of headers.
                .listSectionSpacing(meals.isEmpty ? .custom(0) : .default)
            }
            if entries.contains(where: { $0.mealTime == nil }) {
                Section {
                    ForEach(entries.filter { $0.mealTime == nil }) { entry in logRow(entry) }
                } header: { Text("Unassigned") } footer: {
                    Text("Tap an earlier entry to assign it to a meal time.")
                }
            }
            Section {
                WaterRow(date: date)
                StepsRow(date: date)
                ActiveEnergyRow(date: date)
            }
            Section {
                TileRow {
                    Button { choosing = true } label: { TileLabel(title: String(localized: "Log a menu item"), systemImage: "fork.knife") }
                    Button { quick = true } label: { TileLabel(title: String(localized: "Enter a food"), systemImage: "square.and.pencil") }
                    if !entries.isEmpty {
                        Menu {
                            Button("Whole day as image", systemImage: "photo") { sharing = .day(entries, on: date) }
                            Section("One meal as image") {
                                ForEach(MealTime.allCases.filter { time in entries.contains { $0.mealTime == time } }) { time in
                                    Button(time.title) { sharing = .meal(time, entries, on: date) }
                                }
                            }
                            ShareLink("Day as text", item: mealText("\(date.formatted(date: .complete,time: .omitted))", entries.flatMap(\.items)))
                        } label: { TileLabel(title: String(localized: "Share day"), systemImage: "square.and.arrow.up") }
                    }
                }
            }
        }.navigationTitle(isToday ? "Today" : "Daily log")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingCalendar = true } label: {
                        Label("\(store.data.widgetCalories.streak(on: now))", systemImage: "calendar")
                    }.accessibilityLabel("Tracking calendar, \(store.data.widgetCalories.streak(on: now)) day streak")
                }
            }
            .navigationDestination(isPresented: $breakdown) { DayBreakdownView(date: date, goals: goals) }
            .sheet(item: $sharing) { request in NavigationStack { MealSharePreview(request) } }
            .sheet(isPresented: $showingCalendar) {
                NavigationStack { TrackingCalendarView(selectedDate: $date) }
            }
            .navigationDestination(isPresented: $editingTargets) { TargetsView() }
            .sheet(isPresented: $quickAdd) {
                NavigationStack {
                    QuickAddView(mealTime: mealTime) { portion, time in
                        guard store.log([portion], name: portion.food.name, date: date, mealTime: time) else { return false }
                        store.notice = String(localized: "Logged to \(time.title.lowercased())")
                        return true
                    }
                }.presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $quick) { NavigationStack {
                FoodEditor(food: nil, savePortion: { store.log([$0], name: $0.food.name, date: date, mealTime: mealTime) }) {
                    store.log([Portion(food: $0)], name: $0.name, date: date, mealTime: mealTime)
                }
            } }
            .task(id: covered) {
                if covered { held = total; return }
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { held = nil }
            }
            .onChange(of: DayFigure(day: key, calories: shown.cal)) { old, new in
                if old.day == new.day, new.calories > old.calories { gained = (UUID(), new.calories - old.calories) }
            }
            .onChange(of: barcode) { if barcode { FeatureTips.markUsed(.scan) } }
            .task(id: nav.scanRequested) {
                // From the Scan control: log to today, at the meal time it is now. A short wait lets launch, or a sheet that
                // was up, settle first, or the scanner wouldn't open. The request stays until the scanner is showing.
                guard nav.scanRequested else { return }
                date = Date(); mealTime = MealTime.suggested()
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled { barcode = true }
            }
            .onChange(of: photo) { if photo { FeatureTips.markUsed(.photo) } }
            .onChange(of: describing) { if describing { FeatureTips.markUsed(.describe) } }
            .navigationDestination(isPresented: $planning) { PlanView() }
            .task { tip = await FeatureTips.current(store: store, health: health) }
            .sheet(isPresented: $barcode) {
                BarcodeFoodFlow(savePortion: { store.log([$0], name: $0.food.name, date: date, mealTime: mealTime) }) {
                    store.log([Portion(food: $0)], name: $0.name, date: date, mealTime: mealTime)
                }
                .onAppear { nav.scanRequested = false }
            }
            .sheet(isPresented: $photo) {
                NavigationStack {
                    MealPhotoView(mealTime: mealTime) { portions, name in
                        guard store.log(portions, name: name, date: date, mealTime: mealTime) else { return false }
                        store.notice = String(localized: "Logged to \(mealTime.title.lowercased())")
                        return true
                    }
                }
            }
            .sheet(isPresented: $describing) {
                NavigationStack {
                    MealTextView(mealTime: mealTime) { portions, name in
                        guard store.log(portions, name: name, date: date, mealTime: mealTime) else { return false }
                        store.notice = String(localized: "Logged to \(mealTime.title.lowercased())")
                        return true
                    }
                }
            }
            .sheet(isPresented: $showPremium) { PremiumView() }
            .sheet(isPresented: $scanningMenu) {
                NavigationStack {
                    MenuScanView(mealTime: mealTime) { portions, name in
                        guard store.log(portions, name: name, date: date, mealTime: mealTime) else { return false }
                        store.notice = String(localized: "Logged to \(mealTime.title.lowercased())")
                        return true
                    }
                }
            }
            .sheet(isPresented: $choosing) { NavigationStack { BrowseView(pick: { portion in
                if store.log([portion],name: portion.food.name,date: date, mealTime: mealTime) { choosing = false; store.notice = String(localized: "Logged to \(mealTime.title.lowercased())") }
            }, pickTitle: String(localized: "Log to \(mealTime.title)")).toolbar { Button("Done") { choosing = false } } } }
            .sheet(item: $editing) { entry in NavigationStack { LogEditor(entry: entry, day: key) } }
            .onReceive(timer) { value in
                let followingToday = dayKey(date) == dayKey(now)
                now = value
                if followingToday { date = value }
            }
    }
    /// Menu scanning is part of Even Leanrrr: without it, the button opens the Even Leanrrr screen instead.
    private func scanMenu() {
        if Premium.isUnlocked { scanningMenu = true } else { showPremium = true }
    }
    /// Plan ahead is part of Even Leanrrr too. Meals already planned still show on Today and can be ticked off.
    /// The calorie bank under the ring: what's saved this week, and a button to add it to today's target or take it off again.
    /// A day that saved a lot is named, since a big saving is often a meal that wasn't logged. The X hides it until tomorrow.
    private var bankRow: some View {
        // Going over today's target uses the bank by itself, only by what it went over, so there's nothing to put back.
        let opened = CalorieBank.isOpen(store.data, on: key)
        let open = bankExtra > 0 || opened
        let check = open ? nil : CalorieBank.dayToCheck(store.data, goals: store.goals, before: date)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "banknote").foregroundStyle(.tint).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        if open {
                            Text("\(bankExtra.rounded().number) Cal from your bank").font(.roboto(.subheadline, weight: .medium))
                            Group {
                                if opened { Text("Added to today's target") }
                                else if bankBalance > bankExtra { Text("Covers what you went over. \((bankBalance - bankExtra).rounded().number) Cal still banked") }
                                else { Text("Covers what you went over") }
                            }
                            .font(.roboto(.caption)).foregroundStyle(.secondary)
                        } else if bankBalance > 0 {
                            Text("\(bankBalance.rounded().number) Cal banked this week").font(.roboto(.subheadline, weight: .medium))
                            Text("Save it for a bigger meal out, or use it today").font(.roboto(.caption)).foregroundStyle(.secondary)
                        } else {
                            Text("Calorie bank").font(.roboto(.subheadline, weight: .medium))
                            Text("Finish a day under your target to start saving").font(.roboto(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if opened {
                        Button("Put back") { store.openCalorieBank(false) }
                            .buttonStyle(.bordered).font(.roboto(.subheadline, weight: .medium))
                    } else if !opened, bankBalance > bankExtra {
                        Button("Use today") {
                            if Premium.isUnlocked {
                                if store.openCalorieBank(true) { store.notice = String(localized: "Added \(bankBalance.rounded().number) Cal to today") }
                            } else { showPremium = true }
                        }
                        .buttonStyle(.borderedProminent).font(.roboto(.subheadline, weight: .medium))
                    }
                }
                if let check, let day = Water.date(of: check.day) {
                    let weekday = day.formatted(.dateTime.weekday(.wide))
                    Button { date = day.addingTimeInterval(12 * 3600) } label: {
                        Text("\(check.saved.rounded().number) Cal of it is from \(weekday). Missed a meal? Check \(weekday) \(Image(systemName: "chevron.right"))")
                            .font(.roboto(.caption, weight: .medium)).multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.borderless)
                }
            }
            Button {
                withAnimation { bankHiddenDay = key }
                store.notice = String(localized: "Calorie bank hidden until tomorrow")
            } label: {
                Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Hide the calorie bank until tomorrow")
        }
        .accessibilityElement(children: .contain)
    }
    private func planAhead() {
        if Premium.isUnlocked { planning = true } else { showPremium = true }
    }
    private func logRow(_ entry: LogEntry) -> some View {
        Button { editing = entry } label: {
            // The time sits beside the name; at the largest text sizes it drops below so the name keeps the full width.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.name).font(.roboto(.headline)).foregroundStyle(.primary)
                    Text(Nutrition(entry.items).text).font(.roboto(.caption)).foregroundStyle(.secondary)
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                Text(entry.time.formatted(date: .omitted, time: .shortened)).font(.roboto(.caption)).foregroundStyle(.secondary)
            }.padding(.vertical, 2)
        }
        .swipeActions {
            Button("Delete", role: .destructive) { store.change(undo: String(localized: "Deleted \(entry.name)")) { $0.logs[key]?.removeAll { $0.id == entry.id } } }
            Button("Copy to today") {
                if store.log(entry.items, name: entry.name, date: Date(), mealTime: entry.mealTime) { store.notice = String(localized: "Copied to today") }
            }.tint(.blue)
        }
    }
    private func shift(_ days: Int) {
        let moved = Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
        date = min(Date(), moved)
    }
    private func bar(_ key: String) -> some View {
        let n = nutrientNames.first { $0.key == key }!
        let choices = Premium.macroChoices(proteinColour, carbsColour, fatColour)
        let style = ["p", "c", "f"].contains(key) ? AnyShapeStyle(MacroColours.colour(key, choices: choices)) : nutrientStyle(key)
        return TargetBar(label: n.label, value: shown.value(key), target: goals.values[key] ?? 0, unit: n.unit, minimum: goals.minimums.contains(key), style: style)
    }
}

struct MealTimeDetailView: View {
    @Environment(AppStore.self) private var store
    let mealTime: MealTime
    let date: Date
    @State private var editing: LogEntry?
    @State private var savingRecipe = false
    @State private var sharing: MealShareRequest?

    private var entries: [LogEntry] {
        (store.data.logs[dayKey(date)] ?? []).filter { $0.mealTime == mealTime }
    }
    /// The one meal's name, or "Dinner 21 Oct" for several, to change before saving.
    private var recipeName: String {
        entries.count == 1 ? entries[0].name : "\(mealTime.title) \(date.formatted(.dateTime.day().month(.abbreviated)))"
    }

    var body: some View {
        LeanrList {
            Section {
                Text(date.formatted(date: .complete, time: .omitted))
                    .font(.roboto(.subheadline)).foregroundStyle(.secondary)
                NutritionView(total: Nutrition(entries.flatMap(\.items)))
            } header: {
                Text("\(mealTime.title) totals")
            } footer: {
                Text("Includes only food logged to \(mealTime.title.lowercased()) on this day.")
            }
            Section("Logged food") {
                if entries.isEmpty {
                    Text("Nothing logged for \(mealTime.title.lowercased()) yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    Button { editing = entry } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(entry.name).font(.roboto(.headline))
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption)
                            }
                            Text(Nutrition(entry.items).text)
                                .font(.roboto(.caption)).foregroundStyle(.secondary)
                        }.foregroundStyle(.primary)
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { store.change(undo: String(localized: "Deleted \(entry.name)")) { $0.logs[dayKey(date)]?.removeAll { $0.id == entry.id } } }
                    }
                }
            }
            if !entries.isEmpty {
                Section {
                    Button { sharing = .meal(mealTime, entries, on: date) } label: { Label("Share as image", systemImage: "photo") }
                    Button { savingRecipe = true } label: { Label("Save as a recipe", systemImage: "carrot") }
                } footer: {
                    Text("Puts everything in \(mealTime.title.lowercased()) into one recipe in My foods, so you can log it again in one go and change the amounts each time.")
                }
            }
        }
        .navigationTitle(mealTime.title)
        .sheet(item: $sharing) { request in NavigationStack { MealSharePreview(request) } }
        .sheet(isPresented: $savingRecipe) {
            NavigationStack {
                RecipeEditor(food: .recipeDraft(name: recipeName, from: entries.flatMap(\.items)), imported: true) { store.notice = String(localized: "Saved to My foods") }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { entry in
            NavigationStack { LogEditor(entry: entry, day: dayKey(date)) }
        }
    }
}

/// Changes a logged meal: its name, meal time and day, the amounts, and which foods are in it.
/// Nothing changes until Save, and Undo puts the old version back.
struct LogEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var entry: LogEntry
    @State private var date: Date
    @State private var picking = false
    @State private var confirmingDelete = false
    @State private var sharingImage = false
    @State private var original: LogEntry
    /// Which amounts are shown in grams or mL rather than servings, by portion. Only how they're shown: the log keeps servings.
    @State private var byWeight: [Portion.ID: Bool] = [:]
    let day: String

    init(entry: LogEntry, day: String) {
        // A recipe made from another recipe lists that recipe's ingredients, so each one can be changed here.
        var entry = entry
        entry.items = entry.items.map { var item = $0; item.food = item.food.brokenIntoIngredients; return item }
        self.day = day
        _original = State(initialValue: entry)
        _entry = State(initialValue: entry)
        _date = State(initialValue: Self.date(of: day) ?? entry.time)
        // Foods start the way they were logged; a recipe's weighed ingredients start in grams, as the recipe lists them.
        var weighed: [Portion.ID: Bool] = [:]
        for item in entry.items {
            if item.setup?.byWeight == true, item.food.servingWeight != nil { weighed[item.id] = true }
            for ingredient in item.ingredientPortions ?? [] where ingredient.food.servingWeight != nil { weighed[ingredient.id] = true }
        }
        _byWeight = State(initialValue: weighed)
    }

    private func unit(_ id: Portion.ID) -> Binding<Bool> {
        Binding(get: { byWeight[id] ?? false }, set: { byWeight[id] = $0 })
    }

    private var newDay: String { dayKey(date) }
    private var changed: Bool { entry != original || newDay != day }
    /// "Dinner · 21 Oct" on the share card.
    private var shareSubtitle: String {
        let when = date.formatted(.dateTime.day().month(.abbreviated))
        return entry.mealTime.map { "\($0.title) · \(when)" } ?? when
    }

    var body: some View {
        LeanrForm {
            Section {
                TextField("Meal name", text: $entry.name, axis: .vertical)
                OffensiveTextNote(entry.name)
                Picker("Meal time", selection: $entry.mealTime) {
                    Text("Unassigned").tag(MealTime?.none)
                    ForEach(MealTime.allCases) { Text($0.title).tag(Optional($0)) }
                }
                DatePicker("Day", selection: $date, in: ...Date(), displayedComponents: .date)
            }
            Section {
                if entry.items.isEmpty { Text("Add at least one food to keep this meal.").foregroundStyle(.secondary) }
                ForEach($entry.items) { $item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.food.name).font(.roboto(.headline))
                        Text("\((item.food.cal * item.quantity).number) Cal · \((item.food.p * item.quantity).number) g protein")
                            .font(.roboto(.caption)).foregroundStyle(.secondary)
                        PortionAmountField(servings: $item.quantity, weight: item.food.servingWeight, byWeight: unit(item.id),
                                           spokenTitle: String(localized: "Amount of \(item.food.name)"))
                    }
                    .padding(.vertical, 2)
                }
                .onDelete { entry.items.remove(atOffsets: $0) }
                Button { picking = true } label: { Label("Add food", systemImage: "plus.circle.fill") }
            } header: { Text("Foods") } footer: { Text("Swipe a food to take it out.") }
            ForEach(entry.items) { item in
                if let ingredients = item.ingredientPortions {
                    Section {
                        ForEach(ingredients) { ingredient in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(ingredient.food.name).font(.roboto(.headline))
                                Text("\((ingredient.food.cal * ingredient.quantity).rounded().number) Cal · \((ingredient.food.p * ingredient.quantity).number) g protein")
                                    .font(.roboto(.caption)).foregroundStyle(.secondary)
                                PortionAmountField(servings: amount(of: ingredient.id, in: item.id), weight: ingredient.food.servingWeight,
                                                   byWeight: unit(ingredient.id), spokenTitle: String(localized: "Amount of \(ingredient.food.name)"))
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { removeIngredients(at: $0, from: item.id) }
                        .deleteDisabled(ingredients.count == 1)
                    } header: { Text("In \(item.food.name)") } footer: {
                        Text("Change an amount or swipe one out for this meal only. Your saved recipe stays as it is.")
                    }
                }
            }
            if !entry.items.isEmpty {
                Section("Totals") { NutritionView(total: Nutrition(entry.items)) }
                Section {
                    Button { sharingImage = true } label: { Label("Share as image", systemImage: "photo") }
                } footer: {
                    Text(entry.items.contains { $0.ingredientPortions != nil }
                         ? "A story-sized card with the macros and ingredients, for Instagram, TikTok or Photos."
                         : "A story-sized card with the macros, for Instagram, TikTok or Photos.")
                }
            }
            Section {
                Button(role: .destructive) { confirmingDelete = true } label: {
                    Label("Delete from log", systemImage: "trash").foregroundStyle(.red).frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Edit logged meal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(!changed || !entry.isValid || entry.name.trimmingCharacters(in: .whitespaces).isEmpty || ContentFilter.flags([entry.name]))
            }
        }
        .sheet(isPresented: $picking) {
            NavigationStack {
                BrowseView(pick: { portion in
                    var fresh = portion; fresh.id = UUID()
                    if let i = entry.items.firstIndex(where: { $0.food == fresh.food }) { entry.items[i].quantity += fresh.quantity }
                    else { entry.items.append(fresh) }
                    entry.items = combined(entry.items)
                    picking = false
                }, pickTitle: String(localized: "Add to \(entry.name)"), quickAddLabel: String(localized: "Add"))
                .toolbar { Button("Done") { picking = false } }
            }
        }
        .sheet(isPresented: $sharingImage) {
            NavigationStack { MealSharePreview(name: entry.name, items: entry.items, subtitle: shareSubtitle) }
        }
        .confirmationDialog("Delete \(original.name) from your log?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete from log", role: .destructive) {
                if store.change(undo: String(localized: "Deleted \(original.name)"), { $0.logs[day]?.removeAll { $0.id == original.id } }) { dismiss() }
            }
        }
    }

    /// How many servings of a recipe's ingredient are in this logged portion.
    /// Setting it changes the recipe for this meal only and works its figures out again.
    private func amount(of ingredientID: Portion.ID, in itemID: Portion.ID) -> Binding<Double> {
        Binding(get: {
            guard let item = entry.items.first(where: { $0.id == itemID }),
                  let ingredient = item.ingredientPortions?.first(where: { $0.id == ingredientID }) else { return 0 }
            return ingredient.quantity
        }, set: { value in
            guard let i = entry.items.firstIndex(where: { $0.id == itemID }), value.isFinite, value > 0,
                  var ingredients = entry.items[i].food.ingredients,
                  let j = ingredients.firstIndex(where: { $0.id == ingredientID }) else { return }
            let item = entry.items[i]
            // Only an actual change: tapping into the field mustn't rework the figures and turn on Save.
            if let shown = item.ingredientPortions?[j], abs(shown.quantity - value) < 0.000001 { return }
            // Back from this portion to the whole recipe, which the saved figures are worked out from.
            ingredients[j].quantity = value * (item.food.recipeYield ?? 1) / max(item.quantity, 0.001)
            entry.items[i].food = item.food.withIngredients(ingredients)
        })
    }

    private func removeIngredients(at offsets: IndexSet, from itemID: Portion.ID) {
        guard let i = entry.items.firstIndex(where: { $0.id == itemID }), var ingredients = entry.items[i].food.ingredients else { return }
        ingredients.remove(atOffsets: offsets)
        guard !ingredients.isEmpty else { return }
        entry.items[i].food = entry.items[i].food.withIngredients(ingredients)
    }

    private func save() {
        var saved = entry
        saved.name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Moved to another day: same clock time, new date.
        if newDay != day {
            let calendar = Calendar.current
            let clock = calendar.dateComponents([.hour, .minute, .second], from: entry.time)
            saved.time = calendar.date(bySettingHour: clock.hour ?? 12, minute: clock.minute ?? 0, second: clock.second ?? 0, of: date) ?? date
        }
        if store.updateLog(saved, day: day, to: newDay) {
            store.notice = newDay == day ? String(localized: "Saved \(saved.name)") : String(localized: "Moved \(saved.name) to \(date.formatted(date: .abbreviated, time: .omitted))")
            dismiss()
        }
    }

    /// The start of a day key like "2026-10-05".
    static func date(of day: String) -> Date? {
        let formatter = DateFormatter(); formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: day)
    }
}

/// An amount you can type in servings, or in grams or mL for a food with a serving weight, chosen from the menu on the left.
/// `servings` is always servings; switching only changes how it's shown, so the portion stays the same.
struct PortionAmountField: View {
    @Binding var servings: Double
    let weight: (Double, String)?
    @Binding var byWeight: Bool
    var spokenTitle: String

    private var weighed: Bool { byWeight && weight != nil }
    private var unitName: String {
        weight?.1 == "mL" ? String(localized: "mL", comment: "Millilitres") : String(localized: "Grams")
    }
    private var shown: Binding<Double> {
        Binding(get: {
            guard weighed, let weight else { return servings }
            return (servings * weight.0).tenth
        }, set: { value in
            guard value.isFinite, value > 0 else { return }
            if weighed, let weight {
                // Typing the weight it already shows (tapping into the field) mustn't change the servings behind it.
                if abs((servings * weight.0).tenth - value) < 0.0001 { return }
                servings = value / weight.0
            } else { servings = value }
        })
    }

    var body: some View {
        HStack {
            if weight != nil {
                Menu {
                    Picker("Measure in", selection: $byWeight) {
                        Text("Servings").tag(false)
                        Text(unitName).tag(true)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(weighed ? unitName : String(localized: "Servings"))
                        Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
                    }
                }
                .accessibilityLabel("Measure in")
                .accessibilityValue(weighed ? unitName : String(localized: "Servings"))
            } else {
                Text("Servings").accessibilityHidden(true)
            }
            Spacer()
            TextField(weighed ? unitName : String(localized: "Servings"), value: shown, format: decimalFormat(weighed ? 1 : 2))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120)
                .accessibilityLabel(spokenTitle)
        }
    }
}

struct TargetsView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: Goals?
    var body: some View {
        LeanrList {
            Section("Target sets") {
                ForEach(store.data.goalSets) { goal in
                    HStack {
                        Button {
                            store.change { state in
                                state.activeGoal = goal.id
                                state.dayGoals[dayKey(Date())] = goal
                            }
                        } label: { Label(goal.displayName, systemImage: goal.id == store.goals.id ? "checkmark.circle.fill" : "circle") }
                        Spacer()
                        Button("Edit") { editing = goal }.buttonStyle(.borderless)
                    }.swipeActions {
                        if store.data.goalSets.count > 1 {
                            Button("Delete", role: .destructive) { store.deleteGoals(goal) }
                        }
                    }
                }
                Button("Add target set") { var goal = store.goals; goal.id = UUID(); goal.name = "New targets"; editing = goal }
            }
            Section { Text("Switch between training, rest or other day types. Past days keep the target snapshot captured when you logged them. Blank fields are not tracked.").font(.roboto(.subheadline)).foregroundStyle(.secondary) }
        }.navigationTitle("Your targets")
            .sheet(item: $editing) { goals in NavigationStack { GoalEditor(goal: goals) } }
    }
}
struct GoalEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var goal: Goals
    @State private var calculator = false
    var body: some View {
        LeanrForm {
            Section { TextField("Target set name", text: $goal.name) }
            Section("Daily targets") {
                ForEach(nutrientNames, id: \.key) { n in
                    VStack {
                        OptionalNumberField(title: String(localized: "\(n.label) (\(n.unit))"), value: Binding(get: { goal.values[n.key] }, set: { goal.values[n.key] = $0 }))
                        if goal.values[n.key] != nil {
                            Picker("Direction for \(n.label)", selection: Binding(get: { goal.minimums.contains(n.key) }, set: { minimum in
                                if minimum { goal.minimums.insert(n.key) } else { goal.minimums.remove(n.key) }
                            })) { Text("At most").tag(false); Text("At least").tag(true) }.pickerStyle(.segmented)
                        }
                    }
                }
            }
            Section("Typical meal") {
                NumberField(title: String(localized: "Calories"), value: $goal.mealCal)
                NumberField(title: String(localized: "Protein (g)"), value: $goal.mealProtein)
            }
            Section { Button("Estimate targets from body measurements") { calculator = true } }
        }.navigationTitle("Edit targets")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if store.saveGoals(goal) { dismiss() }
                    }.disabled(!goal.isValid)
                }
            }
            .sheet(isPresented: $calculator) { NavigationStack { TargetCalculator { values in goal.values.merge(values) { _, new in new }; calculator = false } } }
    }
}
struct TargetCalculator: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Environment(HealthSync.self) private var health
    var apply: ([String: Double]) -> Void
    // Remembered, so updating targets later only needs what's changed.
    @AppStorage("calc.female") private var female = false
    @AppStorage("calc.age") private var age = 30.0
    @AppStorage("calc.height") private var height = 175.0
    @AppStorage("calc.weight") private var weight = 75.0
    @AppStorage("calc.activity") private var activity = 1.375
    @AppStorage("calc.adjustment") private var adjustment = 0.0
    @AppStorage("calc.proteinPerKG") private var proteinPerKG = 1.6
    @AppStorage("calc.fatPercent") private var fatPercent = 25.0
    /// Feet, inches and pounds instead of cm and kg. Starts on imperial where the phone's region uses it.
    @AppStorage("calc.imperial") private var imperial = Locale.current.measurementSystem == .us
    @State private var useMeasured = true
    private var points: [WeightTrend.Point] { WeightTrend.points(store.data.weightLog) }
    private var measured: WeightTrend.Maintenance? { WeightTrend.maintenance(logs: store.data.logs, points: points) }
    private static let activityLevels = [1.2, 1.375, 1.55, 1.725, 1.9]
    var bmr: Double { 10 * weight + 6.25 * height - 5 * age + (female ? -161 : 5) }
    var equation: Double { bmr * activity }
    /// Measured from your log and weight trend when there's enough data, otherwise the equation's estimate.
    var maintenance: Double { useMeasured ? measured?.calories ?? equation : equation }
    /// Never below 1,200 Cal, however fast the chosen pace (see `CalorieFloor`).
    var calories: Double { CalorieFloor.target(maintenance: maintenance, adjustment: adjustment) }
    private var floorHolds: Bool { CalorieFloor.holds(maintenance: maintenance, adjustment: adjustment) }
    var protein: Double { weight * proteinPerKG }
    var fat: Double { calories * fatPercent / 100 / 9 }
    var carbs: Double { max(0,(calories - protein * 4 - fat * 9) / 4) }
    // Imperial views of the stored cm and kg; typing into them writes back in metric.
    private var feet: Binding<Double> {
        Binding { Double(BodyUnits.feetInches(cm: height).feet) } set: { height = BodyUnits.cm(feet: $0, inches: BodyUnits.feetInches(cm: height).inches) }
    }
    private var inches: Binding<Double> {
        Binding { BodyUnits.feetInches(cm: height).inches } set: { height = BodyUnits.cm(feet: Double(BodyUnits.feetInches(cm: height).feet), inches: $0) }
    }
    private var pounds: Binding<Double> {
        Binding { BodyUnits.pounds(kg: weight) } set: { weight = BodyUnits.kg(pounds: $0) }
    }
    var valid: Bool { (18...100).contains(age) && (120...230).contains(height) && (35...250).contains(weight) && (0.8...3.3).contains(proteinPerKG) && (15...45).contains(fatPercent) && calories > 0 && protein * 4 + fat * 9 <= calories }
    var body: some View {
        LeanrForm {
            if points.last != nil || measured != nil || health.averageActiveEnergy != nil {
                Section {
                    if let last = points.last {
                        LabeledContent("Trend weight", value: BodyUnits.weightText(kg: last.trend, imperial: imperial))
                        if abs(last.trend - weight) >= 0.1 { Button("Use my trend weight") { weight = last.trend.tenth } }
                    }
                    if let measured {
                        Toggle(isOn: $useMeasured) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Use my measured maintenance")
                                Text("\(measured.calories.rounded().number) Cal/day from \(measured.loggedDays) logged days").font(.roboto(.caption)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let active = health.averageActiveEnergy {
                        LabeledContent("Active energy (Apple Health)", value: String(localized: "\(active.rounded().number) Cal/day"))
                        if !(useMeasured && measured != nil) {
                            Button("Set activity from Apple Health") {
                                // Resting burn plus measured activity, plus about 10% for digesting food.
                                let factor = 1.1 * (bmr + active) / max(bmr, 1)
                                activity = Self.activityLevels.min { abs($0 - factor) < abs($1 - factor) } ?? activity
                            }
                        }
                    }
                } header: { Text("From your data") } footer: {
                    if measured != nil && useMeasured { Text("Measured maintenance replaces the activity-based estimate below. Your goal is still added or subtracted.") }
                }
            }
            Section("Body measurements") {
                Picker("Sex used in equation", selection: $female) { Text("Male").tag(false); Text("Female").tag(true) }
                NumberField(title: String(localized: "Age (18–100)"), value: $age)
                Picker("Units", selection: $imperial) { Text("cm · kg").tag(false); Text("ft · lb").tag(true) }
                if imperial {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Height")
                            Text(BodyUnits.heightText(cm: height, imperial: false)).font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer()
                        TextField("Feet", value: feet, format: decimalFormat(0)).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(maxWidth: 44)
                            .accessibilityLabel("Height, feet")
                        Text("ft").foregroundStyle(.secondary).accessibilityHidden(true)
                        TextField("Inches", value: inches, format: decimalFormat(1)).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 56)
                            .accessibilityLabel("Height, inches")
                        Text("in").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    NumberField(title: String(localized: "Weight (lb)"), value: pounds, note: BodyUnits.weightText(kg: weight, imperial: false))
                } else {
                    NumberField(title: String(localized: "Height (cm)"), value: $height, note: BodyUnits.heightText(cm: height, imperial: true))
                    NumberField(title: String(localized: "Weight (kg)"), value: $weight, note: BodyUnits.weightText(kg: weight, imperial: true))
                }
                Picker("Activity", selection: $activity) {
                    Text("Mostly sitting").tag(1.2); Text("Light · 1–3 days/week").tag(1.375)
                    Text("Moderate · 3–5 days/week").tag(1.55); Text("Hard · 6–7 days/week").tag(1.725); Text("Very hard / physical job").tag(1.9)
                }
                Picker("Goal", selection: $adjustment) {
                    Text("Maintain").tag(0.0)
                    Text(imperial ? "Lose ~0.5 lb/week" : "Lose ~0.25 kg/week").tag(-275.0)
                    Text(imperial ? "Lose ~1 lb/week" : "Lose ~0.5 kg/week").tag(-550.0)
                    Text(imperial ? "Lose ~1.5 lb/week" : "Lose ~0.75 kg/week").tag(-825.0)
                    Text(imperial ? "Lose ~2 lb/week" : "Lose ~1 kg/week").tag(-1100.0)
                    Text(imperial ? "Gain ~0.5 lb/week" : "Gain ~0.25 kg/week").tag(275.0)
                    Text(imperial ? "Gain ~1 lb/week" : "Gain ~0.5 kg/week").tag(550.0)
                    Text(imperial ? "Gain ~1.5 lb/week" : "Gain ~0.75 kg/week").tag(825.0)
                    Text(imperial ? "Gain ~2 lb/week" : "Gain ~1 kg/week").tag(1100.0)
                }
                NumberField(title: String(localized: "Protein (g/kg)"), value: $proteinPerKG)
                NumberField(title: String(localized: "Fat share (%)"), value: $fatPercent)
            }
            Section("Estimate") {
                if valid {
                    LabeledContent(useMeasured && measured != nil ? "Measured maintenance" : "Estimated maintenance", value: String(localized: "\(maintenance.rounded().number) Cals/day"))
                    LabeledContent("Daily calorie target", value: String(localized: "\(calories.number) Cals"))
                    if floorHolds {
                        Text("Held at \(CalorieFloor.value.number) Cals, the lowest Leanrrr sets, so this pace will be slower than it says.")
                            .font(.roboto(.caption)).foregroundStyle(.orange)
                    }
                    LabeledContent("Protein", value: String(localized: "\(protein.number) g", comment: "Grams"))
                    LabeledContent("Carbs", value: String(localized: "\(carbs.number) g", comment: "Grams"))
                    LabeledContent("Fat", value: String(localized: "\(fat.number) g", comment: "Grams"))
                    Button("Use these targets") { apply(["cal":calories.rounded(),"p":protein.rounded(),"c":carbs.rounded(),"f":fat.rounded()]) }
                } else { Text("Enter valid measurements and macro settings.") }
                Text("Mifflin–St Jeor estimate for adults. Actual needs vary; review against your own progress. Talk to a doctor or Accredited Practising Dietitian before making big changes to how you eat, especially if you're pregnant, have a medical condition or have had an eating disorder.").font(.roboto(.caption)).foregroundStyle(.secondary)
            }
        }.navigationTitle("Estimate targets").toolbar { Button("Cancel") { dismiss() } }
            .onAppear { if let last = points.last { weight = last.trend.tenth } }
    }
}

/// The calories just logged, rising off the ring and fading.
private struct GainedFigure: View {
    let amount: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var risen = false

    var body: some View {
        Text("+\(amount.number)").font(.roboto(.headline, weight: .bold)).monospacedDigit().foregroundStyle(.tint)
            .offset(y: risen ? -30 : 6).opacity(risen || reduceMotion ? 0 : 1)
            .allowsHitTesting(false).accessibilityHidden(true)
            .onAppear { withAnimation(.easeOut(duration: 1.1)) { risen = true } }
    }
}

/// One way to add food: an icon over a short word, filling its share of the row.
private struct LogMethodButton: View {
    let title: LocalizedStringKey
    /// What VoiceOver says, which is fuller than the word on the button.
    let label: LocalizedStringKey
    let systemImage: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Grows with the text size so a larger icon doesn't spill out of its button.
    @ScaledMetric(relativeTo: .title2) private var iconSize = 28.0

    var body: some View {
        Button(action: action) {
            Group {
                if typeSize.isAccessibilitySize {
                    // Stacked full-width at the largest sizes: icon beside its label.
                    HStack(spacing: 12) {
                        Image(systemName: systemImage).font(.title2).frame(width: iconSize).foregroundStyle(.tint)
                        Text(title).font(.roboto(.subheadline, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: systemImage).font(.title2).frame(height: iconSize).foregroundStyle(.tint)
                        Text(title).font(.roboto(.subheadline, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .padding(.vertical, 8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            // A neutral fill with an accent symbol and a dark label, so the four don't read as one block of green.
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .foregroundStyle(.primary)
        .accessibilityLabel(label)
    }
}

/// Lays views out two to a row, each the same width, so four buttons make a 2 x 2 grid at larger text sizes.
/// Across a fold on a partly open iPhone Duo, the columns meet its two edges.
private struct TwoColumnLayout: Layout {
    var spacing: CGFloat
    var fold: RowFold? = nil

    private func cells(width: CGFloat) -> [(x: CGFloat, width: CGFloat)] {
        if let fold { return fold.columns(width: width, count: 2, spacing: spacing) }
        let cell = (width - spacing) / 2
        return [(0, cell), (cell + spacing, cell)]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        let cells = cells(width: width)
        let rows = (subviews.count + 1) / 2
        var height = 0.0
        for row in 0..<rows {
            let heights = (0..<2).compactMap { column -> CGFloat? in
                let index = row * 2 + column
                return index < subviews.count ? subviews[index].sizeThatFits(ProposedViewSize(width: cells[column].width, height: nil)).height : nil
            }
            height += (heights.max() ?? 0) + (row > 0 ? spacing : 0)
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cells = cells(width: bounds.width)
        var y = bounds.minY
        for row in 0..<((subviews.count + 1) / 2) {
            let indices = (0..<2).map { row * 2 + $0 }.filter { $0 < subviews.count }
            let rowHeight = indices.enumerated().map { subviews[$1].sizeThatFits(ProposedViewSize(width: cells[$0].width, height: nil)).height }.max() ?? 0
            for (column, index) in indices.enumerated() {
                subviews[index].place(at: CGPoint(x: bounds.minX + cells[column].x, y: y), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: cells[column].width, height: rowHeight))
            }
            y += rowHeight + spacing
        }
    }
}
