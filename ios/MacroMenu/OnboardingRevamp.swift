import SwiftUI
import StoreKit

// A redesigned first run that ends on a hard paywall: no way into the app without Even Leanrrr (trial, plan or Lifetime).
// Every new install sees it (from Build 169, 7 Dec 2026). `-demoNewOnboarding` reopens it in DEBUG after onboarding is done.
// People who finished onboarding before that keep the free tier; `LeanrOnboarding` is only used if subscriptions are switched off.

/// The answers from the first run, used to word the plan screen.
private enum Goal: String, CaseIterable, Identifiable {
    case lose, maintain, gain
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self { case .lose: "Lose fat"; case .maintain: "Stay where I am"; case .gain: "Build muscle" }
    }
    var detail: LocalizedStringKey {
        switch self {
        case .lose: "Eat out without undoing the week"
        case .maintain: "Keep takeaway from creeping up"
        case .gain: "Hit protein from the drive-thru"
        }
    }
    var symbol: String {
        switch self { case .lose: "arrow.down.right"; case .maintain: "equal"; case .gain: "arrow.up.right" }
    }
}

private enum EatOut: Int, CaseIterable, Identifiable {
    case few = 2, some = 4, lots = 7
    var id: Int { rawValue }
    var title: LocalizedStringKey {
        switch self { case .few: "Once or twice a week"; case .some: "Three to five times"; case .lots: "Most days" }
    }
}

private enum Snag: String, CaseIterable, Identifiable {
    case unknown, guessing, protein, late, social
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .unknown: "I don’t know what’s in it"
        case .guessing: "I guess and log it wrong"
        case .protein: "Hitting protein"
        case .late: "Late-night orders"
        case .social: "Eating out with friends"
        }
    }
}

private enum Step: Int, CaseIterable {
    case welcome, goal, eatOut, snags, country, quiz, plan, access, paywall
}

struct OnboardingRevamp: View {
    @Environment(AppStore.self) private var store
    @Environment(LocationStore.self) private var location
    @Environment(HealthSync.self) private var health
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var complete: () -> Void

    @State private var step = Step.welcome
    /// Losing fat and building muscle can go together; staying where you are can't go with either.
    @State private var goals: Set<Goal> = []
    /// How fast to lose or gain, in kg a week. Only asked when exactly one of Lose fat or Build muscle is ticked.
    @State private var pace = 0.5
    /// Shared with the target calculator, so it opens on the pace chosen here.
    @AppStorage("calc.adjustment") private var calorieAdjustment = 0.0
    private let imperial = Locale.current.measurementSystem == .us
    @State private var eatOut: EatOut?
    @State private var snags: Set<Snag> = []
    @State private var guess = 600.0
    @State private var revealed = false
    @State private var countryFailed = false
    @State private var estimatingTargets = false
    @State private var targetsSet = false

    private var motion: Animation? { reduceMotion ? nil : .smooth(duration: 0.35) }
    private var quizMeal: Food? {
        store.region.quiz.lazy.compactMap { item in store.catalog.foods.first { $0.id == item.id } }.first
    }
    /// A lean, high-protein order for the welcome card, never the quiz meal, so the answer isn't given away.
    private var welcomeMeal: Food? {
        store.catalog.foods
            .filter { (380...650).contains($0.cal) && $0.p >= 30 && $0.c != nil && $0.f != nil && $0.id != quizMeal?.id }
            .max { $0.p / $0.cal < $1.p / $1.cal }
    }
    /// The questions between the welcome and the paywall, for the progress bar.
    private var questionSteps: [Step] { [.goal, .eatOut, .snags, .country, .quiz, .plan, .access] }

    private func go(_ next: Step) { withAnimation(motion) { step = next } }
    private func next() {
        guard let after = Step(rawValue: step.rawValue + 1) else { return }
        go(after)
    }

    var body: some View {
        Group {
            if step == .paywall {
                HardPaywallView(unlocked: complete)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                VStack(spacing: 0) {
                    if step != .welcome { header }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) { content }
                            .padding(.horizontal, 24).padding(.top, step == .welcome ? 40 : 12).padding(.bottom, 24)
                            .frame(maxWidth: 600).frame(maxWidth: .infinity)
                            .id(step)
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    footer
                }
            }
        }
        .background { LeanrBackground() }
        .font(.roboto())
        .interactiveDismissDisabled()
        // "3 eatOut": the step a new install was last on, for RevenueCat (see RevenueCatLink.note).
        .onChange(of: step, initial: true) { RevenueCatLink.note(["onboarding_step": "\(step.rawValue + 1) \(step)"]) }
        .alert("Couldn’t load that menu", isPresented: $countryFailed) {
            Button("OK", role: .cancel) {}
        } message: { Text("Try again, or choose another country and change it later in Settings.") }
        .sheet(isPresented: $estimatingTargets) {
            NavigationStack {
                TargetCalculator { values in
                    if store.applyEstimatedTargets(values) { estimatingTargets = false; targetsSet = true }
                }
            }
        }
    }

    // MARK: Chrome

    private var header: some View {
        let index = questionSteps.firstIndex(of: step) ?? 0
        return HStack(spacing: 14) {
            Button {
                if let before = Step(rawValue: step.rawValue - 1) { go(before) }
            } label: {
                Image(systemName: "chevron.left").font(.roboto(.headline, weight: .semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Back")
            HStack(spacing: 5) {
                ForEach(questionSteps.indices, id: \.self) { i in
                    Capsule().fill(i <= index ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.18))).frame(height: 4)
                }
            }
            .accessibilityElement().accessibilityLabel("Step \(index + 1) of \(questionSteps.count)")
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var footer: some View {
        let (title, enabled): (LocalizedStringKey, Bool) = switch step {
        case .welcome: ("Get started", true)
        case .goal: ("Continue", !goals.isEmpty)
        case .eatOut: ("Continue", eatOut != nil)
        case .snags: (snags.isEmpty ? "Skip" : "Continue", true)
        case .country: ("", false)
        case .quiz: (revealed ? "Continue" : "Reveal the calories", true)
        case .plan: ("Start my plan", true)
        case .access: ("Continue", true)
        case .paywall: ("", false)
        }
        if step != .country {
            VStack(spacing: 10) {
                Button {
                    if step == .quiz && !revealed { withAnimation(motion) { revealed = true } } else { next() }
                } label: {
                    Text(title).font(.roboto(.headline, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!enabled)
                .sensoryFeedback(.selection, trigger: step)
                if step == .welcome {
                    Text("Already have Even Leanrrr? You can restore it on the last screen.")
                        .font(.roboto(.caption)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 8)
            .frame(maxWidth: 600)
        }
    }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: welcome
        case .goal: goalStep
        case .eatOut: eatOutStep
        case .snags: snagStep
        case .country: countryStep
        case .quiz: quizStep
        case .plan: planStep
        case .access: accessStep
        case .paywall: EmptyView()
        }
    }

    private func title(_ text: LocalizedStringKey, _ sub: LocalizedStringKey? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.display(.largeTitle)).balanced()
            if let sub { Text(sub).foregroundStyle(.secondary) }
        }
        .padding(.bottom, 6)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 28) {
            Label("Leanrrr", systemImage: "leaf.fill").font(.display(.title2)).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: -16) {
                Text("Eat out.")
                Text("Stay on track.")
            }
            .font(.display(size: 64)).minimumScaleFactor(0.7).lineLimit(1)
            .accessibilityElement(children: .combine)
            OrderTicket(meal: welcomeMeal, chain: welcomeMeal.map { store.chainName($0.chain) })
                .rotationEffect(.degrees(reduceMotion ? 0 : -2))
                .padding(.horizontal, 6)
            VStack(alignment: .leading, spacing: 12) {
                Point(symbol: "magnifyingglass", text: "Calories and macros for every menu item")
                Point(symbol: "fork.knife", text: "Build an order around your targets")
                Point(symbol: "calendar", text: "Log it in two taps and keep your streak")
            }
        }
    }

    private var goalStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("What’s the goal?", "Pick one, or both if you’re losing fat and building muscle.")
            ForEach(Goal.allCases) { option in
                ChoiceRow(selected: goals.contains(option), symbol: option.symbol, multiple: true) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(option.title).font(.roboto(.headline))
                        Text(option.detail).font(.roboto(.subheadline)).foregroundStyle(.secondary)
                    }
                } action: { withAnimation(motion) { toggle(option) } }
            }
            if let direction = paceDirection {
                paceChooser(direction: direction)
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onChange(of: goals) { saveAdjustment() }
        .onChange(of: pace) { saveAdjustment() }
    }

    /// -1 when losing, +1 when gaining, nil when maintaining or doing both at once (recomposition holds weight steady).
    private var paceDirection: Double? {
        if goals == [.lose] { return -1 }
        if goals == [.gain] { return 1 }
        return nil
    }
    /// About 7,700 Cal per kg of body weight, so each kg a week is about 1,100 Cal a day.
    private func saveAdjustment() { calorieAdjustment = (paceDirection ?? 0) * pace * 1100 }

    private func paceText(_ kg: Double) -> String {
        imperial ? String(localized: "\((kg * 2).formatted()) lb") : String(localized: "\(kg.formatted()) kg")
    }

    private func paceChooser(direction: Double) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(direction < 0 ? "How fast do you want to lose?" : "How fast do you want to gain?").font(.roboto(.headline))
            HStack(spacing: 8) {
                ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { kg in
                    Button { withAnimation(motion) { pace = kg } } label: {
                        VStack(spacing: 2) {
                            Text(paceText(kg)).font(.roboto(.headline, weight: .bold)).monospacedDigit()
                            Text("a week").font(.roboto(.caption2))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(pace == kg ? AnyShapeStyle(.tint.opacity(0.1)) : AnyShapeStyle(.background.opacity(0.85))))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(pace == kg ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.2)), lineWidth: pace == kg ? 2 : 1))
                        .foregroundStyle(pace == kg ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(direction < 0 ? "Lose \(paceText(kg)) a week" : "Gain \(paceText(kg)) a week")
                    .accessibilityAddTraits(pace == kg ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: pace)
            Text(paceNote(direction: direction)).font(.roboto(.footnote)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func paceNote(direction: Double) -> String {
        let daily = (pace * 1100).rounded().formatted()
        let base = direction < 0 ? String(localized: "About \(daily) Cal a day under maintenance.")
                                 : String(localized: "About \(daily) Cal a day over maintenance.")
        guard pace >= 1 else { return base }
        return base + " " + (direction < 0 ? String(localized: "That’s fast, and best if you have a fair bit to lose.")
                                           : String(localized: "At this pace a lot of the gain will be fat."))
    }

    private func toggle(_ option: Goal) {
        if goals.contains(option) { goals.remove(option); return }
        if option == .maintain { goals = [.maintain] } else { goals.remove(.maintain); goals.insert(option) }
    }

    private var goalSummary: String {
        if goals == [.lose, .gain] { return String(localized: "Lose fat, build muscle") }
        switch goals.first {
        case .lose: return String(localized: "Lose fat")
        case .gain: return String(localized: "Build muscle")
        default: return String(localized: "Stay where I am")
        }
    }

    private var eatOutStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("How often do you eat out?", "Takeaway, drive-thru, delivery, the work café. It all counts.")
            ForEach(EatOut.allCases) { option in
                ChoiceRow(selected: eatOut == option, symbol: nil) {
                    Text(option.title).font(.roboto(.headline))
                } action: { withAnimation(motion) { eatOut = option } }
            }
        }
    }

    private var snagStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("What gets in the way?", "Pick any that sound like you.")
            ForEach(Snag.allCases) { option in
                ChoiceRow(selected: snags.contains(option), symbol: nil, multiple: true) {
                    Text(option.title).font(.roboto(.headline))
                } action: {
                    withAnimation(motion) { if snags.contains(option) { snags.remove(option) } else { snags.insert(option) } }
                }
            }
        }
    }

    private var countryStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Where do you eat?", "Menus differ by country. Pick yours and we’ll load them.")
            let suggested = MenuRegion.suggested
            ForEach([suggested] + MenuRegion.allCases.filter { $0 != suggested }) { region in
                ChoiceRow(selected: false, symbol: region == suggested ? "location.fill" : nil, navigates: true) {
                    HStack {
                        Text(region.name).font(.roboto(.headline))
                        if region == suggested { Text("Suggested").font(.roboto(.caption, weight: .medium)).foregroundStyle(.secondary) }
                    }
                } action: {
                    if AppServices.useRegion(region) { next() } else { countryFailed = true }
                }
            }
        }
    }

    @ViewBuilder private var quizStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Quick test", systemImage: "timer")
                .font(.roboto(.subheadline, weight: .bold)).textCase(.uppercase).tracking(1.5)
                .foregroundStyle(.tint)
            // The question is the point of this screen, so it gets the headline, not a grey subtitle.
            Text("How many calories do you reckon are in this?")
                .font(.display(.largeTitle)).balanced()
                .fixedSize(horizontal: false, vertical: true)
        }
        if let meal = quizMeal {
            quizBoard(meal)
            if revealed {
                quizReveal(meal)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                guessCard
                    .transition(.opacity)
            }
        }
    }

    private static let guessRange = 100.0...1600.0

    /// The meal on a cutting board, with a price-tag style calorie slot that stays hidden until the reveal.
    private func quizBoard(_ meal: Food) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("ON THE BOARD").font(.roboto(.caption, weight: .bold)).tracking(2)
                Spacer()
                Text(store.chainName(meal.chain)).font(.roboto(.subheadline, weight: .semibold))
            }
            Text(meal.name)
                .font(.display(size: 46)).minimumScaleFactor(0.6)
                .multilineTextAlignment(.center).balanced()
                .padding(.top, 22).padding(.bottom, 18)
            HStack(alignment: .center) {
                Text(meal.serve.isEmpty ? " " : meal.serve).font(.roboto(.subheadline))
                Spacer()
                Group {
                    if revealed {
                        CountingNumber(meal.cal) { String(localized: "\($0.number) Cal") }
                    } else {
                        Text("??? Cal")
                    }
                }
                .font(.roboto(.headline, weight: .black)).monospacedDigit()
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color(red: 0.23, green: 0.17, blue: 0.10).opacity(revealed ? 1 : 0.12)))
                .foregroundStyle(revealed ? Color(red: 0.96, green: 0.92, blue: 0.85) : Color(red: 0.23, green: 0.17, blue: 0.10))
            }
        }
        .foregroundStyle(Color(red: 0.23, green: 0.17, blue: 0.10))
        .padding(.horizontal, 24).padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .background { CuttingBoard() }
        .rotationEffect(.degrees(reduceMotion ? 0 : -1.5))
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private var guessCard: some View {
        VStack(spacing: 6) {
            Text("YOUR GUESS").font(.roboto(.caption, weight: .bold)).tracking(2).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Int(guess).formatted()).font(.display(size: 84)).monospacedDigit()
                    .contentTransition(.numericText(value: guess))
                Text("CAL").font(.display(size: 32)).foregroundStyle(.secondary)
            }
            .animation(.snappy, value: guess)
            Slider(value: $guess, in: Self.guessRange, step: 25)
                .accessibilityLabel("Your calorie guess").accessibilityValue("\(Int(guess)) calories")
                .sensoryFeedback(.selection, trigger: Int(guess) / 100)
            HStack {
                Text(Int(Self.guessRange.lowerBound).formatted())
                Spacer()
                Text(Int(Self.guessRange.upperBound).formatted())
            }
            .font(.roboto(.caption, weight: .medium)).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 22).fill(.background.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.secondary.opacity(0.2)))
    }

    private func quizReveal(_ meal: Food) -> some View {
        let gap = meal.cal - guess
        let close = abs(gap) <= 50
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: close ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.roboto(.title3, weight: .bold))
                    .foregroundStyle(close ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.orange))
                Text(close ? "Within 50. Nice."
                     : gap > 0 ? "\(Int(abs(gap).rounded())) Cal too low."
                     : "\(Int(abs(gap).rounded())) Cal too high.")
                    .font(.display(size: 38))
            }
            GuessScale(range: Self.guessRange, guess: guess, actual: meal.cal)
            if close {
                Text("Most people miss by 200 or more.").font(.roboto(.callout)).foregroundStyle(.secondary)
            } else if let eatOut, gap > 50 {
                Text("Miss by that \(eatOut.rawValue) times a week and it’s about **\(Int((gap * Double(eatOut.rawValue)).rounded())) calories** you never counted.")
                    .font(.roboto(.callout)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Leanrrr has the real numbers for every item, so you never have to guess.")
                    .font(.roboto(.callout)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(.background.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.secondary.opacity(0.2)))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var planStep: some View {
        title("Your plan is ready.")
        VStack(alignment: .leading, spacing: 16) {
            Text("LEANRRR PLAN").font(.roboto(.caption, weight: .bold)).tracking(2)
            PlanLine(label: "Goal", value: Text(goalSummary))
            if let direction = paceDirection {
                PlanLine(label: "Pace", value: Text(direction < 0 ? "Lose \(paceText(pace)) a week" : "Gain \(paceText(pace)) a week"))
            }
            PlanLine(label: "Eating out", value: eatOut.map { Text($0.title) } ?? Text("Sometimes"))
            Divider().overlay(Color.brown.opacity(0.3))
            VStack(alignment: .leading, spacing: 10) {
                ForEach(planPoints, id: \.self) { point in
                    Label { Text(point) } icon: { Image(systemName: "checkmark").font(.roboto(.subheadline, weight: .bold)) }
                }
            }
        }
        .foregroundStyle(Color(red: 0.23, green: 0.17, blue: 0.10))
        .padding(24).frame(maxWidth: .infinity, alignment: .leading)
        .background { CuttingBoard() }

        Button { estimatingTargets = true } label: {
            Label(targetsSet ? "Targets set. Change them" : "Work out my calorie target", systemImage: "target")
                .frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.bordered).controlSize(.large)
        Text("Uses your age, height, weight and activity. Optional.").font(.roboto(.caption)).foregroundStyle(.secondary)
    }

    private var planPoints: [String] {
        var points: [String] = []
        if let direction = paceDirection {
            let daily = (pace * 1100).rounded().formatted()
            points.append(direction < 0 ? String(localized: "A daily target about \(daily) Cal under maintenance")
                                        : String(localized: "A daily target about \(daily) Cal over maintenance"))
        }
        if goals == [.lose, .gain] {
            points.append(String(localized: "High-protein orders that still fit your calories"))
        } else if goals.contains(.lose) {
            points.append(String(localized: "Lower-calorie swaps at the places you already go"))
        } else if goals.contains(.gain) {
            points.append(String(localized: "The highest-protein order at every chain"))
        } else {
            points.append(String(localized: "Meals that fit your day before you order"))
        }
        if snags.contains(.guessing) || snags.contains(.unknown) { points.append(String(localized: "Real menu numbers, no more guessing")) }
        if snags.contains(.protein) { points.append(String(localized: "A protein score on everything you log")) }
        if snags.contains(.late) { points.append(String(localized: "Plan tomorrow tonight, tick it off later")) }
        if snags.contains(.social) { points.append(String(localized: "Scan any menu when you’re out with friends")) }
        points.append(String(localized: "Weekly review of how you went"))
        return points
    }

    private var accessStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Two quick things.", "Both are optional, and you can turn them on later in Settings.")
            AccessRow(symbol: "location.fill", title: "Find food near you",
                      detail: "Closest restaurants on the map. Only while Leanrrr is open.",
                      done: location.status != .notDetermined) { location.request() }
            if health.isAvailable {
                AccessRow(symbol: "heart.fill", title: "Connect Apple Health",
                          detail: "Save what you log, and bring in weight and active energy.",
                          done: health.enabled) { Task { _ = await health.connect() } }
            }
        }
    }
}

// MARK: - Hard paywall

/// The paywall at the end of the first run. There's no close button: the app opens once Even Leanrrr is active.
/// Apple requires the price, period, auto-renewal terms, Restore, Terms and Privacy on screen, all of which are here.
struct HardPaywallView: View {
    var unlocked: () -> Void
    private let purchases = Purchases.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var products: [String: Product] = [:]
    /// The plans this Apple Account can still start a free week on. Someone who has had the trial before can't, and
    /// must never be told it's free. Filled in by `load()`; DEBUG fills all three when the store can't be reached.
    @State private var trialPlans: Set<String> = []
    /// Set once the paywall has handed over, so the onChange and a restore can't both finish onboarding.
    @State private var finished = false
    @State private var selected = PremiumAccess.yearly
    @State private var buying = false
    @State private var redeeming = false
    @State private var legal: LegalDocumentView.Document?
    @State private var problem: String?

    private var product: Product? { products[selected] }
    private var isLifetime: Bool { selected == PremiumAccess.lifetime }
    private var hasTrial: Bool { !isLifetime && trialPlans.contains(selected) }
    private func freeWeek(_ id: String) -> Bool { trialPlans.contains(id) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("EVEN LEANRRR").font(.roboto(.caption, weight: .bold)).tracking(2).foregroundStyle(.tint)
                        Text(hasTrial ? "Try it free for a week." : isLifetime ? "Yours for good." : "Unlock Even Leanrrr.")
                            .font(.display(size: 52)).fixedSize(horizontal: false, vertical: true)
                    }
                    if hasTrial { timeline } else if isLifetime { lifetimeNote } else { subscriptionNote }
                    plans
                    features
                }
                .padding(.horizontal, 24).padding(.top, 36).padding(.bottom, 16)
                .frame(maxWidth: 600).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            buyBar
        }
        .background { LeanrBackground() }
        .font(.roboto())
        .interactiveDismissDisabled()
        // Someone who already has Even Leanrrr (a reinstall, a family member's plan) goes straight through; the change
        // alone wouldn't fire, since it was already true when the paywall appeared.
        .task { leaveIfUnlocked(); await load() }
        .onChange(of: purchases.isUnlocked) { leaveIfUnlocked() }
        .offerCodeRedemption(isPresented: $redeeming) { _ in
            Task { await purchases.refresh(); await RevenueCatLink.sync(); leaveIfUnlocked() }
        }
        .sheet(item: $legal) { document in NavigationStack { LegalDocumentView(document: document) } }
        .alert("Couldn’t complete that", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    /// Today, the reminder, then the first charge, so nobody is surprised by the bill.
    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            TimelineRow(symbol: "lock.open.fill", title: "Today", detail: "Everything unlocks. Scan menus, plan ahead, all of it.", last: false, filled: true)
            TimelineRow(symbol: "bell.fill", title: "Day 5", detail: "We send you a reminder that the trial is ending.", last: false, filled: false)
            TimelineRow(symbol: "creditcard.fill", title: "Day 7",
                        detail: "You’re charged \(priceText(selected)) unless you cancel before.", last: true, filled: false)
        }
    }

    private var lifetimeNote: some View {
        Text("Pay once, keep Even Leanrrr forever. No subscription, no renewals.")
            .font(.roboto(.headline)).foregroundStyle(.secondary)
    }

    /// For someone who's had the free week before: the plan starts, and is charged, today.
    private var subscriptionNote: some View {
        Text("Everything unlocks today. You’re charged \(priceText(selected)) now, and it renews until you cancel.")
            .font(.roboto(.headline)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var plans: some View {
        VStack(spacing: 10) {
            PlanCard(selected: selected == PremiumAccess.yearly, title: "Yearly", price: priceText(PremiumAccess.yearly),
                     note: perWeek(PremiumAccess.yearly).map {
                         freeWeek(PremiumAccess.yearly) ? String(localized: "\($0) a week · 1 week free") : String(localized: "\($0) a week")
                     }, badge: "Best value") {
                selected = PremiumAccess.yearly
            }
            HStack(spacing: 10) {
                PlanCard(selected: selected == PremiumAccess.monthly, title: "Monthly", price: priceText(PremiumAccess.monthly),
                         note: freeWeek(PremiumAccess.monthly) ? String(localized: "1 week free") : String(localized: "Renews monthly"),
                         badge: nil, compact: true) { selected = PremiumAccess.monthly }
                PlanCard(selected: selected == PremiumAccess.weekly, title: "Weekly", price: priceText(PremiumAccess.weekly),
                         note: freeWeek(PremiumAccess.weekly) ? String(localized: "1 week free") : String(localized: "Renews weekly"),
                         badge: nil, compact: true) { selected = PremiumAccess.weekly }
            }
            PlanCard(selected: isLifetime, title: "Lifetime", price: priceText(PremiumAccess.lifetime),
                     note: String(localized: "One payment, never renews"), badge: nil) { selected = PremiumAccess.lifetime }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: selected)
    }

    /// Only what Even Leanrrr adds, from the same list as the Premium screen, so the two always agree.
    private var features: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("WHAT EVEN LEANRRR ADDS").font(.roboto(.caption, weight: .bold)).tracking(2).foregroundStyle(.secondary)
            ForEach(PremiumFeatures.all, id: \.title) { feature in
                Label { Text(feature.title).font(.roboto(.subheadline, weight: .medium)) } icon: {
                    Image(systemName: feature.symbol).foregroundStyle(.tint).frame(width: 28)
                }
            }
        }
    }

    private var buyBar: some View {
        VStack(spacing: 10) {
            Button { Task { await buy() } } label: {
                ZStack {
                    Text(hasTrial ? "Start my free week" : isLifetime ? "Buy Lifetime" : "Subscribe").opacity(buying ? 0 : 1)
                    if buying { ProgressView() }
                }
                .font(.roboto(.headline, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(buying)
            Text(hasTrial ? "1 week free, then \(priceText(selected)). Renews automatically until cancelled. Cancel any time in Settings at least 24 hours before the trial ends."
                 : isLifetime ? "\(priceText(selected)), charged once."
                 : "\(priceText(selected)), charged today. Renews automatically until cancelled. Cancel any time in Settings at least 24 hours before it renews.")
                .font(.roboto(.caption2)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Button("Restore") { Task { await restore() } }
                Button("Redeem code") { redeeming = true }
                Button("Terms") { legal = .terms }
                Button("Privacy") { legal = .privacy }
            }
            .font(.roboto(.caption, weight: .medium)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 6)
        .frame(maxWidth: 600)
        .background(.bar)
    }

    // MARK: StoreKit

    private func leaveIfUnlocked() {
        // Premium, not just StoreKit: also lets everyone through while subscriptions are switched off.
        guard Premium.isUnlocked, !finished else { return }
        finished = true
        unlocked()
    }

    private func load() async {
        #if DEBUG
        // The simulator often can't reach the store; show the trial layout so it can still be judged.
        trialPlans = [PremiumAccess.yearly, PremiumAccess.monthly, PremiumAccess.weekly]
        #endif
        guard let found = try? await Product.products(for: PremiumAccess.productIDs), !found.isEmpty else {
            RevenueCatLink.note(["paywall_plans": "none loaded"])
            await RevenueCatLink.flush()
            return
        }
        products = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var eligible: Set<String> = []
        for product in found {
            guard let subscription = product.subscription, subscription.introductoryOffer?.paymentMode == .freeTrial,
                  await subscription.isEligibleForIntroOffer else { continue }
            eligible.insert(product.id)
        }
        trialPlans = eligible
        RevenueCatLink.note(["paywall_plans": "\(found.count) loaded, \(eligible.count) with free week"])
        await RevenueCatLink.flush()
        #if DEBUG
        // `-demoNoTrial` shows the paywall as someone who's had the free week before sees it.
        if CommandLine.arguments.contains("-demoNoTrial") { trialPlans = [] }
        #endif
    }

    /// The App Store price with its period ("A$35.00/year"). Falls back to the StoreKit config prices in DEBUG
    /// when the simulator can't reach the store, so the layout can still be judged.
    private func priceText(_ id: String) -> String {
        if let product = products[id] {
            guard let period = product.subscription?.subscriptionPeriod else { return product.displayPrice }
            // StoreKit can report a week as 7 days.
            let weekly = period.unit == .week || (period.unit == .day && period.value == 7)
            let unit: String = switch period.unit {
            case _ where weekly: String(localized: "week")
            case .year: String(localized: "year"); case .month: String(localized: "month")
            case .day: String(localized: "day"); default: ""
            }
            return "\(product.displayPrice)/\(unit)"
        }
        #if DEBUG
        return [PremiumAccess.yearly: "A$35.00/year", PremiumAccess.monthly: "A$10.00/month",
                PremiumAccess.weekly: "A$5.00/week", PremiumAccess.lifetime: "A$60.00"][id] ?? "—"
        #else
        return "—"
        #endif
    }

    private func perWeek(_ id: String) -> String? {
        if let product = products[id] {
            return (product.price / 52).formatted(product.priceFormatStyle)
        }
        #if DEBUG
        return "A$0.67"
        #else
        return nil
        #endif
    }

    /// "yearly" from "….premium.yearly", for the RevenueCat notes.
    private func planName(_ id: String) -> String { id.split(separator: ".").last.map(String.init) ?? id }

    private func buy() async {
        guard let product else {
            RevenueCatLink.note(["paywall_tap": planName(selected), "paywall_result": "store not answering"])
            problem = String(localized: "The App Store isn’t answering right now. Check your connection and try again.")
            return
        }
        // Taken before the purchase sheet, in case the selection changes underneath it.
        let startsTrial = hasTrial
        RevenueCatLink.note(["paywall_tap": planName(product.id) + (startsTrial ? " (free week)" : "")])
        buying = true
        defer { buying = false }
        do {
            let result = try await product.purchase()
            await RevenueCatLink.record(result)
            let outcome = switch result {
            case .success: startsTrial ? "started free week" : "purchased"
            case .userCancelled: "cancelled"
            case .pending: "pending (Ask to Buy or bank)"
            @unknown default: "unknown"
            }
            RevenueCatLink.note(["paywall_result": outcome])
            if case .success(let verification) = result {
                if case .verified(let transaction) = verification { await transaction.finish() }
                // The timeline promises a day 5 reminder, so ask now; the refresh below books it.
                if startsTrial { _ = await MealReminders.requestPermission() }
                await purchases.refresh()
            }
        } catch {
            RevenueCatLink.note(["paywall_result": "error: " + String(String(describing: error).prefix(120))])
            problem = error.localizedDescription
        }
    }

    private func restore() async {
        do {
            try await purchases.restore()
            RevenueCatLink.note(["paywall_restore": Premium.isUnlocked ? "found" : "nothing found"])
            if Premium.isUnlocked { leaveIfUnlocked() } else { problem = String(localized: "No Even Leanrrr purchase found on this Apple Account.") }
        } catch {
            RevenueCatLink.note(["paywall_restore": "error"])
            problem = error.localizedDescription
        }
    }
}

// MARK: - Pieces

extension LegalDocumentView.Document: Identifiable { var id: String { rawValue } }

/// The welcome card: a meal written up like a docket, with the numbers Leanrrr would show.
private struct OrderTicket: View {
    var meal: Food?
    var chain: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ORDER").font(.roboto(.caption, weight: .bold)).tracking(2)
                Spacer()
                Text(chain ?? "Leanrrr").font(.roboto(.caption, weight: .medium))
            }
            Text(meal?.name ?? "Grilled chicken burger").font(.display(.title)).lineLimit(2)
            HStack(spacing: 0) {
                stat(meal?.cal ?? 520, "", "Cal")
                stat(meal?.p ?? 38, "g", "protein")
                stat(meal?.c ?? 45, "g", "carbs")
                stat(meal?.f ?? 18, "g", "fat")
            }
        }
        .foregroundStyle(Color(red: 0.23, green: 0.17, blue: 0.10))
        .padding(24)
        .background { CuttingBoard() }
        .accessibilityElement(children: .combine)
    }
    private func stat(_ value: Double, _ suffix: String, _ unit: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value.rounded().formatted() + suffix).font(.roboto(.title3, weight: .bold)).monospacedDigit()
            Text(unit).font(.roboto(.caption))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Point: View {
    var symbol: String
    var text: LocalizedStringKey
    var body: some View {
        Label { Text(text).font(.roboto(.subheadline, weight: .medium)) } icon: {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 24)
        }
    }
}

/// One answer on a question screen. Single-choice rows show a ring; multiple-choice rows a box.
/// A line from the lowest to the highest guess, marking where you guessed and where the meal really sits.
private struct GuessScale: View {
    var range: ClosedRange<Double>
    var guess: Double
    var actual: Double
    @State private var shown = false

    private func x(_ value: Double, width: CGFloat) -> CGFloat {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        return CGFloat((clamped - range.lowerBound) / (range.upperBound - range.lowerBound)) * width
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let guessX = x(guess, width: width), actualX = x(shown ? actual : guess, width: width)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15)).frame(height: 6)
                Capsule().fill(Color.orange.opacity(0.45))
                    .frame(width: abs(actualX - guessX), height: 6)
                    .offset(x: min(guessX, actualX))
                marker("You", value: guess, at: guessX, width: width, style: AnyShapeStyle(Color.secondary), above: false)
                marker("Real", value: actual, at: actualX, width: width, style: AnyShapeStyle(.tint), above: true)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 78)
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.15)) { shown = true } }
        .accessibilityHidden(true)
    }

    private func marker(_ label: LocalizedStringKey, value: Double, at x: CGFloat, width: CGFloat, style: AnyShapeStyle, above: Bool) -> some View {
        let tag = VStack(spacing: 0) {
            Text(label).font(.roboto(.caption2, weight: .bold)).textCase(.uppercase).tracking(1)
            Text(Int(value.rounded()).formatted()).font(.roboto(.subheadline, weight: .black)).monospacedDigit()
        }
        .foregroundStyle(style)
        .fixedSize()
        return ZStack {
            Circle().fill(style).frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(.background, lineWidth: 3))
            tag.offset(y: above ? -28 : 28)
        }
        .frame(width: 60)
        .offset(x: x - 30)
    }
}

private struct ChoiceRow<Label: View>: View {
    var selected: Bool
    var symbol: String?
    var multiple = false
    /// Tapping moves straight on, so the row shows a chevron instead of a ring.
    var navigates = false
    @ViewBuilder var label: Label
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let symbol {
                    Image(systemName: symbol).font(.roboto(.headline, weight: .semibold)).frame(width: 36, height: 36)
                        .background(Circle().fill(.tint.opacity(0.12))).foregroundStyle(.tint)
                }
                label.frame(maxWidth: .infinity, alignment: .leading)
                if navigates {
                    Image(systemName: "chevron.right").font(.roboto(.subheadline, weight: .semibold)).foregroundStyle(.secondary)
                } else {
                    Image(systemName: selected ? (multiple ? "checkmark.square.fill" : "checkmark.circle.fill") : (multiple ? "square" : "circle"))
                        .font(.title3).foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.5)))
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16).fill(.background.opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.2)), lineWidth: selected ? 2 : 1))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PlanLine: View {
    var label: LocalizedStringKey
    var value: Text
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.roboto(.subheadline))
            Spacer()
            value.font(.roboto(.headline))
        }
    }
}

private struct AccessRow: View {
    var symbol: String
    var title: LocalizedStringKey
    var detail: LocalizedStringKey
    var done: Bool
    var action: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint).frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.roboto(.headline))
                Text(detail).font(.roboto(.subheadline)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if done {
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.tint).accessibilityLabel("Done")
            } else {
                Button("Allow", action: action).buttonStyle(.bordered).font(.roboto(.subheadline, weight: .semibold))
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(.background.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.2)))
    }
}

private struct TimelineRow: View {
    var symbol: String
    var title: LocalizedStringKey
    var detail: LocalizedStringKey
    var last: Bool
    var filled: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Image(systemName: symbol).font(.roboto(.subheadline, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(filled ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.14))))
                    .foregroundStyle(filled ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                if !last { Rectangle().fill(.tint.opacity(0.25)).frame(width: 2).frame(minHeight: 22) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.roboto(.headline))
                Text(detail).font(.roboto(.subheadline)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6).padding(.bottom, last ? 0 : 14)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PlanCard: View {
    var selected: Bool
    var title: LocalizedStringKey
    var price: String
    var note: String?
    var badge: LocalizedStringKey?
    var compact = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).font(.roboto(.headline))
                    Spacer()
                    if let badge {
                        Text(badge).font(.roboto(.caption2, weight: .bold)).textCase(.uppercase).tracking(1)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(.tint)).foregroundStyle(.white)
                    } else if !compact {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.5)))
                    }
                }
                Text(price).font(.roboto(compact ? .subheadline : .title3, weight: .bold)).monospacedDigit()
                if let note { Text(note).font(.roboto(.caption)).foregroundStyle(.secondary) }
            }
            .padding(compact ? 14 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(selected ? AnyShapeStyle(.tint.opacity(0.08)) : AnyShapeStyle(.background.opacity(0.85))))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.2)), lineWidth: selected ? 2 : 1))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
