import SwiftUI
import WidgetKit

@main
struct LeanrWidgetBundle: WidgetBundle {
    var body: some Widget {
        LeanrCaloriesWidget()
        LeanrTargetsWidget()
        LeanrMacrosWidget()
        LeanrMacroSummaryWidget()
        LeanrStreakWidget()
        LeanrLogAgainWidget()
        LeanrStepsWidget()
        LeanrCaloriesBurntWidget()
        LeanrPlannedWidget()
        LeanrWaterWidget()
        LeanrFastingWidget()
        LeanrFastActivity()
        LeanrScanControl()
        LeanrDayActivity()
    }
}

struct LeanrTargetsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetCalories.premiumKind, provider: TargetsProvider()) { entry in
            TargetsWidgetView(entry: entry)
        }
        .configurationDisplayName("All targets")
        .description("Calories and every nutrient target you track.")
        .supportedFamilies([.systemLarge])
    }
}

struct TargetsProvider: TimelineProvider {
    static var example: CaloriesEntry {
        let date = Date()
        let key = WidgetCalories.dayKey(date)
        var snapshot = WidgetCalories(target: 2200, dailyCalories: [key: 1350])
        snapshot.premiumUnlocked = true
        snapshot.nutrientTargets = [
            WidgetNutrientTarget(id: "p", name: String(localized: "Protein"), unit: String(localized: "g", comment: "Abbreviation for grams"), target: 150, minimum: true),
            WidgetNutrientTarget(id: "c", name: String(localized: "Carbs"), unit: String(localized: "g", comment: "Abbreviation for grams"), target: 250, minimum: false),
            WidgetNutrientTarget(id: "f", name: String(localized: "Fat"), unit: String(localized: "g", comment: "Abbreviation for grams"), target: 70, minimum: false),
            WidgetNutrientTarget(id: "fibre", name: String(localized: "Fibre"), unit: String(localized: "g", comment: "Abbreviation for grams"), target: 30, minimum: true)
        ]
        snapshot.dailyNutrients = [key: ["p": 95, "c": 130, "f": 50, "fibre": 18]]
        return CaloriesEntry(date: date, calories: snapshot)
    }
    func placeholder(in context: Context) -> CaloriesEntry { Self.example }
    func getSnapshot(in context: Context, completion: @escaping (CaloriesEntry) -> Void) {
        completion(context.isPreview ? Self.example : CaloriesEntry(date: Date(), calories: WidgetCalories.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CaloriesEntry>) -> Void) {
        CaloriesProvider().getTimeline(in: context, completion: completion)
    }
}

struct TargetsWidgetView: View {
    let entry: CaloriesEntry
    private var accent: Color { (entry.calories?.accentColour ?? AppAccent.standard.color) }
    private var targets: [WidgetNutrientTarget] { entry.calories?.nutrientTargets ?? [] }
    private var key: String { WidgetCalories.dayKey(entry.date) }
    private var partial: [String] { entry.calories?.dailyPartialNutrients?[key] ?? [] }

    var body: some View {
        Group {
            if let snapshot = entry.calories {
                if snapshot.premiumUnlocked == true {
                    dashboard
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "lock.fill").font(.title).foregroundStyle(accent)
                        Text("All targets").font(.display(.title2))
                        Text("Open Leanrrr to unlock this widget.").font(.roboto(.subheadline)).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 10) {
                    Label("Leanrrr", systemImage: "leaf.fill").font(.roboto(.headline))
                    Text("Open Leanrrr to sync your targets").multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .privacySensitive()
        .widgetURL(URL(string: "leanr://today"))
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Leanrrr", systemImage: "leaf.fill").font(.roboto(.headline)).foregroundStyle(accent)
                Spacer()
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(entry.eatenValue).font(.roboto(size: 30, weight: .bold)).monospacedDigit()
                Text("/ \(entry.targetValue) cals").font(.roboto(.subheadline)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }.lineLimit(1).minimumScaleFactor(0.6)
            ProgressView(value: entry.progress).tint(accent)
                .accessibilityLabel("Calories: \(entry.eatenValue) of \(entry.targetValue)")
            if targets.isEmpty {
                Text("Add nutrient targets in Leanrrr to see them here.").font(.roboto(.subheadline)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                GeometryReader { geometry in
                    let rows = (targets.count + 1) / 2
                    let spacing: CGFloat = targets.count > 8 ? 4 : 10
                    let height = max(22, (geometry.size.height - CGFloat(max(0, rows - 1)) * spacing) / CGFloat(rows))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: spacing) {
                        ForEach(targets) { target in
                            nutrientRow(target, compact: targets.count > 8)
                                .frame(height: height)
                        }
                    }
                }
            }
            Text(partial.isEmpty ? "Today · Your active targets" : "+ Partial totals: some food data is missing")
                .font(.roboto(size: 9)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func nutrientRow(_ target: WidgetNutrientTarget, compact: Bool) -> some View {
        let value = entry.calories?.dailyNutrients?[key]?[target.id] ?? 0
        let incomplete = partial.contains(target.id)
        // Green once the protein goal is met, orange once carbs or fat go past their target.
        let status = TargetStatus.of(target.id, value: value, target: target.target)
        return VStack(alignment: .leading, spacing: compact ? 1 : 4) {
            if compact {
                HStack(spacing: 3) {
                    Text(target.name).font(.roboto(size: 9, weight: .semibold)).foregroundStyle(status.colour ?? Color.primary)
                    Spacer(minLength: 0)
                    Text("\(number(value))\(incomplete ? "+" : "")/\(number(target.target)) \(target.unit)")
                        .font(.roboto(size: 8, weight: status == .none ? .regular : .bold)).monospacedDigit()
                        .foregroundStyle(status.colour ?? Color.secondary)
                }.lineLimit(1).minimumScaleFactor(0.6)
            } else {
            Text(target.name).font(.roboto(size: compact ? 10 : 12, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(status.colour ?? Color.primary)
            Text("\(number(value))\(incomplete ? "+" : "") / \(target.minimum ? "≥" : "≤")\(number(target.target)) \(target.unit)")
                .font(.roboto(size: compact ? 9 : 11, weight: status == .none ? .regular : .bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(status.colour ?? Color.secondary)
            }
            ProgressView(value: min(1, max(0, value / target.target)))
                .tint(["p", "c", "f"].contains(target.id) ? MacroColours.colour(target.id, choices: entry.calories?.macroColours ?? [:]) : accent)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nutrientSpoken(target, value: value, incomplete: incomplete) + status.spoken)
    }

    private func nutrientSpoken(_ target: WidgetNutrientTarget, value: Double, incomplete: Bool) -> String {
        let reading = incomplete ? String(localized: "\(target.name): \(number(value)) \(target.unit), partial total.")
            : String(localized: "\(target.name): \(number(value)) \(target.unit).")
        let goal = target.minimum ? String(localized: "Target at least \(number(target.target)) \(target.unit).")
            : String(localized: "Target at most \(number(target.target)) \(target.unit).")
        return reading + " " + goal
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
    }
}
