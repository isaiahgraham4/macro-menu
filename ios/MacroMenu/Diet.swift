import Foundation

/// What's in a restaurant item, from the restaurant's own words (see `Scripts/diet-info.py`). Nil fields aren't known.
struct DietInfo: Codable, Hashable, Sendable {
    /// The meats in it: beef, pork, chicken, lamb, fish, seafood, gelatine, other. Empty when there's none; nil when not known.
    var meat: [String]?
    /// Allergens the restaurant lists it as containing; nil when it doesn't publish them for this item.
    var al: [String]?
    /// Allergens it may contain.
    var may: [String]?
    /// Allergens the restaurant doesn't say either way for this item, like wheat when it only says "gluten".
    var unk: [String]?
    /// "vegan" or "vegetarian".
    var vg: String?
    /// Where the meat information came from: "ingredients", "description", "name" or "labels", or "curated" for everyday foods.
    var src: String?

    var isVegetarian: Bool { meat?.isEmpty == true }
    var isVegan: Bool { vg == "vegan" }

    /// Everyday foods' own diet data by ID, from `GenericFoods.json`, for copies saved in logs and meals before foods carried it.
    static let everyday: [String: DietInfo] = everyday(from: Bundle.main.url(forResource: "GenericFoods", withExtension: "json"))
    static func everyday(from url: URL?) -> [String: DietInfo] {
        guard let url, let data = try? Data(contentsOf: url), let foods = try? JSONDecoder().decode([Food].self, from: data) else { return [:] }
        return Dictionary(foods.compactMap { food in food.diet.map { (food.id, $0) } }) { a, _ in a }
    }

    /// The fallback for an everyday food without its own diet data (each one in `GenericFoods.json` has it), from the name.
    /// A name with no allergen word only counts as allergen-free when it's a plain single food ("Banana", "Brown rice, cooked");
    /// anything else ("Falafel", "Chicken tenders") has unknown allergens, so it's left out when one is avoided.
    static func guess(_ name: String) -> DietInfo {
        let lower = name.lowercased()
        let meat = DietOption.meatWords.filter { lower.range(of: $0.value, options: .regularExpression) != nil }.map(\.key).sorted()
        let al = DietOption.allergenWords.filter { lower.range(of: $0.value, options: .regularExpression) != nil }.map(\.key).sorted()
        let plain = lower.range(of: DietOption.plainFoods, options: .regularExpression) != nil
        let animal = lower.range(of: #"honey|\bmilk|cheese|yog|butter|cream|egg|whey"#, options: .regularExpression) != nil
        return DietInfo(meat: meat, al: al.isEmpty && !plain ? nil : al, vg: meat.isEmpty ? (animal ? "vegetarian" : "vegan") : nil, src: "name")
    }
}

enum DietOption: String, CaseIterable, Identifiable, Sendable {
    case vegetarian, vegan, noBeef = "nobeef", noPork = "nopork"
    case gluten, wheat, milk, egg, soy, sesame, peanut, treenut, fish, shellfish, lupin, sulphites
    var id: String { rawValue }

    static let meatOptions: [DietOption] = [.vegetarian, .vegan, .noBeef, .noPork]
    static let allergenOptions: [DietOption] = [.gluten, .wheat, .milk, .egg, .soy, .sesame, .peanut, .treenut, .fish, .shellfish, .lupin, .sulphites]
    var isAllergen: Bool { DietOption.allergenOptions.contains(self) }
    static let allergenKeys = Set(allergenOptions.map(\.rawValue))

    var title: String {
        switch self {
        case .vegetarian: String(localized: "Vegetarian")
        case .vegan: String(localized: "Vegan")
        case .noBeef: String(localized: "No beef")
        case .noPork: String(localized: "No pork")
        case .gluten: String(localized: "Gluten")
        case .wheat: String(localized: "Wheat")
        case .milk: String(localized: "Milk")
        case .egg: String(localized: "Eggs")
        case .soy: String(localized: "Soy")
        case .sesame: String(localized: "Sesame")
        case .peanut: String(localized: "Peanuts")
        case .treenut: String(localized: "Tree nuts")
        case .fish: String(localized: "Fish")
        case .shellfish: String(localized: "Shellfish")
        case .lupin: String(localized: "Lupin")
        case .sulphites: String(localized: "Sulphites")
        }
    }
    /// Short words for a summary: "Vegetarian · No gluten".
    var short: String { isAllergen ? String(localized: "No \(title.lowercased())", comment: "Diet summary, e.g. No gluten") : title }

    /// An allergen's name in a sentence: "Contains gluten, milk".
    static func allergenName(_ key: String) -> String { DietOption(rawValue: key)?.title.lowercased() ?? key }

    static let meatWords: [String: String] = [
        "beef": #"\bbeef|steak|\bmince|veal|brisket|hamburger|cheeseburger|meatball"#, "pork": #"\bpork|bacon|\bham\b|salami|prosciutto|chorizo|pepperoni|bratwurst|italian sausage"#,
        "chicken": #"chicken|turkey|\bduck"#, "lamb": #"\blamb\b|mutton"#, "fish": DietOption.fishWords,
        "seafood": DietOption.shellfishWords, "gelatine": #"gelatin|jelly"#, "other": #"\bmeat\b|sausage|wonton|egg rolls?\b"#,
    ]
    static let fishWords = #"fish|salmon|tuna|\bcod\b|sardine|anchov|barramundi|snapper|trout|tilapia|mackerel|sea bass|flounder|\bsole\b"#
    static let shellfishWords = #"prawn|shrimp|crab|lobster|oyster|mussel|scallop|squid|calamari|octopus"#
    /// Plain single foods with no allergens, named only with how they're prepared: "Banana", "Chicken breast, cooked".
    static let plainFoods = #"^(banana|apple|orange|mandarin|pear|strawberries|blueberries|raspberries|blackberries|grapes|watermelon|rockmelon|honeydew melon|pineapple|mango|avocado|kiwifruit|peach|plum|cherries|lemon|lime|apricot|nectarine|papaya|passionfruit|grapefruit|figs|pomegranate|lychees|broccoli|carrot|spinach|cos lettuce|iceberg lettuce|green leaf lettuce|tomato|cucumber|onion|red capsicum|green capsicum|mushrooms|corn|sweet corn|peas|green beans|cauliflower|zucchini|cabbage|red cabbage|pumpkin|butternut pumpkin|asparagus|kale|celery|beetroot|eggplant|garlic|ginger|red chilli|potato|sweet potato|bok choy|brussels sprouts|snow peas|bean sprouts|leek|spring onion|rocket|radish|silverbeet|parsnip|white rice|brown rice|wild rice|quinoa|chicken breast|chicken thigh|chicken drumstick|chicken mince|turkey breast|turkey mince|beef mince|sirloin steak|eye fillet|pork tenderloin|pork chop|pork mince|pork belly|lamb loin|lamb mince|black beans|kidney beans|chickpeas|lentils|red lentils|cannellini beans|pinto beans|navy beans|lima beans|olive oil|canola oil|coconut oil|avocado oil|sugar|brown sugar|maple syrup|black coffee|espresso|black tea|green tea|coconut water)(, (raw|cooked|boiled|baked|roasted|fresh|canned|lean|uncooked|\d+% fat))*$"#
    static let allergenWords: [String: String] = [
        "gluten": #"bread|wheat|pasta|spaghetti|noodle|flour|toast|cereal|\boats?\b|barley|\brye\b|beer|biscuit|cake|cracker|muffin|pizza|couscous|bagel|croissant|tortilla|wrap|weet|bran|crumpet|pastry|pie\b"#,
        "milk": #"\bmilk|cheese|yog|butter|cream|latte|cappuccino|flat white|whey|custard|ice cream|ricotta|feta|mozzarella|parmesan"#,
        "wheat": #"bread|wheat|pasta|spaghetti|noodle|flour|toast|cereal|\boats?\b|biscuit|cake|cracker|muffin|pizza|couscous|bagel|croissant|tortilla|wrap|weet|bran|crumpet|pastry|pie\b|semolina|spelt"#,
        "egg": #"\beggs?\b|mayo|omelette|frittata"#, "soy": #"\bsoy|tofu|edamame|tempeh|miso"#, "sesame": #"sesame|tahini|hummus"#,
        "peanut": #"peanut"#, "treenut": #"almond|cashew|walnut|pecan|pistachio|hazelnut|macadamia|brazil nut|\bnuts?\b"#,
        "fish": fishWords, "shellfish": shellfishWords, "lupin": #"lupin"#,
        // Sulphites keep dried fruit, wine, cordial and sausages.
        "sulphites": #"\bwine|beer|cider|dried|sultana|raisin|prune|cordial|sausage|\bham\b|salami|vinegar|pickle"#,
    ]
}

/// The dietary needs set on Find, which leave items out of orders, Best choices, search and suggestions.
/// An item is only offered when the restaurant's own words show it fits; anything unknown is left out.
struct DietFilter: Equatable, Hashable, Sendable {
    var options: Set<DietOption> = []
    static let storageKey = "diet.filter"

    init(options: Set<DietOption> = []) { self.options = options }
    init(raw: String) { options = Set(raw.split(separator: ",").compactMap { DietOption(rawValue: String($0)) }) }
    var raw: String { options.map(\.rawValue).sorted().joined(separator: ",") }
    /// What's set on this device.
    static var saved: DietFilter { DietFilter(raw: UserDefaults.standard.string(forKey: storageKey) ?? "") }

    var isEmpty: Bool { options.isEmpty }
    var allergens: Set<String> { Set(options.filter(\.isAllergen).map(\.rawValue)) }
    /// "Vegetarian · No gluten", in the order the options are listed.
    var summary: String {
        // Vegan covers vegetarian, and either covers no beef and no pork.
        var shown = options
        if shown.contains(.vegan) { shown.remove(.vegetarian) }
        if shown.contains(.vegan) || shown.contains(.vegetarian) { shown.subtract([.noBeef, .noPork]) }
        return DietOption.allCases.filter(shown.contains).map(\.short).joined(separator: " · ")
    }

    /// Whether an item fits. Your own foods always do: you know what's in them.
    func allows(_ food: Food) -> Bool {
        guard !isEmpty, food.chain != "mine" else { return true }
        guard let info = food.isEveryday ? food.diet ?? DietInfo.everyday[food.id] ?? DietInfo.guess(food.name) : food.diet else { return false }
        if options.contains(where: { !$0.isAllergen }) {
            guard let meat = info.meat else { return false }
            if options.contains(.vegetarian) && !meat.isEmpty { return false }
            if options.contains(.vegan) && !info.isVegan { return false }
            // Gelatine is made from pork or beef, so it counts against both.
            if options.contains(.noBeef) && (meat.contains("beef") || meat.contains("gelatine")) { return false }
            if options.contains(.noPork) && (meat.contains("pork") || meat.contains("gelatine")) { return false }
        }
        let avoid = allergens
        if !avoid.isEmpty {
            // "May contain" counts too: someone avoiding an allergen can't take that chance.
            guard let al = info.al else { return false }
            // So does one it doesn't say either way about.
            let listed = Set(al + (info.may ?? []) + (info.unk ?? []))
            // An allergen named some other way ("macadamia" in an older downloaded menu) can't be shown to fit, so the item is left out.
            guard listed.isSubset(of: DietOption.allergenKeys) else { return false }
            if !avoid.isDisjoint(with: listed) { return false }
            // Wheat is gluten too, wherever a menu says so without saying gluten.
            if avoid.contains("gluten") && (al.contains("wheat") || info.may?.contains("wheat") == true) { return false }
        }
        return true
    }
}

extension String {
    /// "KFC's", but "Nando's" and "McDonald's" stay as they are. Only English adds the "'s": other languages' sentences
    /// are translated around the plain name ("les propres données de KFC").
    var possessive: String {
        guard Bundle.main.preferredLocalizations.first?.hasPrefix("en") ?? true else { return self }
        return hasSuffix("'s") || hasSuffix("’s") ? self : self + "'s"
    }
}
