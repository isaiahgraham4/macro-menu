import AppIntents
import WidgetKit
#if LEANR_WIDGET
import UserNotifications
#endif

/// The widget's log button. It runs inside the widget, so a tap shows at once: the widget adds the meal or water to what it
/// shows and queues the request, and Leanr logs it, with Apple Health and sync, the next time it runs. (Run as a Live Activity
/// intent, the system launched Leanr in the background first and held the widget for several seconds.)
/// If the system runs it in Leanr instead, Leanr logs it straight away.
struct LogAgainIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Again"
    static let description = IntentDescription("Logs a pinned food, your usual meal, a planned meal or a glass of water to today.")
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Item") var option: String

    init() {}
    init(option: String) { self.option = option }

    func perform() async throws -> some IntentResult {
        #if LEANR_WIDGET
        let now = Date()
        QuickLogQueue.add(option, at: now)
        // Only the widgets this changes, the tapped one first.
        for kind in QuickLogQueue.showQueued(option, at: now) { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
        await FastGoalAlert.update(for: option, at: now)
        #else
        await AppServices.logAgain(option)
        #endif
        return .result()
    }
}

#if LEANR_WIDGET
/// A fast started from the widget books its goal alert straight away, since Leanrrr may not run before the goal; ending
/// one takes the alert off. Leanrrr books the same alert, under the same id, whenever it next runs.
enum FastGoalAlert {
    static let id = "fasting.goal"

    static func update(for option: String, at date: Date) async {
        let center = UNUserNotificationCenter.current()
        if option == WidgetCalories.fastEndOption { center.removePendingNotificationRequests(withIdentifiers: [id]); return }
        guard WidgetCalories.fastStartTime(option, tappedAt: date) != nil, let snapshot = WidgetCalories.read(),
              snapshot.fastAlert != false, snapshot.fastingAllowed != false,
              let goal = snapshot.fastGoalTime, goal.timeIntervalSinceNow > 5 else { return }
        // Only when notifications are already allowed: the widget can't ask.
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let hours = Int((snapshot.fastGoalHours ?? WidgetCalories.defaultFastGoal).rounded())
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Fast complete")
        content.body = String(localized: "You've fasted \(hours) hours, your \(snapshot.fastPlanName) goal. End the fast in Leanrrr when you eat.")
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(5, goal.timeIntervalSinceNow), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
#endif
