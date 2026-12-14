import SwiftUI
import FoundationModels
import NaturalLanguage
@preconcurrency import Translation

/// Type or dictate what you ate ("two eggs, toast with butter and a flat white"); Leanr finds each food in its own data
/// and you check them before logging. Apple Intelligence reads the words where the iPhone has it, and Leanr's own
/// reading does everywhere else. Words in another language are read by Apple Intelligence as they are, or else translated
/// into English on the iPhone first, since Leanr's foods have English names. Nothing typed leaves the iPhone.
struct MealTextView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let mealTime: MealTime
    /// Logs the chosen portions under one name; false if it couldn't be saved.
    let log: (_ portions: [Portion], _ name: String) -> Bool
    /// The button's wording, e.g. "Log" or "Plan".
    var verb = String(localized: "Log")

    @State private var text = ""
    @State private var rows: [FoodMatchRow] = []
    @State private var reading = false
    @State private var read = false
    @State private var failed = false
    /// Apple Intelligence read the foods shown, so they carry the AI label.
    @State private var byAI = false
    @State private var translator = MealTranslator()
    @FocusState private var typing: Bool

    private var portions: [Portion] { rows.compactMap(\.portion) }

    var body: some View {
        LeanrList {
            Section {
                TextField("Two eggs, toast with butter and a flat white", text: $text, axis: .vertical)
                    .lineLimit(3...8).focused($typing).submitLabel(.done)
                    .onSubmit { find() }
                Button { find() } label: {
                    if reading { ProgressView("Reading…").frame(maxWidth: .infinity) } else { Text("Find these foods").frame(maxWidth: .infinity) }
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || reading)
            } footer: {
                if MealWords.isAvailable || AILabelDemo.on {
                    Text("Type it, or tap the microphone on the keyboard and say it. Name a restaurant (\"from KFC\") to look there first. Apple Intelligence, the AI on your iPhone, reads the words, and nothing is sent anywhere.")
                } else {
                    Text("Type it, or tap the microphone on the keyboard and say it. Name a restaurant (\"from KFC\") to look there first. Your iPhone reads the words, and nothing is sent anywhere.")
                }
            }
            if read && rows.isEmpty {
                Section { Text("No foods found in that. Try naming each food, like \"chicken breast, rice and broccoli\".").foregroundStyle(.secondary) }
            }
            if byAI && !rows.isEmpty {
                Section { AINote(text: String(localized: "Check each food before logging.")) }
            }
            FoodMatchSections(rows: $rows)
            if !portions.isEmpty {
                Section("Meal totals") { NutritionView(total: Nutrition(portions), details: false) }
            }
        }
        .navigationTitle("Describe your meal").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .safeAreaInset(edge: .bottom) {
            if !portions.isEmpty && !typing {
                BottomActionBar {
                    Button {
                        if log(portions, portions.map(\.food.name).joined(separator: " + ")) { dismiss() } else { failed = true }
                    } label: {
                        Text("\(verb) \(portions.count) to \(mealTime.title) · \(Nutrition(portions).cal.rounded().number) Cal").frame(maxWidth: .infinity)
                    }.disabled(!portions.allSatisfy(\.isValid))
                }
            }
        }
        .onAppear { typing = rows.isEmpty }
        .mealTranslation(translator)
        .alert("Couldn’t save that", isPresented: $failed) { Button("OK", role: .cancel) {} } message: {
            Text("Your data was not changed. Check available storage and try again.")
        }
    }

    private func find() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !reading else { return }
        typing = false; reading = true
        let foods = store.foods, names = store.chainNames
        Task {
            let (phrases, readByAI) = await MealWords.reading(words, foods: foods, translator: translator)
            let found = await Task.detached(priority: .userInitiated) {
                phrases.map { phrase in
                    FoodMatchRow.make(phrase, title: phrase.original.isEmpty ? phrase.name : phrase.original, in: foods, chainNames: names)
                }
            }.value
            rows = found; byAI = readByAI || AILabelDemo.on; read = true; reading = false
        }
    }
}

/// Which language a meal was described in, when it isn't English.
enum MealLanguage {
    static let english = Locale.Language(identifier: "en")

    /// The language of the words, or nil for English. Chinese and Hindi are told by their script. Words in Latin letters
    /// are English unless they read as the app's own language, or very clearly as another, so "big mac" or "flat white"
    /// never asks to download a translation.
    static func other(in text: String) -> Locale.Language? {
        if text.unicodeScalars.contains(where: { (0x0900...0x097F).contains($0.value) }) { return Locale.Language(identifier: "hi") }
        if text.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }) {
            return Locale.Language(identifier: "zh-Hans")
        }
        let app = Bundle.main.preferredLocalizations.first.map { Locale.Language(identifier: $0) }
        let recognizer = NLLanguageRecognizer()
        if let app, let appCode = app.languageCode?.identifier, appCode != "en" {
            recognizer.languageConstraints = [.english, NLLanguage(appCode)]
            recognizer.processString(text)
            let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
            return (hypotheses[NLLanguage(appCode)] ?? 0) > (hypotheses[.english] ?? 0) ? app : nil
        }
        guard text.split(separator: " ").count >= 3 else { return nil }
        recognizer.processString(text)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first,
              language != .english, language != .undetermined, confidence > 0.9 else { return nil }
        return Locale.Language(identifier: language.rawValue)
    }

    /// Whether the iPhone can translate from it into English, with the language downloaded or able to be.
    static func canTranslate(from language: Locale.Language) async -> Bool {
        let status = await LanguageAvailability().status(from: language, to: english)
        return status != .unsupported
    }
}

/// Translates words into English on the iPhone, through the view that holds it: `.mealTranslation(translator)`. The first
/// time, iOS may ask to download the language; if that's declined or fails, the answer is nil.
@Observable @MainActor final class MealTranslator {
    private(set) var configuration: TranslationSession.Configuration?
    @ObservationIgnored private(set) var words = ""
    @ObservationIgnored private var waiting: CheckedContinuation<String?, Never>?

    func english(_ words: String, from language: Locale.Language) async -> String? {
        waiting?.resume(returning: nil)
        return await withCheckedContinuation { continuation in
            waiting = continuation; self.words = words
            if configuration?.source == language { configuration?.invalidate() } else { configuration = .init(source: language, target: MealLanguage.english) }
        }
    }

    /// Hands back the translation of `words`, or nil.
    func finish(_ english: String?) {
        waiting?.resume(returning: english); waiting = nil
    }
}

extension View {
    /// Lets `translator` translate, with the session iOS gives this view.
    func mealTranslation(_ translator: MealTranslator) -> some View {
        translationTask(translator.configuration) { session in
            let english = try? await session.translate(translator.words).targetText
            translator.finish(english)
        }
    }
}

/// Apple Intelligence's reading of a meal in words. Empty when the iPhone doesn't have it or it can't answer, and then
/// Leanr's own reading is used.
enum MealWords {
    static var isAvailable: Bool {
        guard #available(iOS 26.0, *) else { return false }
        return SystemLanguageModel.default.isAvailable
    }

    /// `otherLanguage`: the words aren't English, so the foods are translated as they're read.
    static func read(_ text: String, otherLanguage: Bool = false) async -> [FoodPhrase] {
        guard isAvailable, #available(iOS 26.0, *) else { return [] }
        return (try? await foods(in: text, otherLanguage: otherLanguage)) ?? []
    }

    /// The foods in a meal described in any language. English is read by Apple Intelligence or Leanr's own reading.
    /// Another language is translated into English on the iPhone first and then read as English: tried on French,
    /// Spanish, Chinese and Hindi meals, that kept amounts and dishes far better than Apple Intelligence reading the
    /// language itself, which is only the fallback when the translation can't be had.
    @MainActor static func phrases(in words: String, foods: [Food], translator: MealTranslator) async -> [FoodPhrase] {
        await reading(words, foods: foods, translator: translator).phrases
    }

    /// The foods, and whether Apple Intelligence read them, so the screen can say they were read by AI.
    @MainActor static func reading(_ words: String, foods: [Food], translator: MealTranslator) async -> (phrases: [FoodPhrase], byAI: Bool) {
        guard let language = MealLanguage.other(in: words) else { return await english(words, foods: foods) }
        if await MealLanguage.canTranslate(from: language), let translated = await translator.english(words, from: language) {
            return await english(translated, foods: foods)
        }
        let read = await read(words, otherLanguage: true)
        return read.isEmpty ? await english(words, foods: foods) : (read, true)
    }

    /// The foods in English words: Apple Intelligence's reading, or Leanr's own, which keeps known dishes like
    /// "fish and chips" whole.
    private static func english(_ words: String, foods: [Food]) async -> (phrases: [FoodPhrase], byAI: Bool) {
        let phrases = await read(words)
        guard phrases.isEmpty else { return (phrases, true) }
        let known = Set(foods.map { " " + FoodSearch.tokens($0.name).filter { !["and", "with", "n"].contains($0) }.joined(separator: " ") + " " })
        return (FoodPhrase.meal(words) { candidate in
            let wanted = " " + FoodSearch.tokens(candidate).filter { !["and", "with", "n"].contains($0) }.joined(separator: " ") + " "
            return known.contains { $0.contains(wanted) }
        }, false)
    }

    @available(iOS 26.0, *)
    @Generable(description: "The foods and drinks someone says they ate")
    struct Described {
        @Guide(description: "Each separate food or drink, in the order mentioned. A dish with a name of its own, like \"fish and chips\" or \"bacon and egg McMuffin\", is one item.", .maximumCount(12))
        var foods: [Item]

        @Generable(description: "One food or drink")
        struct Item {
            @Guide(description: "How much, as said, with its unit: \"2\", \"200 g\", \"1 cup\", \"half\", \"2 slices\". Empty if no amount was said.")
            var amount: String
            @Guide(description: "What it is, in plain words someone would search a food diary for, without the amount or restaurant: \"eggs\", \"toast\", \"flat white\", \"Big Mac\", \"spaghetti bolognese\". Expand slang: \"spag bol\" is \"spaghetti bolognese\".")
            var name: String
            @Guide(description: "The restaurant or brand if one was named for it, like \"McDonald's\" or \"KFC\". Otherwise empty.")
            var brand: String
            @Guide(description: "Up to two other names a nutrition database might list it under.", .maximumCount(2))
            var otherNames: [String]
        }
    }

    @available(iOS 26.0, *)
    static func foods(in text: String, otherLanguage: Bool = false) async throws -> [FoodPhrase] {
        var instructions = """
            You read what someone ate for a food diary and list each food or drink with the amount they said. \
            Only list what they said they ate. Never estimate calories or nutrients, and never add foods they didn't mention.
            """
        // Only for other languages: given to English, these words made it write amounts in the wrong language.
        if otherLanguage {
            instructions += """
                 They wrote in another language. Translate each food faithfully into English, the way an Australian food list \
                names it, and write the amount as a numeral with an English unit. Keep restaurant and menu item names as the \
                restaurant writes them in English, and never swap a food for a different one.
                """
        }
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: "What did they eat? \"\(text)\"", generating: Described.self)
        return response.content.foods.compactMap { item in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, var phrase = FoodPhrase.food("\(item.amount) \(name)") else { return nil }
            let brand = item.brand.trimmingCharacters(in: .whitespacesAndNewlines)
            if !brand.isEmpty { phrase.brand = brand }
            phrase.alternatives = item.otherNames.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            phrase.original = [item.amount, item.name].filter { !$0.isEmpty }.joined(separator: " ") + (brand.isEmpty ? "" : " · \(brand)")
            return phrase
        }
    }
}
