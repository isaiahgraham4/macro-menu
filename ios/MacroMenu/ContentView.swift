import SwiftUI
import UserNotifications
import AppIntents
import CoreLocation

enum AppTab: Hashable { case today, find, map, meal, progress }

/// Which tab is showing, and requests to open Find filtered to one restaurant.
@MainActor @Observable
final class Navigator {
    var tab = AppTab.today
    /// A chain id for Find to filter to; Find clears it once applied.
    var findChain: String?
    /// Changing this rebuilds the Find tab, returning it to its main screen.
    private(set) var findStack = UUID()
    var todayStack = UUID()
    /// Set by the Scan control: Today opens the barcode scanner, after closing whatever sheet is up.
    var scanRequested = false
    /// A sheet a feature tip asks ContentView to open.
    var requestedSheet: RequestedSheet?
    enum RequestedSheet { case settings, reminders }
    /// Set when the weekly review notification is tapped.
    var showWeeklyReview = false
    /// Set by Settings to replay the tour of the tabs.
    var tourRequested = false
    /// A food or search opened from Siri or Visual Intelligence, shown over the current tab.
    var opened: Opened?
    enum Opened: Identifiable {
        case food(Food), search(String)
        var id: String { switch self { case .food(let food): "food:" + food.id; case .search(let text): "search:" + text } }
    }

    func showOptions(at chain: String) {
        findChain = chain; findStack = UUID(); tab = .find
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = AppServices.store
    @State private var location = LocationStore()
    @State private var nav = AppServices.nav
    @State private var health = AppServices.health
    @State private var cloud = AppServices.cloud
    @State private var settings = false
    @State private var reminderPrompt = false
    /// Settings → Fasting on its own, for the Fasting widget.
    @State private var fasting = false
    @AppStorage("leanr.onboarding.completed") private var onboardingCompleted = false
    @AppStorage(TabTour.seenKey) private var tourSeen = false
    /// Travel mode just switched to this country's menus; the alert offers to keep the old ones.
    @State private var travelSwitched: MenuRegion?
    /// Where travel mode last looked up the country. Apple throttles lookups, so it only asks again after a real move.
    @State private var travelLookedUp: CLLocation?
    /// DEBUG: `-demoNewOnboarding` opens the first run that ends on the hard paywall again, even after onboarding is done.
    @State private var revampDemo: Bool = {
        #if DEBUG
        CommandLine.arguments.contains("-demoNewOnboarding")
        #else
        false
        #endif
    }()
    /// The tour step on screen, if the tour is running.
    @State private var tourStep: TourStep?
    @AppStorage(MacroColours.proteinKey) private var proteinColour = "blue"
    @AppStorage(MacroColours.carbsKey) private var carbsColour = "orange"
    @AppStorage(MacroColours.fatKey) private var fatColour = "red"
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system
    @AppStorage(AppAccent.storageKey) private var accentRaw = AppAccent.standard.rawValue
    private var accent: Color { AppAccent.resolvedColor(accentRaw) }
    var body: some View {
        TabView(selection: $nav.tab) {
            Tab("Today", systemImage: "calendar", value: .today) { screen(TodayView()).id(nav.todayStack) }
            Tab("Find", systemImage: "magnifyingglass", value: .find) { screen(FindView()).id(nav.findStack) }
            Tab("Map", systemImage: "map", value: .map) { screen(NearbyView()) }
            Tab("Meal", systemImage: "fork.knife", value: .meal) { screen(MealView()) }.badge(store.data.tray.count)
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: .progress) { screen(ProgressTabView()) }
        }
        // A tab bar on iPhone; on iPad the same tabs also open as a sidebar.
        .tabViewStyle(.sidebarAdaptable)
        .modifier(MomentsOverlay(store: store, openWeeklyReview: { nav.showWeeklyReview = true }))
        .modifier(TabTourOverlay(step: $tourStep, nav: nav, finished: { tourSeen = true }))
        .tint(accent)
        .onChange(of: accentRaw) { store.refreshWidgets() }
        .onChange(of: proteinColour) { store.refreshWidgets() }
        .onChange(of: carbsColour) { store.refreshWidgets() }
        .onChange(of: fatColour) { store.refreshWidgets() }
        // The fasting goal alert follows the running fast wherever it changes: Settings → Fasting, Undo, a restore or Erase.
        .onChange(of: Fasting.current(store.data), initial: true) { FastingAlert.refresh(store.data) }
        .onChange(of: scenePhase) {
            if scenePhase != .active { UserDefaults.standard.set(Date(), forKey: ReminderPrompt.lastActiveKey) }
            if scenePhase == .active {
                checkReminderPrompt()
                if onboardingCompleted && !revampDemo { store.offerReviews() }
                AppServices.logQueued()
                // Siri recognises the foods you've pinned or logged recently by name.
                LeanrShortcuts.updateAppShortcutParameters()
                if Premium.subscriptionsEnabled { Task { await Purchases.shared.refresh() } }
                store.refreshWidgets()
                cloud.schedule(after: 0)
                AppServices.rebookReminders()
                Task { await health.refresh() }
                Task { await AppServices.checkMenu() }
                AppServices.checkAdaptiveTargets()
                checkTravel()
                Task { await AppServices.community.refresh() }
            }
        }
        .task {
            // After the launch animation, so last week's card isn't shown underneath it.
            // A cold launch reports no scene phase change, so the Lock Screen calories are brought back here.
            LiveDay.refresh(store)
            LiveFast.refresh(store)
            try? await Task.sleep(for: .seconds(2.5))
            store.launchSettled = true
            if onboardingCompleted && !revampDemo { store.offerReviews() }
            // A cold launch reports no scene phase change, so the weekly target check runs here too.
            AppServices.checkAdaptiveTargets()
        }
        #if DEBUG
        // `-demoTour` runs the tour of the tabs a few seconds after launch, whether or not it's been seen.
        .task {
            guard CommandLine.arguments.contains("-demoTour") else { return }
            try? await Task.sleep(for: .seconds(3))
            tourStep = .today
        }
        // `-demoTrialReminder` books the day 5 trial reminder for 10 seconds from now, with a yearly plan's wording.
        .task {
            guard CommandLine.arguments.contains("-demoTrialReminder"), await MealReminders.requestPermission() else { return }
            let ends = Calendar.current.date(byAdding: .day, value: 2, to: Date()) ?? Date()
            await TrialReminderBooking.book(at: Date().addingTimeInterval(10), ends: ends,
                                            price: await TrialReminderBooking.price(PremiumAccess.yearly))
        }
        // `-demoAchievements` goes to Progress, which then opens the achievements shelf.
        .task { if CommandLine.arguments.contains("-demoAchievements") { nav.tab = .progress } }
        #endif
        .task {
            FeatureTips.noteLaunch(onboardingCompleted: onboardingCompleted)
            // A cold launch doesn't report a scene phase change, so the first visit after days away is checked here.
            checkReminderPrompt()
            await cloud.sync()
            AppServices.rebookReminders()
            await health.refresh()
        }
        .onChange(of: location.location) { checkTravel() }
        .modifier(TravelAlert(region: $travelSwitched))
        .onChange(of: nav.scanRequested) {
            // The scanner opens over Today, so anything already covering it is closed first.
            if nav.scanRequested { settings = false; reminderPrompt = false; nav.showWeeklyReview = false }
        }
        .onChange(of: nav.tourRequested) {
            guard nav.tourRequested else { return }
            nav.tourRequested = false
            settings = false
            // After the Settings sheet has gone, so the first tab is in view.
            Task { try? await Task.sleep(for: .seconds(0.6)); tourStep = .today }
        }
        .onChange(of: nav.requestedSheet) {
            switch nav.requestedSheet {
            case .settings: settings = true
            case .reminders: reminderPrompt = true
            case nil: break
            }
            nav.requestedSheet = nil
        }
        .onOpenURL { url in
            if url.scheme == "leanr", url.host == "today" {
                settings = false; nav.todayStack = UUID(); nav.tab = .today
            } else if url.scheme == "leanr", url.host == "progress" {
                settings = false; nav.tab = .progress
            } else if url.scheme == "leanr", url.host == "fasting" {
                nav.opened = nil; settings = false; fasting = true
            } else if url.scheme == "leanr", url.host == "scan" {
                nav.opened = nil; nav.tab = .today; nav.scanRequested = true
            }
        }
        .font(.roboto())
        .environment(store)
        .environment(location)
        .environment(nav)
        .environment(health)
        .environment(cloud)
        .preferredColorScheme(appearance.colorScheme)
        // Where the law requires it (Texas), the App Store's age category keeps people under 13 out.
        .ageCheck(enabled: onboardingCompleted)
        .fullScreenCover(isPresented: Binding(get: { !onboardingCompleted || revampDemo },
                                              set: { if !$0 { revampDemo = false; finishOnboarding() } })) {
            Group {
                // New installs go through the first run that ends on the hard paywall. The older onboarding is only
                // left for when subscriptions are switched off, since the paywall would then have nothing to sell.
                if revampDemo || Premium.subscriptionsEnabled {
                    OnboardingRevamp { revampDemo = false; finishOnboarding() }
                } else {
                    LeanrOnboarding { finishOnboarding() }
                }
            }
            .environment(store).environment(location).environment(health).tint(accent)
            .preferredColorScheme(appearance.colorScheme)
        }
        .sheet(item: $nav.opened) { opened in
            NavigationStack {
                Group {
                    switch opened {
                    case .food(let food): FoodDetailView(food: food)
                    case .search(let text): BrowseView(initialSearch: text)
                    }
                }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { nav.opened = nil } } }
            }.tint(accent).font(.roboto()).environment(store).environment(location).environment(nav)
                .environment(health).environment(cloud).preferredColorScheme(appearance.colorScheme)
        }
        .sheet(isPresented: $reminderPrompt) {
            ReminderPromptView().environment(store).tint(accent).font(.roboto()).preferredColorScheme(appearance.colorScheme)
        }
        .sheet(isPresented: $nav.showWeeklyReview) {
            NavigationStack {
                WeeklyReviewView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { nav.showWeeklyReview = false } } }
            }.tint(accent).font(.roboto()).environment(store).preferredColorScheme(appearance.colorScheme)
        }
        .sheet(isPresented: $fasting) {
            NavigationStack {
                FastingView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { fasting = false } } }
            }.tint(accent).font(.roboto()).environment(store).environment(nav).preferredColorScheme(appearance.colorScheme)
        }
        .sheet(isPresented: $settings) {
            NavigationStack { SettingsView() }.tint(accent).font(.roboto()).environment(store).environment(location).environment(nav)
                .environment(health).environment(cloud).preferredColorScheme(appearance.colorScheme)
        }
        .safeAreaInset(edge: .top) {
            if let error = store.loadError { Text(error).font(.roboto(.caption)).padding().frame(maxWidth: .infinity).background(.red.opacity(0.12)) }
        }
        .overlay(alignment: .top) {
            if let step = store.undo {
                HStack(spacing: 14) {
                    Text(store.notice ?? step.label).font(.roboto(.subheadline, weight: .semibold)).lineLimit(2)
                    Button("Undo") { store.undoLast() }.font(.roboto(.subheadline, weight: .bold))
                }
                .padding(.leading, 20).padding(.trailing, 16).padding(.vertical, 12)
                .background(.regularMaterial, in: Capsule()).padding(.top, 8).padding(.horizontal, 16)
                .accessibilityAddTraits(.updatesFrequently)
                .task(id: step.id) { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { store.dismissUndo(step.id); store.notice = nil } }
            } else if let notice = store.notice {
                Text(notice).font(.roboto(.subheadline, weight: .semibold)).padding(.horizontal,20).padding(.vertical,12)
                    .background(.regularMaterial, in: Capsule()).padding(.top,8)
                    .accessibilityAddTraits(.updatesFrequently)
                    .task(id: notice) { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { store.notice = nil } }
                    .onTapGesture { store.notice = nil }
            }
        }
        .alert("Couldn’t complete that", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
        .modifier(LaunchOverlay(showing: onboardingCompleted))
    }
    /// Onboarding is done: the launch animation plays once, then the tour of the tabs is offered to someone who hasn't had it.
    private func finishOnboarding() {
        guard !onboardingCompleted else { return }
        onboardingCompleted = true
        guard !tourSeen else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            if !tourSeen && tourStep == nil { tourStep = .today }
        }
    }
    /// Even Leanrrr travel mode: when the phone turns up in another country Leanrrr has menus for, switch to them,
    /// and switch back on getting home. Uses the location Leanrrr already has for the map; nothing new is asked for.
    private func checkTravel() {
        guard Premium.isUnlocked, onboardingCompleted, UserDefaults.standard.bool(forKey: TravelMode.onKey) else { return }
        // A fresh fix on each open; when it lands somewhere new, the onChange above checks again.
        if location.isAuthorized { location.request() }
        guard let here = location.location, travelLookedUp.map({ $0.distance(from: here) > 50_000 }) ?? true else { return }
        travelLookedUp = here
        Task {
            guard let code = try? await CLGeocoder().reverseGeocodeLocation(here).first?.isoCountryCode else {
                travelLookedUp = nil   // try again next time
                return
            }
            let defaults = UserDefaults.standard
            let home = defaults.string(forKey: TravelMode.homeKey).flatMap(MenuRegion.init(rawValue:))
            let action = TravelMode.action(current: store.region, country: code,
                                           lastCountry: defaults.string(forKey: TravelMode.lastCountryKey), home: home,
                                           deviceCountry: Locale.current.region?.identifier)
            defaults.set(code, forKey: TravelMode.lastCountryKey)
            switch action {
            case .switchTo(let region):
                let from = store.region
                guard AppServices.useRegion(region) else { return }
                if home == nil { defaults.set(from.rawValue, forKey: TravelMode.homeKey) }
                travelSwitched = region
            case .returnHome(let region):
                guard AppServices.useRegion(region) else { return }
                defaults.removeObject(forKey: TravelMode.homeKey)
                store.notice = String(localized: "Welcome home. Back to \(region.name) menus.")
            case .none: break
            }
        }
    }
    /// A tab's root screen with Settings at the top right.
    /// Offers reminders to someone coming back after a few days away with none set up. The last visit is stamped when Leanr
    /// goes to the background, and again here, so a first launch has no earlier visit and never asks straight away.
    private func checkReminderPrompt() {
        let defaults = UserDefaults.standard
        var last = defaults.object(forKey: ReminderPrompt.lastActiveKey) as? Date
        defaults.set(Date(), forKey: ReminderPrompt.lastActiveKey)
        #if DEBUG
        // `-demoAway` behaves as if Leanr was last opened five days ago, to try the reminders prompt.
        if CommandLine.arguments.contains("-demoAway") { last = Date().addingTimeInterval(-5 * 24 * 3600) }
        #endif
        guard onboardingCompleted, tourStep == nil, !reminderPrompt, !settings, nav.opened == nil, !nav.showWeeklyReview else { return }
        var asked = defaults.object(forKey: ReminderPrompt.askedKey) as? Date
        #if DEBUG
        if CommandLine.arguments.contains("-demoAway") { asked = nil }
        #endif
        Task {
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            if ReminderPrompt.shouldShow(now: Date(), lastActive: last, lastAsked: asked, anyReminderOn: MealReminders.anyOn,
                                         notificationsDenied: status == .denied, canChoose: Premium.isUnlocked) { reminderPrompt = true }
        }
    }

    private func screen(_ root: some View) -> some View {
        NavigationStack {
            root.toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { settings = true }
                }
            }
        }
        // Menu pickers ("Log to") keep the tint they were made with, so a new colour pack rebuilds each tab.
        // The accent only changes in Settings, which sits over the tabs, so nothing on screen is lost.
        .id(accentRaw)
    }
}
/// Says travel mode switched menus, and offers to keep the home country's instead.
private struct TravelAlert: ViewModifier {
    @Binding var region: MenuRegion?
    private var home: MenuRegion? { UserDefaults.standard.string(forKey: TravelMode.homeKey).flatMap(MenuRegion.init(rawValue:)) }
    private var title: String { region.map { String(localized: "You’re in \($0.name)") } ?? "" }

    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding(get: { region != nil }, set: { if !$0 { region = nil } }), presenting: region) { _ in
            Button("OK", role: .cancel) {}
            if let home {
                Button("Keep \(home.name) menus") {
                    if AppServices.useRegion(home) { UserDefaults.standard.removeObject(forKey: TravelMode.homeKey) }
                }
            }
        } message: { region in
            if let home {
                Text("Leanrrr switched to \(region.name) restaurant menus. It’ll switch back to \(home.name) when you’re home.")
            } else {
                Text("Leanrrr switched to \(region.name) restaurant menus.")
            }
        }
    }
}
#Preview { ContentView() }
