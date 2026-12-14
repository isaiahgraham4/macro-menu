import SwiftUI
import Charts

/// Progress: weight, measurements and photos, and a breakdown of the last week, month or three months of logging.
struct ProgressTabView: View {
    @Environment(AppStore.self) private var store
    @Environment(HealthSync.self) private var health
    @AppStorage("progress.range") private var range = 30
    @AppStorage(ProgressPage.storageKey) private var pageRaw = ProgressPage.overview.rawValue
    @AppStorage(MacroColours.proteinKey) private var proteinColour = "blue"
    @AppStorage(MacroColours.carbsKey) private var carbsColour = "orange"
    @AppStorage(MacroColours.fatKey) private var fatColour = "red"
    @AppStorage(ProgressPart.orderKey) private var orderText = ""
    @AppStorage(ProgressPart.hiddenKey) private var hiddenText = ""
    @State private var arranging = false
    @State private var yearReview: YearReview?
    @State private var shelfOpen = false

    /// The year whose review is open now, when enough of it was logged.
    private var reviewYear: Int? {
        var year = YearReview.showing(on: Date())
        #if DEBUG
        // `-demoYear` opens this year's review early, to try it outside December and January.
        if CommandLine.arguments.contains("-demoYear") { year = Calendar.current.component(.year, from: Date()) }
        #endif
        return year
    }

    private var breakdown: ProgressBreakdown {
        ProgressBreakdown.make(store.data, goals: store.goals, days: ProgressBreakdown.ranges.contains(range) ? range : 30)
    }
    private var trend: [WeightTrend.Point] { WeightTrend.points(store.data.weightLog) }
    private var page: ProgressPage { ProgressPage(rawValue: pageRaw) ?? .overview }

    var body: some View {
        let breakdown = breakdown
        LeanrList {
            Section {
                FoldRow { fold in
                    Picker("Show", selection: $pageRaw) {
                        ForEach(ProgressPage.allCases) { Text($0.title).tag($0.rawValue) }
                    }.pickerStyle(.segmented).middleLabelClear(of: fold)
                }
                // The range changes the graphs, so Overview (check-in, insights and this week) leaves it out.
                if page != .overview {
                    FoldRow { fold in
                        Picker("Range", selection: $range) {
                            Text("7 days").tag(7); Text("30 days").tag(30); Text("90 days").tag(90)
                        }.pickerStyle(.segmented).middleLabelClear(of: fold)
                    }
                }
            }
            ForEach(ProgressPart.shown(order: orderText, hidden: hiddenText).filter { $0.page == page }) { part in
                section(part, breakdown)
            }
        }
        .navigationTitle("Progress")
        .toolbar {
            Button { arranging = true } label: { Label("Arrange sections", systemImage: "arrow.up.arrow.down") }
        }
        .sheet(isPresented: $arranging) { NavigationStack { ProgressArrangeView(orderText: $orderText, hiddenText: $hiddenText) } }
        .sheet(item: $yearReview) { review in NavigationStack { YearReviewView(review: review) } }
        .navigationDestination(isPresented: $shelfOpen) { AchievementsView() }
        #if DEBUG
        // `-demoAchievements` opens the achievements shelf at launch, to check it without tapping through.
        .task { if CommandLine.arguments.contains("-demoAchievements") { shelfOpen = true } }
        #endif
    }

    @ViewBuilder private func section(_ part: ProgressPart, _ breakdown: ProgressBreakdown) -> some View {
        let logged = breakdown.loggedDays > 0
        switch part {
        case .checkIn: Section { CheckInRow() }
        case .insights: insightsSection(breakdown.days)
        case .weight: weightSection(breakdown)
        case .steps: StepsProgressSection(days: Dictionary(uniqueKeysWithValues: breakdown.points.map { ($0.key, $0.date) }))
        case .activeEnergy: ActiveEnergyProgressSection(days: Dictionary(uniqueKeysWithValues: breakdown.points.map { ($0.key, $0.date) }))
        case .body: BodySection()
        case .week: weekSection
        case .achievements: achievementsSection
        case .calories:
            if logged {
                caloriesSection(breakdown)
            } else {
                Section {
                    ContentUnavailableView("Nothing logged in the last \(breakdown.days) days", systemImage: "chart.bar",
                                           description: Text("Log a few days and your averages, macro split and biggest contributors fill in here."))
                }
            }
        case .averages: if logged { averagesSection(breakdown) }
        case .macros: if logged, let share = breakdown.share { macroSection(share, complete: breakdown.shareComplete) }
        case .meals: if logged && !breakdown.mealTimes.isEmpty { mealTimeSection(breakdown) }
        case .contributors: if logged && !breakdown.topFoods.isEmpty { contributorsSection(breakdown) }
        }
    }

    // MARK: Insights

    @ViewBuilder private func insightsSection(_ days: Int) -> some View {
        let insights = Insights.make(store.data, goals: store.goals, days: days)
        if !insights.isEmpty {
            Section {
                ForEach(insights) { insight in
                    Label { Text(insight.text) } icon: { Image(systemName: insight.systemImage).foregroundStyle(.tint) }
                }
            } header: { Text("Insights · last \(days) days") }
        }
    }

    // MARK: Your week

    /// This week at a glance, whatever range is chosen. The full review has earlier weeks and a card to share.
    @ViewBuilder private var achievementsSection: some View {
        let shelf = store.data.achievements(chainNames: store.restaurantChainNames), earned = shelf.filter(\.earned).count
        Section {
            NavigationLink { AchievementsView() } label: {
                HStack(spacing: 14) {
                    Image(systemName: "rosette").font(.title2).foregroundStyle(.tint).frame(width: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(earned) achievements").font(.roboto(.headline))
                        if let next = shelf.first(where: { !$0.earned }) {
                            Text("Next: \(next.moment.copy.title)").font(.roboto(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let year = reviewYear {
                Button {
                    yearReview = YearReview.make(store.data, year: year, restaurants: Set(store.catalog.chains.map(\.id)))
                } label: { Label("Your \(String(year)) in Leanrrr", systemImage: "sparkles") }
            }
        }
    }

    @ViewBuilder private var weekSection: some View {
        let review = WeeklyReview.make(store.data, goals: store.goals)
        Section {
            if review.loggedDays == 0 {
                Text("Nothing logged this week yet.").foregroundStyle(.secondary)
            } else {
                LabeledContent("Days logged", value: String(localized: "\(review.loggedDays) of 7"))
                if let calories = review.averageCalories {
                    LabeledContent("Average calories", value: review.calorieTarget.map { String(localized: "\(calories.rounded().number) · target \($0.rounded().number)") } ?? calories.rounded().number)
                }
                if let protein = review.averageProtein {
                    LabeledContent("Average protein", value: review.proteinTarget.map { String(localized: "\(protein.rounded().number) g · target \($0.rounded().number)") } ?? String(localized: "\(protein.rounded().number) g"))
                }
                if review.proteinTarget != nil {
                    LabeledContent("Protein target hit", value: String(localized: "\(review.proteinDays) days"))
                }
                if review.calorieTarget != nil {
                    LabeledContent("On or under calories", value: String(localized: "\(review.calorieDays) days"))
                }
                if let change = review.weightChange {
                    LabeledContent("Weight trend", value: String(localized: "\(WeeklyReview.signed(change)) kg"))
                }
                ForEach(review.nudges, id: \.self) { Text($0).font(.roboto(.subheadline)).foregroundStyle(.secondary) }
                if !review.topMeals.isEmpty {
                    LabeledContent("Most logged", value: review.topMeals.map(\.name).joined(separator: ", "))
                }
            }
            NavigationLink { WeeklyReviewView() } label: { Label("Full review and sharing", systemImage: "chart.bar.xaxis") }
        } header: {
            Text("Your week · \(WeeklyReviewCard.range(review))")
        }
    }

    // MARK: Weight

    @ViewBuilder private func weightSection(_ breakdown: ProgressBreakdown) -> some View {
        let shown = Array(trend.suffix(5))
        Section {
            NavigationLink { WeightView() } label: {
                HStack(spacing: 14) {
                    Image(systemName: "scalemass.fill").font(.title2).foregroundStyle(.tint).frame(width: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        if let last = trend.last {
                            Text("\(last.trend.number) kg trend").font(.roboto(.headline)).monospacedDigit()
                            if abs(last.trend - last.kg) >= 0.1 {
                                Text("Last weigh-in \(last.kg.kgText) kg").font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                            }
                            if let change = breakdown.weightChange {
                                Text("\(WeeklyReview.signed(change)) kg over \(breakdown.days) days")
                                    .font(.roboto(.caption)).foregroundStyle(.secondary)
                            } else if let weekly = WeightTrend.weeklyChange(trend) {
                                Text("Trend \(WeeklyReview.signed(weekly)) kg a week").font(.roboto(.caption)).foregroundStyle(.secondary)
                            }
                            if let goal = store.data.weightGoal, let status = WeightTrend.goalStatus(goal, points: trend) {
                                Text(status.direction == .reached ? "At your goal of \(goal.kg.kgText) kg"
                                     : "Goal \(goal.kg.kgText) kg · \(status.remaining.number) kg to go")
                                    .font(.roboto(.caption)).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Log your weight").font(.roboto(.headline))
                            Text("See your trend, set a goal and a projected date").font(.roboto(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let active = health.activeEnergyToday {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(active.rounded().number) Cal").font(.roboto(.headline)).monospacedDigit()
                            Text("active today").font(.roboto(.caption)).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }.padding(.vertical, 4)
            }
            if shown.count >= 2 {
                WeighInChart(points: shown).frame(height: 150)
            }
        } header: { Text("Weight") }
    }

    // MARK: Breakdown

    private func caloriesSection(_ breakdown: ProgressBreakdown) -> some View {
        Section {
            Chart {
                ForEach(breakdown.points) { point in
                    if let calories = point.calories {
                        BarMark(x: .value("Day", point.date, unit: .day), y: .value("Cal", calories))
                            .foregroundStyle((point.calorieTarget.map { calories > $0 } ?? false) ? AnyShapeStyle(.orange) : AnyShapeStyle(.tint))
                    }
                }
                if let target = breakdown.calorieTarget {
                    RuleMark(y: .value("Target", target)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .frame(height: 170)
            .accessibilityLabel("Calories per day over \(breakdown.days) days")
        } header: { Text("Calories per day") } footer: {
            Text(breakdown.calorieTarget == nil ? "Days you didn't log are left empty."
                 : "The dashed line is your target. Bars over it are orange, and days you didn't log are left empty.")
        }
    }

    private func averagesSection(_ breakdown: ProgressBreakdown) -> some View {
        Section {
            LabeledContent("Days logged", value: String(localized: "\(breakdown.loggedDays) of \(breakdown.days)"))
            if let calories = breakdown.averageCalories {
                LabeledContent("Calories", value: breakdown.calorieTarget.map { String(localized: "\(calories.rounded().number) · target \($0.rounded().number)") } ?? calories.rounded().number)
                if breakdown.calorieTarget != nil {
                    LabeledContent("Days on or under target", value: String(localized: "\(breakdown.calorieDays) of \(breakdown.loggedDays)"))
                }
            }
            if let protein = breakdown.averageProtein {
                LabeledContent("Protein", value: breakdown.proteinTarget.map { String(localized: "\(protein.rounded().number) g · target \($0.rounded().number)") } ?? String(localized: "\(protein.rounded().number) g"))
                if breakdown.proteinTarget != nil {
                    LabeledContent("Days on or over target", value: String(localized: "\(breakdown.proteinDays) of \(breakdown.loggedDays)"))
                }
            }
            average("Carbs", breakdown.carbs, unit: String(localized: "g", comment: "Abbreviation for grams"))
            average("Fat", breakdown.fat, unit: String(localized: "g", comment: "Abbreviation for grams"))
            average("Fibre", breakdown.fibre, unit: String(localized: "g", comment: "Abbreviation for grams"))
            average("Sodium", breakdown.sodium, unit: String(localized: "mg", comment: "Abbreviation for milligrams"))
            if let water = breakdown.water.value {
                LabeledContent("Water", value: String(localized: "\(Water.text(water)) · \(breakdown.water.countedDays) days logged"))
            }
        } header: { Text("Daily averages") } footer: {
            Text("Averages count only the days you logged. Carbs, fat, fibre and sodium count only days where every food you logged lists them.")
        }
    }

    @ViewBuilder private func average(_ title: LocalizedStringKey, _ value: ProgressBreakdown.Average, unit: String) -> some View {
        if let average = value.value {
            LabeledContent(title, value: String(localized: "\(average.rounded().number) \(unit) · \(value.countedDays) days counted"))
        }
    }

    private func macroSection(_ share: ProgressBreakdown.MacroShare, complete: Bool) -> some View {
        let choices = Premium.macroChoices(proteinColour, carbsColour, fatColour)
        let parts: [(name: String, key: String, value: Double)] = [(String(localized: "Protein"), "p", share.protein), (String(localized: "Carbs"), "c", share.carbs), (String(localized: "Fat"), "f", share.fat)]
        return Section {
            Chart(parts, id: \.key) { part in
                BarMark(x: .value("Share", part.value)).foregroundStyle(MacroColours.colour(part.key, choices: choices))
            }
            .chartXScale(domain: 0...1).chartXAxis(.hidden).chartLegend(.hidden).frame(height: 28)
            .accessibilityHidden(true)
            ForEach(parts, id: \.key) { part in
                HStack {
                    Circle().fill(MacroColours.colour(part.key, choices: choices)).frame(width: 10, height: 10)
                    Text(part.name)
                    Spacer()
                    Text("\(Int((part.value * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                }.accessibilityElement(children: .combine)
            }
        } header: { Text("Where the calories come from") } footer: {
            Text(complete ? "Protein and carbs count 4 Cal a gram and fat 9. Alcohol isn't a macro, so it isn't in the split."
                 : "Some foods you logged list no carbs or fat, so these shares are approximate.")
        }
    }

    private func mealTimeSection(_ breakdown: ProgressBreakdown) -> some View {
        let biggest = breakdown.mealTimes.map(\.averageCalories).max() ?? 1
        return Section {
            ForEach(breakdown.mealTimes) { meal in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(meal.title)
                        Spacer()
                        Text("\(meal.averageCalories.rounded().number) Cal a day").monospacedDigit().foregroundStyle(.secondary)
                    }
                    ProgressView(value: meal.averageCalories, total: max(biggest, 1)).tint(.accentColor)
                }
                .accessibilityElement(children: .combine)
            }
        } header: { Text("By meal") } footer: {
            Text("Average calories at each meal on the days you logged.")
        }
    }

    private func contributorsSection(_ breakdown: ProgressBreakdown) -> some View {
        Section {
            ForEach(breakdown.topFoods) { food in
                VStack(alignment: .leading, spacing: 3) {
                    Text(food.name).font(.roboto(.headline))
                    Text(food.servings == 1 ? "\(food.servings.number) serving · \(food.calories.rounded().number) Cal · \(food.protein.rounded().number) g protein"
                         : "\(food.servings.number) servings · \(food.calories.rounded().number) Cal · \(food.protein.rounded().number) g protein")
                        .font(.roboto(.caption)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        } header: { Text("Biggest contributors") } footer: {
            Text("The foods that added the most calories over these \(breakdown.days) days.")
        }
    }
}

/// Progress is split into three pages so each one fits on a screen or two, instead of one long scroll.
enum ProgressPage: String, CaseIterable, Identifiable {
    case overview, body, eating
    var id: Self { self }
    static let storageKey = "progress.page"
    var title: String {
        switch self {
        case .overview: String(localized: "Overview")
        case .body: String(localized: "Body")
        case .eating: String(localized: "Eating")
        }
    }
}

/// The sections of the Progress tab, in the order and with the ones hidden that you chose.
enum ProgressPart: String, CaseIterable, Identifiable {
    case checkIn, insights, weight, steps, activeEnergy, body, week, achievements, calories, averages, macros, meals, contributors
    var id: Self { self }
    static let orderKey = "progress.order"
    static let hiddenKey = "progress.hidden"

    var title: String {
        switch self {
        case .checkIn: String(localized: "Weekly check-in")
        case .insights: String(localized: "Insights")
        case .weight: String(localized: "Weight")
        case .steps: String(localized: "Steps")
        case .activeEnergy: String(localized: "Calories burnt")
        case .body: String(localized: "Measurements and photos")
        case .week: String(localized: "Your week")
        case .achievements: String(localized: "Achievements")
        case .calories: String(localized: "Calories per day")
        case .averages: String(localized: "Daily averages")
        case .macros: String(localized: "Where the calories come from")
        case .meals: String(localized: "By meal")
        case .contributors: String(localized: "Biggest contributors")
        }
    }
    /// The page the section sits on.
    var page: ProgressPage {
        switch self {
        case .checkIn, .insights, .week, .achievements: .overview
        case .weight, .body, .steps, .activeEnergy: .body
        case .calories, .averages, .macros, .meals, .contributors: .eating
        }
    }
    var systemImage: String {
        switch self {
        case .checkIn: "arrow.triangle.2.circlepath"
        case .insights: "lightbulb"
        case .weight: "scalemass"
        case .steps: "figure.walk"
        case .activeEnergy: "flame"
        case .body: "ruler"
        case .week: "calendar"
        case .achievements: "rosette"
        case .calories: "chart.bar"
        case .averages: "equal.circle"
        case .macros: "chart.pie"
        case .meals: "fork.knife"
        case .contributors: "list.number"
        }
    }

    /// The saved order, with any section added since put at the end. Stored as names separated by commas.
    static func order(_ text: String) -> [ProgressPart] {
        var parts: [ProgressPart] = []
        for name in text.split(separator: ",") { if let part = ProgressPart(rawValue: String(name)), !parts.contains(part) { parts.append(part) } }
        return parts + allCases.filter { !parts.contains($0) }
    }
    static func hidden(_ text: String) -> Set<ProgressPart> { Set(text.split(separator: ",").compactMap { ProgressPart(rawValue: String($0)) }) }
    static func shown(order: String, hidden: String) -> [ProgressPart] {
        let hiddenParts = self.hidden(hidden)
        return self.order(order).filter { !hiddenParts.contains($0) }
    }
    static func text(_ parts: some Sequence<ProgressPart>) -> String { parts.map(\.rawValue).joined(separator: ",") }
}

/// Drag the Progress sections into the order you want, and hide the ones you don't use.
struct ProgressArrangeView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var orderText: String
    @Binding var hiddenText: String

    var body: some View {
        let order = ProgressPart.order(orderText), hidden = ProgressPart.hidden(hiddenText)
        List {
            Section {
                ForEach(order) { part in
                    HStack(spacing: 12) {
                        Image(systemName: part.systemImage).foregroundStyle(hidden.contains(part) ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint)).frame(width: 28)
                        Text(part.title).foregroundStyle(hidden.contains(part) ? .secondary : .primary)
                        Spacer()
                        Button {
                            var updated = hidden
                            if updated.contains(part) { updated.remove(part) } else { updated.insert(part) }
                            hiddenText = ProgressPart.text(ProgressPart.allCases.filter(updated.contains))
                        } label: {
                            Image(systemName: hidden.contains(part) ? "eye.slash" : "eye").frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(hidden.contains(part) ? "Show \(part.title)" : "Hide \(part.title)")
                    }
                }
                .onMove { from, to in
                    var parts = order; parts.move(fromOffsets: from, toOffset: to)
                    orderText = ProgressPart.text(parts)
                }
            } footer: { Text("Drag to reorder. Tap the eye to hide a section or bring it back.") }
            Section {
                Button("Reset to the usual order") { orderText = ""; hiddenText = "" }.disabled(orderText.isEmpty && hiddenText.isEmpty)
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Arrange Progress").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}
