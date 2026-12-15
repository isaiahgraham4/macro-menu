import ActivityKit
import Foundation

/// Keeps the running fast on the Lock Screen and in the Dynamic Island, from when it starts until it ends.
/// On unless switched off in Settings → Fasting, and for adults only, like the tracker. iOS ends a Live Activity after
/// about 8 hours, and only an app that's open can start one, so on a longer fast it comes back when Leanrrr next opens.
enum LiveFast {
    static let storageKey = "liveFast"
    static var isOn: Bool { UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true }
    /// The refresh in progress. Each waits for the last, or two in a row could both start an activity.
    @MainActor private static var latest: Task<Void, Never>?

    /// Starts, updates or ends the activity to match the running fast and the setting.
    @MainActor static func refresh(_ store: AppStore) {
        let previous = latest
        guard isOn, Fasting.allowed, let fast = Fasting.current(store.data) else {
            latest = Task { await previous?.value; await show(nil, id: nil) }
            return
        }
        let state = LeanrFastAttributes.ContentState(start: fast.start, goalHours: fast.goalHours)
        latest = Task { await previous?.value; await show(state, id: fast.id.uuidString) }
    }

    private nonisolated static func show(_ state: LeanrFastAttributes.ContentState?, id: String?) async {
        // Another fast's, or one iOS has already ended, goes, so the right one can take its place.
        for activity in Activity<LeanrFastAttributes>.activities where activity.attributes.fastID != id || activity.activityState != .active {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard let state, let id else { return }
        let content = ActivityContent(state: state, staleDate: nil)
        if let current = Activity<LeanrFastAttributes>.activities.first(where: { $0.attributes.fastID == id && $0.activityState == .active }) {
            if current.content.state != state { await current.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            _ = try? Activity.request(attributes: LeanrFastAttributes(fastID: id), content: content)
        }
    }
}
