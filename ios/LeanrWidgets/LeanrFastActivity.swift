import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The running fast on the Lock Screen and in the Dynamic Island: a timer counting up, a ring filling to the goal and an
/// End fast button. Both tick by themselves, so Leanrrr only sends a change when the fast itself changes.
struct LeanrFastActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LeanrFastAttributes.self) { context in
            FastActivityLockScreen(state: context.state)
                .padding(16)
                .widgetURL(URL(string: "leanr://fasting"))
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    FastRing(state: state).frame(width: 44, height: 44).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 0) {
                        Text(state.start, style: .timer).font(.roboto(.title2, weight: .bold)).monospacedDigit()
                            .multilineTextAlignment(.center)
                        FastGoalLine(state: state).font(.roboto(.caption)).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    FastEndButton().padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(FastActivityStyle.tint)
                    .accessibilityLabel("Fasting")
            } compactTrailing: {
                // A timer takes all the width it's offered, so it's held to what "23:59:59" needs.
                Text(state.start, style: .timer).font(.roboto(.caption, weight: .bold)).monospacedDigit()
                    .multilineTextAlignment(.trailing).frame(width: 56).foregroundStyle(FastActivityStyle.tint)
            } minimal: {
                FastRing(state: state, icon: false)
            }
            .widgetURL(URL(string: "leanr://fasting"))
            .keylineTint(FastActivityStyle.tint)
        }
    }
}

/// Kept apart from the accent, as in Settings → Fasting.
private enum FastActivityStyle {
    static let tint = Color.indigo
}

/// Fills from the start of the fast to its goal, by itself.
private struct FastRing: View {
    let state: LeanrFastAttributes.ContentState
    var icon = true
    var body: some View {
        ProgressView(timerInterval: state.start...state.goalTime, countsDown: false) { EmptyView() } currentValueLabel: {
            if icon { Image(systemName: "timer").font(.caption.weight(.semibold)).foregroundStyle(FastActivityStyle.tint) }
        }
        .progressViewStyle(.circular)
        .tint(FastActivityStyle.tint)
        .accessibilityHidden(true)
    }
}

/// "16:8 · goal at 12:00 pm".
private struct FastGoalLine: View {
    let state: LeanrFastAttributes.ContentState
    var body: some View {
        Text("\(state.plan) goal at \(state.goalTime.formatted(date: .omitted, time: .shortened))").lineLimit(1).minimumScaleFactor(0.7)
    }
}

private struct FastEndButton: View {
    var body: some View {
        Button(intent: EndFastIntent()) {
            Text("End fast").font(.roboto(.subheadline, weight: .semibold)).frame(maxWidth: .infinity)
        }
        .tint(FastActivityStyle.tint).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
    }
}

private struct FastActivityLockScreen: View {
    let state: LeanrFastAttributes.ContentState
    var body: some View {
        HStack(spacing: 16) {
            FastRing(state: state).frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Label("Fasting", systemImage: "timer").font(.roboto(.caption, weight: .semibold)).foregroundStyle(FastActivityStyle.tint)
                Text(state.start, style: .timer).font(.roboto(.title2, weight: .bold)).monospacedDigit()
                FastGoalLine(state: state).font(.roboto(.caption)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            FastEndButton().frame(width: 104)
        }
    }
}
