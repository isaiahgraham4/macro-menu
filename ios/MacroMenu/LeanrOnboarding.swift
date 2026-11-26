import SwiftUI

/// A lightweight, deterministic grain drawn at the device's native resolution.
struct CuttingBoard: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 28)
            .fill(Color(red: 0.89, green: 0.77, blue: 0.59).gradient)
            .overlay {
                Canvas { context, size in
                    for line in 0..<32 {
                        var path = Path()
                        let y = CGFloat(line) * size.height / 31
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addCurve(to: CGPoint(x: size.width, y: y + 6),
                                      control1: CGPoint(x: size.width * 0.3, y: y - 9),
                                      control2: CGPoint(x: size.width * 0.7, y: y + 12))
                        context.stroke(path, with: .color(.brown.opacity(line.isMultiple(of: 3) ? 0.13 : 0.06)), lineWidth: 1)
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 28))
            }
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.brown.opacity(0.18), lineWidth: 1).padding(7) }
            .accessibilityHidden(true)
    }
}

/// The surface under every screen: flat order-pad paper with a fine dot grid. The dots are texture only and never carry
/// information; with Increase Contrast on, only the flat colour is left.
struct LeanrBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(PaperTint.storageKey) private var paperRaw = PaperTint.cream.rawValue
    private var dark: Bool { scheme == .dark }
    /// Cream by default, kept in step with the LaunchBackground colour; a colour pack or Settings can tint it.
    private var paper: Color { PaperTint.resolved(paperRaw).color(dark: dark) }
    private var ink: Color { dark ? .white : Color(red: 0.40, green: 0.31, blue: 0.20) }
    /// The gap between dots, in points.
    private static let step = 20.0

    var body: some View {
        ZStack {
            paper
            if contrast != .increased {
                Canvas { context, size in
                    var dots = Path()
                    for x in stride(from: Self.step / 2, through: size.width, by: Self.step) {
                        for y in stride(from: Self.step / 2, through: size.height, by: Self.step) {
                            dots.addEllipse(in: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6))
                        }
                    }
                    context.fill(dots, with: .color(ink.opacity(dark ? 0.13 : 0.16)))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct LeanrOnboarding: View {
    @Environment(AppStore.self) private var store
    @Environment(LocationStore.self) private var location
    @Environment(HealthSync.self) private var health
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var round = 0
    @State private var guess = 600.0
    @State private var revealed = false
    /// The revealed figure counts up from the guess once it's on screen.
    @State private var countingUp = false
    @State private var finished = false
    @State private var guesses: [String: Double] = [:]
    @State private var targetPrompt = false
    @State private var estimatingTargets = false
    @State private var targetSaveFailed = false
    /// After the quiz: 0 targets, 1 location, 2 Apple Health. Steps already answered are skipped.
    @State private var setupStep = 0
    /// Asked first, since the quiz and every menu after it are that country's.
    @State private var countryPicked: Bool
    @State private var countryFailed = false
    var complete: () -> Void
    /// False when the quiz is replayed from Settings, where the country has its own setting.
    init(askCountry: Bool = true, complete: @escaping () -> Void) {
        _countryPicked = State(initialValue: !askCountry)
        self.complete = complete
    }

    private func advance() {
        withAnimation(motion) {
            var next = setupStep + 1
            if next == 1 && location.status != .notDetermined { next += 1 }
            if next == 2 && (health.enabled || !health.isAvailable) { next += 1 }
            if next > 2 { complete() } else { setupStep = next }
        }
    }

    private var meals: [Food] {
        store.region.quiz.compactMap { item in store.catalog.foods.first { $0.id == item.id } }
    }
    private func note(for meal: Food) -> String {
        store.region.quiz.first { $0.id == meal.id }?.note ?? String(localized: "No sides or drink")
    }

    private var countryCard: some View {
        VStack(alignment: .leading, spacing: 22) {
            Image(systemName: "globe").font(.system(size: 48)).foregroundStyle(.tint)
            Text("Where will you be eating?").font(.display()).balanced()
            Text("Leanrrr shows the menus of restaurants in your country. You can change this later in Settings.")
                .foregroundStyle(.secondary)
            let suggested = MenuRegion.suggested
            ForEach([suggested] + MenuRegion.allCases.filter { $0 != suggested }) { region in
                Button {
                    if AppServices.useRegion(region) { withAnimation(motion) { countryPicked = true } } else { countryFailed = true }
                } label: {
                    HStack {
                        Text(region.name).font(.roboto(.headline))
                        Spacer()
                        Image(systemName: "chevron.right").font(.roboto(.subheadline, weight: .semibold))
                    }.padding(.vertical, 8).padding(.horizontal, 4)
                }
                .buttonStyle(.bordered).controlSize(.large)
                .accessibilityHint("Shows \(region.name) restaurant menus")
            }
        }
        .padding(.vertical, 24)
        .alert("Couldn’t load that menu", isPresented: $countryFailed) {
            Button("OK", role: .cancel) {}
        } message: { Text("Try again, or choose another country and change it later in Settings.") }
    }
    private var meal: Food? { meals.indices.contains(round) ? meals[round] : nil }
    private var motion: Animation? { reduceMotion ? nil : .smooth(duration: 0.35) }
    private var answeredMeals: [Food] { meals.filter { guesses[$0.id] != nil } }
    private var guessedTotal: Double { guesses.values.reduce(0, +) }
    private var actualTotal: Double { answeredMeals.reduce(0) { $0 + $1.cal } }
    private var calorieGap: Double { actualTotal - guessedTotal }

    private func setupCard(icon: String, title: LocalizedStringKey, text: LocalizedStringKey, action: LocalizedStringKey, perform: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Image(systemName: icon).font(.system(size: 48)).foregroundStyle(.tint)
            Text(title).font(.display()).balanced()
            Text(text).foregroundStyle(.secondary)
            Button(action: perform) {
                Text(action).frame(maxWidth: .infinity).padding(.vertical, 8)
            }.buttonStyle(.borderedProminent).controlSize(.large)
            Button("Not now", action: advance).frame(maxWidth: .infinity, minHeight: 44)
        }.padding(.vertical, 24)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack {
                    Label("Leanrrr", systemImage: "leaf.fill").font(.display(.title2))
                    Spacer()
                    if countryPicked { Button("Skip") {
                        if targetPrompt { complete() } else { targetPrompt = true }
                    }.foregroundStyle(.secondary).frame(minHeight: 44) }
                }
                if !countryPicked {
                    countryCard
                } else if targetPrompt {
                    HStack(spacing: 6) {
                        ForEach(0..<3) { index in
                            Capsule().fill(index <= setupStep ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.2))).frame(height: 4)
                        }
                    }.accessibilityLabel("Setup step \(setupStep + 1) of 3")
                    if setupStep == 1 {
                        setupCard(icon: "location.fill", title: "Find food near you",
                                  text: "See the closest restaurants on the map and how far away each order is. Leanrrr only uses your location while it’s open, to find nearby restaurants with Apple Maps.",
                                  action: "Allow location") {
                            location.request(); advance()
                        }
                    } else if setupStep == 2 {
                        setupCard(icon: "heart.fill", title: "Connect Apple Health",
                                  text: "Save the food you log to Health, and bring in your weight and active energy for a smarter calorie target. You choose exactly what to share on the next screen.",
                                  action: "Connect Apple Health") {
                            Task { _ = await health.connect(); advance() }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 22) {
                            Image(systemName: "target").font(.system(size: 48)).foregroundStyle(.tint)
                            Text("Want to find your targets?")
                                .font(.display())
                            Text("Estimate your maintenance calories and daily protein, carbs and fat from your age, height, weight and activity level. Choose whether you want to maintain, lose or gain weight.")
                                .foregroundStyle(.secondary)
                            Text("This is optional. You can review the estimate before applying it, and change your targets later in Settings.")
                                .font(.roboto(.subheadline)).foregroundStyle(.secondary)
                            Button { estimatingTargets = true } label: {
                                Text("Find my targets").frame(maxWidth: .infinity).padding(.vertical, 8)
                            }.buttonStyle(.borderedProminent).controlSize(.large)
                            Button("Not now", action: advance)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.padding(.vertical, 24)
                    }
                } else if !finished, let meal {
                    HStack(spacing: 6) {
                        ForEach(meals.indices, id: \.self) { index in
                            Capsule().fill(index <= round ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.2))).frame(height: 4)
                        }
                    }.accessibilityLabel("Question \(round + 1) of \(meals.count)")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Guess the calories").font(.display())
                        Text("How many do you think are in this?").foregroundStyle(.secondary)
                    }
                    VStack(spacing: 16) {
                        HStack {
                            Text("ON THE BOARD").font(.roboto(.caption, weight: .bold)).tracking(2)
                            Spacer()
                            Text(meal.chain == "mcd" ? "Macca’s" : store.chainName(meal.chain)).font(.roboto(.headline))
                        }
                        Image(systemName: "takeoutbag.and.cup.and.straw.fill")
                            .font(.system(size: 60)).padding(.vertical, 8)
                        Text(meal.name).font(.display(.title2)).multilineTextAlignment(.center).balanced()
                        Text(note(for: meal))
                            .font(.roboto(.caption)).multilineTextAlignment(.center)
                        if !meal.serve.isEmpty { Text(meal.serve).font(.roboto(.caption)).multilineTextAlignment(.center) }
                    }
                    .foregroundStyle(Color(red: 0.23, green: 0.17, blue: 0.10))
                    .padding(28).frame(maxWidth: .infinity)
                    .background { CuttingBoard() }
                    .id(round).transition(.opacity)

                    if revealed {
                        VStack(alignment: .leading, spacing: 12) {
                            CountingNumber(countingUp || reduceMotion ? meal.cal : guess) { String(localized: "\($0.number) calories") }
                                .font(.roboto(.largeTitle, weight: .bold))
                                .animation(.easeOut(duration: 1), value: countingUp)
                                .onAppear { countingUp = true }
                            Text(abs(guess - meal.cal) <= 50 ? "Close guess! You were within 50 calories." : "Your guess: \(Int(guess)) Cal · about \(Int(abs(guess - meal.cal).rounded())) Cal away.")
                            Text("Leanrrr shows the calories and protein for each item, so you can compare options and build a meal around them.").foregroundStyle(.secondary)
                            Text("\(meal.p.number) g protein · Bundled \(store.chainName(meal.chain)) \(store.region.menuLabel) menu data. Servings and recipes may vary.").font(.roboto(.caption)).foregroundStyle(.secondary)
                        }.accessibilityElement(children: .combine).accessibilityAddTraits(.updatesFrequently)
                        .transition(.opacity)
                    } else {
                        VStack(spacing: 12) {
                            Text("\(Int(guess)) Cal").font(.roboto(.largeTitle, weight: .bold)).monospacedDigit().contentTransition(.numericText())
                            Slider(value: $guess, in: 100...1600, step: 25)
                                .accessibilityLabel("Your calorie guess").accessibilityValue("\(Int(guess)) calories")
                            HStack { Text("100 Cal"); Spacer(); Text("1,600 Cal") }.font(.roboto(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        withAnimation(motion) {
                            if !revealed { guesses[meal.id] = guess; revealed = true }
                            else if round + 1 < meals.count { round += 1; revealed = false; countingUp = false; guess = 600 }
                            else { finished = true }
                        }
                    } label: {
                        Text(revealed ? (round + 1 < meals.count ? "Try another meal" : "See my total") : "Reveal the calories")
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                } else {
                    VStack(alignment: .leading, spacing: 24) {
                        if !answeredMeals.isEmpty {
                            Text(calorieGap > 0 ? "You guessed low." : calorieGap < 0 ? "You guessed high." : "Spot on.")
                                .font(.display())
                            VStack(alignment: .leading, spacing: 16) {
                                CountingNumber(countingUp || reduceMotion ? abs(calorieGap) : 0) { String(localized: "\($0.number) Cal") }
                                    .font(.roboto(.largeTitle, weight: .bold))
                                    .animation(.easeOut(duration: 1.2), value: countingUp)
                                    .onAppear { countingUp = false; Task { @MainActor in countingUp = true } }
                                Text(calorieGap > 0 ? "more than you guessed" : calorieGap < 0 ? "less than you guessed" : "difference from the menu total")
                                    .font(.roboto(.headline))
                                Divider()
                                LabeledContent("Your guesses", value: String(localized: "\(guessedTotal.number) Cal"))
                                LabeledContent("Menu total", value: String(localized: "\(actualTotal.number) Cal"))
                                Text("Across \(answeredMeals.count) quiz items combined. Overestimates offset underestimates in this total.")
                                    .font(.roboto(.caption))
                            }
                            .foregroundStyle(Color(red: 0.23, green: 0.17, blue: 0.10))
                            .padding(24).frame(maxWidth: .infinity, alignment: .leading)
                            .background { CuttingBoard() }
                            if calorieGap > 0 {
                                Text("If you ate these items and logged your guesses, you’d count \(calorieGap.number) fewer calories than the menu lists. If those guesses brought you to your target, that gap would put you \(calorieGap.number) calories above it across those meals.")
                                Text("Small guessing gaps add up. Leanrrr shows what’s in each meal so you can plan around the real numbers.")
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(calorieGap < 0 ? "Your combined guesses were above the menu total, so you’d have counted more calories than the meals contain. Checking the numbers avoids that." : "You matched the combined menu total. Leanrrr keeps the numbers handy so you don’t need to guess.")
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Know what’s in\nyour favourites.").font(.display())
                        }
                        Label("Compare restaurant meals", systemImage: "magnifyingglass")
                        Label("Build a meal around your targets", systemImage: "fork.knife")
                        Label("Keep track of your day", systemImage: "calendar")
                        Text("Start with the foods you enjoy.").foregroundStyle(.secondary)
                        Button { withAnimation(motion) { targetPrompt = true } } label: { Text("Continue").frame(maxWidth: .infinity).padding(.vertical, 8) }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                    }.padding(.vertical, 24)
                }
            }.padding(24).frame(maxWidth: 600).frame(maxWidth: .infinity)
        }
        .background { LeanrBackground() }
        .font(.roboto())
        .interactiveDismissDisabled()
        .sheet(isPresented: $estimatingTargets) {
            NavigationStack {
                TargetCalculator { values in
                    if store.applyEstimatedTargets(values) {
                        estimatingTargets = false
                        advance()
                    } else { targetSaveFailed = true }
                }
                .alert("Couldn’t save targets", isPresented: $targetSaveFailed) {
                    Button("OK", role: .cancel) {}
                } message: { Text("Your targets haven’t changed. Try again or cancel to skip this step.") }
            }
        }
    }
}
