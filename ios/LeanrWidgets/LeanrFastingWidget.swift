import SwiftUI
import WidgetKit
import AppIntents

/// The fast timer on the Home Screen and Lock Screen: how long the fast has gone, progress to its goal and a button that
/// starts or ends it. The tracker is for adults only, so under-18s see a note and no button.
struct LeanrFastingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetCalories.fastingKind, provider: FastingProvider()) { entry in
            FastingWidgetView(entry: entry)
        }
        .configurationDisplayName("Fasting")
        .description("Your fast's timer and goal. Tap to start or end a fast.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct FastingProvider: TimelineProvider {
    func placeholder(in context: Context) -> CaloriesEntry { Self.example }
    func getSnapshot(in context: Context, completion: @escaping (CaloriesEntry) -> Void) {
        completion(context.isPreview ? Self.example : CaloriesEntry(date: Date(), calories: WidgetCalories.read()))
    }
    /// Now, then each time what it shows changes by itself: the goal reached, or between fasts, the planned start passing.
    /// The timer and progress bar tick on their own in between.
    func getTimeline(in context: Context, completion: @escaping (Timeline<CaloriesEntry>) -> Void) {
        let now = Date(), snapshot = WidgetCalories.read()
        let changes = snapshot?.fastChanges(after: now) ?? []
        let entries = ([now] + changes).map { CaloriesEntry(date: $0, calories: snapshot) }
        completion(Timeline(entries: entries, policy: .after(changes.last ?? now.addingTimeInterval(6 * 3600))))
    }
    static var example: CaloriesEntry {
        let now = Date()
        var snapshot = WidgetCalories(target: 2200, dailyCalories: [:])
        snapshot.fastStart = now.addingTimeInterval(-(11 * 3600 + 25 * 60))
        snapshot.fastGoalHours = 16
        snapshot.fastGoal = 16
        return CaloriesEntry(date: now, calories: snapshot)
    }
}

struct FastingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CaloriesEntry

    /// Kept apart from the accent, as in Settings → Fasting.
    private let tint = Color.indigo
    private var accent: Color { entry.calories?.accentColour ?? AppAccent.standard.color }
    private var snapshot: WidgetCalories? { entry.calories }
    private var allowed: Bool { snapshot?.fastingAllowed != false }
    private var start: Date? { snapshot?.fastStart }
    private var goalTime: Date? { snapshot?.fastGoalTime }
    private var reached: Bool { goalTime.map { entry.date >= $0 } ?? false }
    private var due: Date? { snapshot?.fastDue(at: entry.date) }
    private var plan: String { snapshot?.fastPlanName ?? "16:8" }
    private var plannedFrom: String {
        (snapshot ?? WidgetCalories(target: nil, dailyCalories: [:])).plannedFastStart(on: entry.date)
            .formatted(date: .omitted, time: .shortened)
    }
    private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    var body: some View {
        Group {
            if snapshot == nil {
                message("Open Leanrrr to sync")
            } else if !allowed {
                message("The fasting tracker is for adults (18 and over).")
            } else {
                switch family {
                case .accessoryInline: inline
                case .accessoryCircular: circular
                case .accessoryRectangular: rectangular
                case .systemMedium: medium
                default: small
                }
            }
        }
        .privacySensitive()
        .widgetURL(URL(string: "leanr://fasting"))
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    // MARK: Pieces

    /// The fast's progress to its goal, ticking by itself.
    @ViewBuilder private func bar(_ start: Date, _ goal: Date) -> some View {
        ProgressView(timerInterval: start...goal, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.linear).tint(tint).accessibilityHidden(true)
    }

    private var startNow: LogAgainIntent { LogAgainIntent(option: WidgetCalories.fastStartOption()) }
    private var end: LogAgainIntent { LogAgainIntent(option: WidgetCalories.fastEndOption) }

    private func pill(_ title: LocalizedStringKey, _ intent: LogAgainIntent) -> some View {
        Button(intent: intent) {
            Text(title).font(.roboto(.subheadline, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
        }
        .tint(accent).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
    }

    private var title: some View {
        Label("Fasting", systemImage: "timer").font(.roboto(.caption, weight: .semibold)).foregroundStyle(tint)
    }

    /// Under the timer: when the goal is reached, or that it has been.
    private func goalLine(_ goal: Date) -> Text {
        reached ? Text("Goal reached · \(plan)") : Text("\(plan) goal at \(clock(goal))")
    }

    private func message(_ text: LocalizedStringKey) -> some View {
        Group {
            if family == .accessoryInline {
                Text("Fasting")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    if family != .accessoryCircular { title }
                    Text(text).font(.roboto(.caption)).foregroundStyle(.secondary).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: Home Screen

    @ViewBuilder private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            title
            Spacer(minLength: 0)
            if let start, let goalTime {
                Text(start, style: .timer).font(.roboto(.title2, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                goalLine(goalTime).font(.roboto(.caption)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                bar(start, goalTime)
                Spacer(minLength: 0)
                pill("End fast", end)
            } else {
                Text(due == nil ? "Not fasting" : "Time to fast").font(.roboto(.title3, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(plan) from \(plannedFrom)").font(.roboto(.caption)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                pill("Start fast", startNow)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var medium: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                title
                Spacer(minLength: 0)
                if let start, let goalTime {
                    Text(start, style: .timer).font(.roboto(.title, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    goalLine(goalTime).font(.roboto(.caption)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    bar(start, goalTime)
                } else {
                    Text(due == nil ? "Not fasting" : "Time to fast").font(.roboto(.title2, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text("\(plan) from \(plannedFrom)").font(.roboto(.caption)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    if let last = snapshot?.fastLastEnd, entry.date.timeIntervalSince(last) < 24 * 3600 {
                        Text("Last fast ended \(clock(last))").font(.roboto(.caption)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) {
                if start != nil {
                    if let start { Text("Started \(clock(start))").font(.roboto(.caption)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7) }
                    pill("End fast", end)
                } else if let due {
                    pill("Start now", startNow)
                    pill("From \(clock(due))", LogAgainIntent(option: WidgetCalories.fastStartOption(from: due)))
                } else {
                    pill("Start fast", startNow)
                }
            }
            .frame(width: 120)
        }
    }

    // MARK: Lock Screen

    @ViewBuilder private var inline: some View {
        if let start {
            Text("Fasting \(Text(start, style: .timer))")
        } else {
            Text("Not fasting · \(plan) from \(plannedFrom)")
        }
    }

    @ViewBuilder private var circular: some View {
        if let start, let goalTime {
            Button(intent: end) {
                ProgressView(timerInterval: start...goalTime, countsDown: false) { EmptyView() } currentValueLabel: {
                    Image(systemName: reached ? "checkmark" : "timer").font(.body.weight(.semibold))
                }
                .progressViewStyle(.circular).widgetAccentable()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(reached ? "Fast goal reached. End fast" : "Fasting. End fast")
        } else {
            Button(intent: startNow) {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: "timer").font(.body.weight(.semibold)).widgetAccentable()
                        Text("Start").font(.roboto(size: 10, weight: .semibold))
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start fast")
        }
    }

    @ViewBuilder private var rectangular: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Fasting", systemImage: "timer").font(.caption2.weight(.semibold)).widgetAccentable()
                if let start, let goalTime {
                    Text(start, style: .timer).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    ProgressView(timerInterval: start...goalTime, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.linear)
                } else {
                    Text(due == nil ? "Not fasting" : "Time to fast").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    Text("\(plan) from \(plannedFrom)").font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            Button(intent: start == nil ? startNow : end) {
                Image(systemName: start == nil ? "play.circle.fill" : "stop.circle.fill").font(.title2)
            }
            .buttonStyle(.plain).accessibilityLabel(start == nil ? "Start fast" : "End fast")
        }
    }
}
