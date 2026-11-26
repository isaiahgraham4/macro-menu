import SwiftUI
import WidgetKit

struct LeanrStreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetCalories.streakKind, provider: CaloriesProvider()) { entry in
            StreakWidgetView(entry: entry)
        }
        .configurationDisplayName("Tracking streak")
        .description("Counts the days in a row you’ve logged food.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct StreakWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CaloriesEntry
    private var count: Int { entry.calories?.streak(on: entry.date) ?? 0 }
    private var tracked: Bool { entry.calories?.trackingDays.contains(WidgetCalories.dayKey(entry.date)) == true }
    private var accent: Color { (entry.calories?.accentColour ?? AppAccent.standard.color) }
    var body: some View {
        Group {
            if family == .accessoryCircular {
                VStack(spacing: 1) {
                    Image(systemName: "flame.fill").font(.caption).foregroundStyle(accent)
                    Text(entry.calories == nil ? "—" : "\(count)").font(.roboto(.title2, weight: .bold)).minimumScaleFactor(0.5)
                    Text("days").font(.roboto(size: 9))
                }
            } else {
                VStack(alignment: .leading, spacing: family == .accessoryRectangular ? 2 : 8) {
                    Label("Tracking streak", systemImage: "flame.fill")
                        .font(.roboto(.caption, weight: .semibold)).foregroundStyle(accent)
                    Text(entry.calories == nil ? "—" : "\(count) days")
                        .font(family == .accessoryRectangular ? .roboto(.headline) : .roboto(.largeTitle, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(entry.calories == nil ? "Open Leanrrr to sync" : tracked ? "Tracked today" : count > 0 ? "Log today to keep it going" : "Log today to start")
                        .font(.roboto(.caption)).foregroundStyle(.secondary)
                    if family == .systemMedium {
                        Text("Any day with food logged counts.").font(.roboto(.caption)).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .privacySensitive().widgetURL(URL(string: "leanr://today"))
        .containerBackground(for: .widget) { Color(.systemBackground) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.calories == nil ? "Open Leanrrr to sync your tracking streak" : tracked ? "\(count) day tracking streak. Tracked today" : "\(count) day tracking streak. Log today to continue")
    }
}
