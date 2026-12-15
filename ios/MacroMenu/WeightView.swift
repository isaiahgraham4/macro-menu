import SwiftUI
import Charts

struct WeightView: View {
    @Environment(AppStore.self) private var store
    @Environment(HealthSync.self) private var health
    @State private var kg = 0.0
    @State private var date = Date()
    @State private var estimating = false
    @State private var goalKG: Double?
    @State private var sharingProgress = false
    @State private var pace = 0.5
    private var points: [WeightTrend.Point] { WeightTrend.points(store.data.weightLog) }
    /// The last five weigh-ins, oldest first.
    private var shown: [WeightTrend.Point] { Array(points.suffix(5)) }
    private var weekly: Double? { WeightTrend.weeklyChange(points) }
    private var maintenance: WeightTrend.Maintenance? { WeightTrend.maintenance(logs: store.data.logs, points: points) }
    /// Kilograms of a weigh-in at the chosen time that would be water logged in the hours before.
    private var recentWater: Double { WaterWeight.kilograms(at: date, in: store.data) }

    var body: some View {
        LeanrList {
            Section {
                if let last = points.last {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Trend").font(.roboto(.caption)).foregroundStyle(.secondary)
                            Text("\(last.trend.number) kg").font(.roboto(.title, weight: .bold)).monospacedDigit().rolling(last.trend)
                        }
                        Spacer()
                        if let weekly {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Per week").font(.roboto(.caption)).foregroundStyle(.secondary)
                                Text("\(signed(weekly)) kg").font(.roboto(.title3, weight: .semibold)).monospacedDigit().rolling(weekly)
                            }
                        }
                    }
                    LabeledContent("Last weigh-in") {
                        Text("\(last.kg.kgText) kg · \(dayText(last.date))").monospacedDigit()
                    }
                    WeighInChart(points: shown).frame(height: 200)
                } else {
                    ContentUnavailableView("No weigh-ins yet", systemImage: "scalemass",
                                           description: Text("Log your weight below. A few weigh-ins a week is enough to see your trend."))
                }
            } footer: {
                if let last = points.last {
                    Text(String(localized: "Your last five weigh-ins, joined in order. The trend figure above smooths out day-to-day swings from water and food.")
                         + (WeightTrend.gapText(last).map { " " + $0 } ?? ""))
                }
            }

            goalSection

            Section {
                NumberField(title: String(localized: "Weight (kg)"), value: $kg, places: 2)
                DatePicker("Date", selection: $date, in: WeightEntry.earliest...Date())
                if recentWater > 0 {
                    LabeledContent("Recent water", value: String(localized: "about \(recentWater.number) kg"))
                    if (20...400).contains(kg) {
                        LabeledContent("Without it") { Text("\((kg - recentWater).kgText) kg").monospacedDigit() }
                    }
                }
                Button("Save weight") { save() }.disabled(!(20...400).contains(kg))
            } header: { Text("Log weight") } footer: {
                if recentWater > 0 {
                    Text(WaterWeight.explanation(kg: recentWater, at: date, sips: store.data.waterSips ?? []))
                }
            }

            if let maintenance {
                Section {
                    LabeledContent("Measured maintenance", value: String(localized: "\(maintenance.calories.rounded().number) Cal/day"))
                    Button("Update my targets from this") { estimating = true }
                } header: { Text("What your data says") } footer: {
                    Text("From \(maintenance.loggedDays) logged days and your weight trend over the last 4 weeks. It's most accurate when you log everything you eat.")
                }
            } else if points.count >= 2 {
                Section {
                    Text("Log your food on most days and weigh in over two weeks, and Leanrrr will estimate the calories that hold your weight steady.")
                        .font(.roboto(.subheadline)).foregroundStyle(.secondary)
                }
            }

            Section {
                if health.enabled {
                    Label("Weights from Apple Health are included, and weights you log here are saved to Health.", systemImage: "heart.fill")
                        .font(.roboto(.subheadline)).foregroundStyle(.secondary)
                } else if health.isAvailable {
                    Button { Task { _ = await health.connect() } } label: { Label("Connect Apple Health", systemImage: "heart") }
                }
            }

            if !store.data.weightLog.isEmpty {
                Section("History") {
                    ForEach(store.data.weightLog.sorted { $0.date > $1.date }) { entry in
                        HStack {
                            Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                            if entry.healthID != nil { Image(systemName: "heart.fill").font(.caption).foregroundStyle(.pink).accessibilityLabel("From Apple Health") }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("\(entry.kg.kgText) kg").monospacedDigit()
                                if let water = entry.waterKG {
                                    Text("\(entry.adjustedKG.kgText) kg less \(water.number) kg water")
                                        .font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                store.change(undo: String(localized: "Deleted \(entry.kg.kgText) kg weigh-in")) { $0.weights?.removeAll { $0.id == entry.id } }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Weight")
        .onAppear { if goalKG == nil, let goal = store.data.weightGoal { goalKG = goal.kg } }
        .onAppear { if kg == 0 { kg = (store.data.weightLog.max { $0.date < $1.date }?.kg ?? 0).hundredth } }
        .sheet(isPresented: $sharingProgress) {
            if let moment = store.data.weighInMoment { NavigationStack { MomentSharePreview(moment: moment) } }
        }
        .task { await health.refresh() }
        .sheet(isPresented: $estimating) {
            NavigationStack {
                TargetCalculator { values in
                    if store.applyEstimatedTargets(values) { estimating = false; store.notice = String(localized: "Targets updated") }
                }
            }
        }
    }

    // MARK: Goal

    private var goalStatus: WeightTrend.GoalStatus? {
        store.data.weightGoal.flatMap { WeightTrend.goalStatus($0, points: points) }
    }

    private func dateText(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).year()) }

    /// "today", "yesterday" or "14 Oct".
    private func dayText(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return String(localized: "today") }
        if Calendar.current.isDateInYesterday(date) { return String(localized: "yesterday") }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    private func weeksText(until date: Date) -> String {
        let days = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: date)).day ?? 0)
        if days < 14 { return String(localized: "\(days) days") }
        if days < 70 { return String(localized: "\(Int((Double(days) / 7).rounded())) weeks") }
        return String(localized: "\(Int((Double(days) / 30.4).rounded())) months")
    }

    @ViewBuilder private var goalSection: some View {
        let goal = store.data.weightGoal
        Section {
            OptionalNumberField(title: String(localized: "Goal weight (kg)"), value: $goalKG, places: 1)
            if let entered = goalKG, (20...400).contains(entered), entered.hundredth != goal?.kg {
                Button(goal == nil ? "Set goal" : "Update goal") { setGoal() }
            }
            if let goal, let status = goalStatus {
                LabeledContent("Trend weight", value: String(localized: "\(status.current.number) kg"))
                switch status.direction {
                case .reached:
                    Label("You're at your goal weight", systemImage: "checkmark.seal.fill").foregroundStyle(.tint)
                case .lose, .gain:
                    LabeledContent("To go", value: status.direction == .lose ? String(localized: "\(status.remaining.number) kg to lose") : String(localized: "\(status.remaining.number) kg to gain"))
                    ProgressView(value: status.progress) {
                        Text("\((status.progress * 100).roundedInt)% of the way from \(goal.startKg.number) kg").font(.roboto(.caption))
                    }.tint(.accentColor)
                }
                projection(status)
                if store.data.weighInMoment != nil {
                    Button { sharingProgress = true } label: { Label("Share your progress", systemImage: "square.and.arrow.up") }
                }
            } else if goal != nil {
                Text("Log a weigh-in to see how far off you are.").foregroundStyle(.secondary)
            }
            if goal != nil {
                Button("Remove goal", role: .destructive) {
                    if store.change(undo: String(localized: "Removed weight goal"), { $0.weightGoal = nil }) { goalKG = nil }
                }
            }
        } header: { Text("Goal") } footer: {
            Text(goal == nil
                 ? "Set a goal weight to see how far off you are and when you could get there at your current pace."
                 : "Projections use your trend, not a single weigh-in, so they settle as you log more. They're an estimate, not a promise.")
        }
    }

    @ViewBuilder private func projection(_ status: WeightTrend.GoalStatus) -> some View {
        if status.direction != .reached {
            switch status.pace {
            case .towards:
                if let projected = status.projected, let weekly = status.weeklyChange {
                    LabeledContent("At your pace", value: dateText(projected))
                    Text("About \(weeksText(until: projected)) away, at \(signed(weekly)) kg a week.")
                        .font(.roboto(.caption)).foregroundStyle(.secondary)
                }
            case .away:
                Text("Your trend is moving the other way (\(signed(status.weeklyChange ?? 0)) kg a week), so there's no date yet.")
                    .font(.roboto(.caption)).foregroundStyle(.secondary)
            case .flat:
                Text("Your trend is steady, so there's no date at this pace.").font(.roboto(.caption)).foregroundStyle(.secondary)
            case .tooFar:
                Text("At this pace it's more than five years away.").font(.roboto(.caption)).foregroundStyle(.secondary)
            case .unknown:
                Text("A week or more of weigh-ins shows your pace and a date.").font(.roboto(.caption)).foregroundStyle(.secondary)
            }
            // What a chosen pace would mean, whatever the trend is doing now.
            Picker("If you aim for", selection: $pace) {
                ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { Text("\($0.kgText) kg/wk").tag($0) }
            }.pickerStyle(.segmented)
            if let date = WeightTrend.date(toCover: status.remaining, kgPerWeek: pace) {
                let calories = WeightTrend.dailyCalorieDifference(kgPerWeek: pace).rounded()
                LabeledContent("At \(pace.kgText) kg a week", value: dateText(date))
                Text(status.direction == .lose ? "About \(weeksText(until: date)), \(calories.number) Cal a day below what holds your weight. Slower is easier to keep up."
                     : "About \(weeksText(until: date)), \(calories.number) Cal a day above what holds your weight. Slower is easier to keep up.")
                    .font(.roboto(.caption)).foregroundStyle(.secondary)
            }
        }
    }

    private func setGoal() {
        guard let entered = goalKG, (20...400).contains(entered) else { return }
        let target = entered.hundredth
        let start = (points.last?.trend ?? store.data.weightLog.max { $0.date < $1.date }?.kg ?? target).hundredth
        let goal = WeightGoal(kg: target, startKg: (20...400).contains(start) ? start : target, set: Date())
        if store.change(undo: String(localized: "Set goal weight to \(goal.kg.kgText) kg"), { $0.weightGoal = goal }) { goalKG = goal.kg }
    }

    private func signed(_ value: Double) -> String { (value > 0 ? "+" : value < 0 ? "−" : "") + abs(value).number }
    private func save() {
        let entry = WeightEntry(date: date, kg: kg.hundredth)
        if store.logWeight(entry) { date = Date() }
    }
}

/// The last few weigh-ins as dots joined in order, each spaced evenly and labelled with its weight and day.
struct WeighInChart: View {
    var points: [WeightTrend.Point]

    var body: some View {
        Chart {
            ForEach(points, id: \.date) { point in
                LineMark(x: .value("Day", Self.label(point.date)), y: .value("Weight", point.kg))
                    .foregroundStyle(.tint).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.linear)
                PointMark(x: .value("Day", Self.label(point.date)), y: .value("Weight", point.kg))
                    .foregroundStyle(.tint).symbolSize(60)
                    .annotation(position: .top, spacing: 4) {
                        Text(point.kg.kgText).font(.roboto(.caption2)).foregroundStyle(.secondary).monospacedDigit()
                    }
            }
        }
        .chartYScale(domain: domain)
        .accessibilityLabel(points.last.map { String(localized: "Last \(points.count) weigh-ins, most recent \($0.kg.kgText) kg") } ?? String(localized: "Last \(points.count) weigh-ins"))
    }

    private var domain: ClosedRange<Double> {
        let values = points.map(\.kg)
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        return (low - 1).rounded(.down)...(high + 1).rounded(.up)
    }
    private static func label(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }
}
