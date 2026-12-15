import Foundation
import AppIntents
import UserNotifications

/// The app's data and the services that follow it. Shared by the screens and by Siri and Shortcuts,
/// which can run without the app on screen.
@MainActor enum AppServices {
    static let store = AppStore()
    static let health = HealthSync()
    static let cloud = CloudSync()
    static let community = CommunityFoods()
    static let nav = Navigator()
    private static let router = NotificationRouter()
    private static var started = false

    /// Connects the store to Apple Health, iCloud and meal reminders. Safe to call more than once.
    static func start() {
        guard !started else { return }
        started = true
        health.store = store; cloud.store = store; community.store = store
        // Connected before? Steps arriving in the background keep the Steps widget current.
        health.watchSteps()
        // Premium turning on or off changes the app colour, the widgets, the icon and which reminders are booked.
        if Premium.subscriptionsEnabled {
            Purchases.shared.onChange = { store.refreshWidgets(); rebookReminders(); AppIconTheme.resetIfLocked() }
            RevenueCatLink.start()
            Purchases.shared.start()
        }
        UNUserNotificationCenter.current().delegate = router
        store.logsChanged = { old, new in health.follow(old: old, new: new); community.follow(old: old, new: new) }
        store.saved = { cloud.markDirty(); rebookReminders() }
        // Meals, targets and weigh-ins from another device change what's reminded, too.
        store.synced = { rebookReminders() }
        // Apple Watch shows today's totals and logs with a tap, so it hears about every change.
        store.widgetsRefreshed = { WatchLink.shared.send(); LiveDay.refresh(store); LiveFast.refresh(store) }
        WatchLink.shared.start(store)
        rebookReminders()
        logQueued()
        // Foods other people shared, and any of yours still waiting to upload.
        Task { await community.refresh() }
        // Community foods is off where the App Store country is in the EU; this keeps that answer current.
        Task { await community.watchStorefront() }
        LeanrShortcuts.updateAppShortcutParameters()
        Task { await useSavedMenu() }
    }

    /// Food data downloaded earlier may be newer than what's built into the app; then looks for newer data online.
    private static func useSavedMenu() async {
        for dataset in onlineDatasets {
            guard let bundled = store.foodsInUse(dataset) else { continue }
            let best = await Task.detached(priority: .utility) { MenuUpdates.best(bundled: bundled, cachedAt: dataset.cacheURL) }.value
            // Only if it's still newer and still in use: a download or a change of country in Settings may have landed meanwhile.
            if let current = store.foodsInUse(dataset), MenuUpdates.acceptable(best, over: current) { use(best, for: dataset) }
        }
        await checkMenu()
    }

    /// Every dataset the chosen country uses: its menu, everyday and survey foods, and its supermarket foods where it has them.
    private static var onlineDatasets: [FoodDataset] {
        [.menu(store.region), .everyday, .survey] + (store.region.hasSupermarkets ? [.supermarket(store.region)] : [])
    }

    /// Switches every menu to another country's, from setup or Settings.
    @discardableResult static func useRegion(_ region: MenuRegion) -> Bool {
        guard region != store.region else { return true }
        guard store.useRegion(region) else { return false }
        LeanrShortcuts.updateAppShortcutParameters()
        if started { Task { await useSavedMenu() } }
        return true
    }

    /// The Log again widget's button: logs the option now, then waits for Apple Health so it isn't cut off if Leanr goes back to sleep.
    static func logAgain(_ option: String) async {
        start()
        let fasting = option == WidgetCalories.fastEndOption || WidgetCalories.fastStartTime(option, tappedAt: Date()) != nil
        if store.logAgain(option) {
            store.notice = fasting ? String(localized: "Updated your fast from your widget")
                : WidgetCalories.waterAmount(option) != nil ? String(localized: "Added water from your widget") : String(localized: "Logged from your widget")
        }
        await health.finishPending()
    }

    /// The fasting Live Activity's End fast button. Ending the fast refreshes the widgets, which ends the Live Activity.
    static func endFastFromActivity() async {
        start()
        if store.endFast() { store.notice = String(localized: "Updated your fast from your widget") }
        LiveFast.refresh(store)
    }

    /// Logs anything the widget had to queue while Leanr couldn't run it.
    static func logQueued() {
        // While saved data can't be read nothing can be logged, so leave the taps queued rather than lose them.
        guard store.loadError == nil else { return }
        let requests = QuickLogQueue.take()
        guard !requests.isEmpty else { return }
        let fasting = requests.allSatisfy { $0.option == WidgetCalories.fastEndOption || WidgetCalories.fastStartTime($0.option, tappedAt: $0.date) != nil }
        if store.applyQueuedQuickLogs(requests) > 0 {
            store.notice = fasting ? String(localized: "Updated your fast from your widget") : String(localized: "Logged from your widget")
        }
    }

    /// Looks for newer food data online; runs at most every few hours unless forced. Overlapping calls share one check.
    static func checkMenu(force: Bool = false) async {
        if let running = menuCheck { return await running.value }
        let check = Task {
            for dataset in onlineDatasets {
                guard let current = store.foodsInUse(dataset) else { continue }
                if let newer = await MenuUpdates.check(dataset, current: current, force: force),
                   let latest = store.foodsInUse(dataset), MenuUpdates.acceptable(newer, over: latest) {
                    await alertMenuChanges(old: latest, new: newer)
                    use(newer, for: dataset)
                }
            }
        }
        menuCheck = check
        await check.value
        menuCheck = nil
    }
    private static var menuCheck: Task<Void, Never>?

    /// The foods someone cares about enough to hear when they change: pinned foods and the items in saved meals.
    static var watchedFoods: [Food] { store.pinnedFoods + store.data.meals.flatMap { $0.items.map(\.food) } }

    /// Even Leanrrr: a notification when a pinned food or saved-meal item changed or left the menu in this update.
    private static func alertMenuChanges(old: MenuCatalog, new: MenuCatalog) async {
        guard Premium.isUnlocked, UserDefaults.standard.object(forKey: MenuChangeAlerts.onKey) as? Bool ?? true,
              let message = MenuChangeAlerts.message(MenuChangeAlerts.changes(watched: watchedFoods, old: old, new: new)) else { return }
        let center = UNUserNotificationCenter.current()
        guard ![.denied, .notDetermined].contains(await center.notificationSettings().authorizationStatus) else {
            store.notice = message.title   // no notifications allowed: say it in the app instead
            return
        }
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: MenuChangeAlerts.idPrefix + (new.revision ?? UUID().uuidString),
                                                    content: content, trigger: nil))
    }

    /// Even Leanrrr: once a week, moves the calorie target toward measured maintenance plus the chosen pace.
    /// Waits until there's enough logging and weigh-ins to measure maintenance; does nothing while it's off.
    static func checkAdaptiveTargets(now: Date = Date()) {
        let defaults = UserDefaults.standard
        guard Premium.isUnlocked, defaults.bool(forKey: AdaptiveTargets.onKey),
              AdaptiveTargets.isDue(lastCheck: defaults.object(forKey: AdaptiveTargets.lastCheckKey) as? Date, now: now),
              let measured = WeightTrend.maintenance(logs: store.data.logs, points: WeightTrend.points(store.data.weightLog), now: now)
        else { return }
        defaults.set(now, forKey: AdaptiveTargets.lastCheckKey)
        let values = store.goals.values
        guard let current = values["cal"] else { return }
        // Someone who typed their target in by hand keeps the deficit (or surplus) they chose.
        let pace = AdaptiveTargets.pace(calculator: defaults.object(forKey: AdaptiveTargets.calculatorKey) as? Double,
                                        saved: defaults.object(forKey: AdaptiveTargets.paceKey) as? Double,
                                        current: current, maintenance: measured.calories)
        if pace.derived { defaults.set(pace.pace, forKey: AdaptiveTargets.paceKey) }
        guard let new = AdaptiveTargets.proposal(current: current, maintenance: measured.calories, adjustment: pace.pace),
              store.applyEstimatedTargets(AdaptiveTargets.values(values, calories: new)) else { return }
        let day = now.formatted(.dateTime.day().month(.abbreviated))
        defaults.set(String(localized: "\(current.number) → \(new.number) Cal on \(day)"), forKey: AdaptiveTargets.lastChangeKey)
        store.notice = String(localized: "Calorie target updated to \(new.number) Cal")
    }

    private static func use(_ foods: MenuCatalog, for dataset: FoodDataset) {
        store.useFoods(foods, for: dataset)
        LeanrShortcuts.updateAppShortcutParameters()
    }

    /// Rebooks reminders if anything they depend on changed, or the day moved on.
    static func rebookReminders() {
        let inputs = MealReminders.inputs(store.data, goals: store.goals, logReminders: Premium.isUnlocked)
        guard inputs != lastInputs else { return }
        lastInputs = inputs
        MealReminders.refresh(store.data, goals: store.goals, logReminders: Premium.isUnlocked)
    }
    private static var lastInputs: MealReminders.Inputs?
}

/// Opens the right screen when a notification is tapped. Meal reminders don't show while Leanr is open.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let weekly = response.notification.request.identifier.hasPrefix("reminder.weekly.")
        let trial = response.notification.request.identifier == TrialReminder.id
        await MainActor.run {
            AppServices.nav.tab = .today
            if weekly { AppServices.nav.showWeeklyReview = true }
            // Settings holds the Even Leanrrr row, which leads to Manage subscription.
            if trial { AppServices.nav.requestedSheet = .settings }
        }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // iCloud's report alerts (moderator only) carry a "ck" payload and show even while Leanrrr is open.
        let report = notification.request.content.userInfo["ck"] != nil
        let trial = notification.request.identifier == TrialReminder.id
            || notification.request.identifier.hasPrefix(MenuChangeAlerts.idPrefix)
        return notification.request.identifier.hasPrefix("reminder.weekly.") || report || trial ? [.banner, .list, .sound] : []
    }
}
