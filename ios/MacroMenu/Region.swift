import Foundation

/// The country whose restaurant menus Leanr shows, chosen in setup and in Settings. Each has its own bundled menu file;
/// supermarket ready meals and snacks have a file per country (`Scripts/supermarket-foods.py`), and Copycat Kitchen exists only for Australia.
/// Logged meals, saved meals and your own foods are copies, so they're kept whichever country is chosen.
enum MenuRegion: String, CaseIterable, Identifiable, Sendable {
    case australia = "AU"
    case newZealand = "NZ"
    case unitedStates = "US"
    case canada = "CA"
    case unitedKingdom = "GB"
    case southAfrica = "ZA"
    case india = "IN"
    case singapore = "SG"
    case egypt = "EG"

    var id: String { rawValue }
    var name: String {
        switch self {
        case .australia: String(localized: "Australia", comment: "Country name")
        case .newZealand: String(localized: "New Zealand", comment: "Country name")
        case .unitedStates: String(localized: "United States", comment: "Country name")
        case .canada: String(localized: "Canada", comment: "Country name")
        case .unitedKingdom: String(localized: "United Kingdom", comment: "Country name")
        case .southAfrica: String(localized: "South Africa", comment: "Country name")
        case .india: String(localized: "India", comment: "Country name")
        case .singapore: String(localized: "Singapore", comment: "Country name")
        case .egypt: String(localized: "Egypt", comment: "Country name")
        }
    }
    /// Short name for "Bundled … menu data": "Australian", "US".
    var menuLabel: String {
        switch self {
        case .australia: String(localized: "Australian", comment: "Adjective in “Bundled … menu data”, e.g. Australian, US")
        case .newZealand: String(localized: "New Zealand", comment: "Adjective in “Bundled … menu data”, e.g. Australian, US")
        case .unitedStates: String(localized: "US", comment: "Adjective in “Bundled … menu data”, e.g. Australian, US")
        case .canada: String(localized: "Canadian", comment: "Adjective in “Bundled … menu data”, e.g. Australian, US")
        case .unitedKingdom: String(localized: "UK", comment: "Adjective in “Bundled … menu data”, e.g. Australian, US")
        case .southAfrica: String(localized: "South African", comment: "Adjective in “Bundled … menu data”, e.g. Australian, US")
        case .india: String(localized: "Indian", comment: "Adjective in “Bundled … menu data”, e.g. Australian, US")
        case .singapore: String(localized: "Singapore", comment: "Adjective in “Bundled … menu data”, e.g. Australian, US")
        case .egypt: String(localized: "Egyptian", comment: "Adjective in “Bundled … menu data”, e.g. Australian, US")
        }
    }
    /// What this country's chain ids start with ("us-mcd", "ca-mcd"); Australia's ids have none ("mcd").
    var chainPrefix: String {
        switch self {
        case .australia: ""
        case .newZealand: "nz-"
        case .unitedStates: "us-"
        case .canada: "ca-"
        case .unitedKingdom: "uk-"
        case .southAfrica: "za-"
        case .india: "in-"
        case .singapore: "sg-"
        case .egypt: "eg-"
        }
    }
    /// Bundled menu file: `MenuData.json` (`Scripts/export-menu.cjs`), `MenuData-US.json` (`Scripts/us/build-us-menu.py`), or
    /// `MenuData-CA.json`, `-GB`, `-NZ`, `-ZA`, `-IN`, `-SG` and `-EG` (`Scripts/intl/build-intl-menu.py`).
    var menuFile: String { self == .australia ? "MenuData" : "MenuData-\(rawValue)" }
    var menuURL: URL? { Bundle.main.url(forResource: menuFile, withExtension: "json") }
    /// Chain ids of the supermarkets in this country's shelf file. They must match `SHOPS` in `Scripts/supermarket-foods.py`.
    var supermarketIDs: [String] {
        switch self {
        case .australia: ["coles", "woolworths"]
        case .newZealand: ["nz-woolworths", "nz-newworld", "nz-paknsave"]
        case .unitedStates: ["us-walmart", "us-target", "us-kroger", "us-costco", "us-traderjoes", "us-wholefoods", "us-aldi", "us-meijer", "us-heb"]
        case .canada: ["ca-loblaws", "ca-sobeys", "ca-metro", "ca-walmart", "ca-costco"]
        case .unitedKingdom: ["uk-tesco", "uk-sainsburys", "uk-asda", "uk-morrisons", "uk-waitrose", "uk-ms", "uk-aldi", "uk-lidl", "uk-coop"]
        case .southAfrica: ["za-woolworths", "za-pnp", "za-checkers", "za-spar"]
        case .india: []
        case .singapore: []
        case .egypt: []
        }
    }
    var hasSupermarkets: Bool { !supermarketIDs.isEmpty }
    /// `SupermarketFoods.json` for Australia, which earlier versions shipped, and `SupermarketFoods-XX.json` for the rest.
    var supermarketFile: String { self == .australia ? "SupermarketFoods" : "SupermarketFoods-\(rawValue)" }
    var supermarketURL: URL? { hasSupermarkets ? Bundle.main.url(forResource: supermarketFile, withExtension: "json") : nil }
    /// Copycat Kitchen compares home recipes with Australian menu items.
    var hasCopycatKitchen: Bool { self == .australia }
    /// Open Food Facts' tag for products sold here, searched before the rest of the world.
    var openFoodFactsCountry: String {
        switch self {
        case .australia: "en:australia"
        case .newZealand: "en:new-zealand"
        case .unitedStates: "en:united-states"
        case .canada: "en:canada"
        case .unitedKingdom: "en:united-kingdom"
        case .southAfrica: "en:south-africa"
        case .india: "en:india"
        case .singapore: "en:singapore"
        case .egypt: "en:egypt"
        }
    }
    /// The App Store country chains' ordering apps are linked in.
    var appStoreCountry: String { self == .unitedKingdom ? "gb" : rawValue.lowercased() }
    /// Whether the delivery apps Leanrrr links to (`DeliveryApp`) work here. None of them delivers in Egypt.
    var hasDeliveryApps: Bool { self != .egypt }
    /// The middle of the country and how much of it the map shows, for when there's no location to go by.
    var mapArea: (latitude: Double, longitude: Double, metres: Double) {
        switch self {
        case .australia: (-26, 134, 4_500_000)
        case .newZealand: (-41, 174, 1_800_000)
        case .unitedStates: (39, -98, 4_500_000)
        case .canada: (56, -96, 5_000_000)
        case .unitedKingdom: (54, -2, 1_200_000)
        case .southAfrica: (-29, 24, 1_800_000)
        case .india: (22, 79, 3_200_000)
        case .singapore: (1.35, 103.82, 50_000)
        case .egypt: (28.5, 31, 1_200_000)
        }
    }
    /// What Sources says about the bundled menu.
    var menuNote: String {
        switch self {
        case .australia: String(localized: "Bundled Australian menu snapshot from 24 September 2026.", comment: "Settings → Sources: where the bundled menu came from")
        case .unitedStates: String(localized: "Bundled US menu snapshot from 12–22 November 2026, from each chain’s own published nutrition.", comment: "Settings → Sources: where the bundled menu came from")
        case .newZealand: String(localized: "Bundled New Zealand menu snapshot from 14–22 November 2026, from each chain’s own published nutrition.", comment: "Settings → Sources: where the bundled menu came from")
        case .canada: String(localized: "Bundled Canadian menu snapshot from 14–22 November 2026, from each chain’s own published nutrition.", comment: "Settings → Sources: where the bundled menu came from")
        case .unitedKingdom: String(localized: "Bundled UK menu snapshot from 14–22 November 2026, from each chain’s own published nutrition.", comment: "Settings → Sources: where the bundled menu came from")
        case .singapore: String(localized: "Bundled Singapore menu snapshot from 21–22 November 2026, from each chain’s own published nutrition.", comment: "Settings → Sources: where the bundled menu came from")
        case .egypt: String(localized: "Bundled Egyptian menu snapshot from 28 December 2026, from each chain’s own published nutrition.", comment: "Settings → Sources: where the bundled menu came from")
        case .southAfrica: String(localized: "Bundled South African menu snapshot from 20–22 November 2026, from each chain’s own published nutrition.", comment: "Settings → Sources: where the bundled menu came from")
        case .india: String(localized: "Bundled Indian menu snapshot from 20–22 November 2026, from each chain’s own published nutrition.", comment: "Settings → Sources: where the bundled menu came from")
        }
    }
    /// The example under Find's Ask box.
    var askExample: String {
        switch self {
        case .australia: String(localized: "Ask Leanrrr: 40 g protein at Nando's", comment: "Example under the Ask box; keep the restaurant name")
        case .newZealand: String(localized: "Ask Leanrrr: 40 g protein at McDonald's", comment: "Example under the Ask box; keep the restaurant name")
        case .unitedStates: String(localized: "Ask Leanrrr: 40 g protein at Chick-fil-A", comment: "Example under the Ask box; keep the restaurant name")
        case .canada: String(localized: "Ask Leanrrr: 40 g protein at Tim Hortons", comment: "Example under the Ask box; keep the restaurant name")
        case .unitedKingdom: String(localized: "Ask Leanrrr: 30 g protein at Greggs", comment: "Example under the Ask box; keep the restaurant name")
        case .southAfrica: String(localized: "Ask Leanrrr: 40 g protein at Nando's", comment: "Example under the Ask box; keep the restaurant name")
        case .india: String(localized: "Ask Leanrrr: 30 g protein at KFC", comment: "Example under the Ask box; keep the restaurant name")
        case .singapore: String(localized: "Ask Leanrrr: 40 g protein at McDonald's", comment: "Example under the Ask box; keep the restaurant name")
        case .egypt: String(localized: "Ask Leanrrr: 30 g protein at KFC", comment: "Example under the Ask box; keep the restaurant name")
        }
    }

    /// The three meals setup asks people to guess, with what the serve leaves out.
    var quiz: [(id: String, note: String)] {
        switch self {
        case .australia: [("kfc:10-wicked-wings", String(localized: "10 wings · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                          ("mcd:cheesy-double-quarter-pounder", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                          ("hj:triple-whopper-with-cheese", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out"))]
        case .unitedStates: [("us-wendys:baconator", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                             ("us-mcd:double-quarter-pounder-with-cheese", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                             ("us-panda:the-original-orange-chicken", String(localized: "One entrée serve · no rice, noodles or drink", comment: "Setup quiz: what the serve leaves out"))]
        case .canada: [("ca-bk:triple-whopper", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                       ("ca-mcd:poutine-large", String(localized: "Large poutine · no burger or drink", comment: "Setup quiz: what the serve leaves out")),
                       ("ca-mcd:big-mac", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out"))]
        case .unitedKingdom: [("uk-mcd:double-quarter-pounder-with-cheese", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                              ("uk-greggs:steak-bake", String(localized: "One bake · no drink", comment: "Setup quiz: what the serve leaves out")),
                              ("uk-mcd:chicken-selects-5-pc", String(localized: "5 pieces · no sauce, sides or drink", comment: "Setup quiz: what the serve leaves out"))]
        case .newZealand: [("nz-mcd:double-quarter-pounder-w-cheese", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                           ("nz-dominos:mega-meatlovers-classic-crust-slice", String(localized: "One slice of a large classic crust", comment: "Setup quiz: what the serve leaves out")),
                           ("nz-mcd:chicken-mcnuggets-20-pc", String(localized: "20 nuggets · no sauce, sides or drink", comment: "Setup quiz: what the serve leaves out"))]
        case .southAfrica: [("za-nandos:1-2-chicken", String(localized: "Half chicken · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                            ("za-mcd:mcfeast", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                            ("za-wimpy:mega-breakfast", String(localized: "As plated · no drink", comment: "Setup quiz: what the serve leaves out"))]
        case .india: [("in-mcd:veg-maharaja-mac", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                      ("in-kfc:hot-crispy-chicken-2-pc", String(localized: "2 pieces · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                      ("in-pizzahut:margherita-pizza-medium-pan", String(localized: "A whole medium pan pizza, 6 slices", comment: "Setup quiz: what the serve leaves out"))]
        case .singapore: [("sg-mcd:double-mcspicy", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                          ("sg-mcd:mccrispy-fried-chicken-spicy-2-pc", String(localized: "2 pieces · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                          ("sg-mcd:big-breakfast", String(localized: "As served · no drink", comment: "Setup quiz: what the serve leaves out"))]
        case .egypt: [("eg-kfc:mighty-zinger-sandwich", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                      ("eg-mcd:big-mac", String(localized: "Burger only · no sides or drink", comment: "Setup quiz: what the serve leaves out")),
                      ("eg-mcd:big-breakfast", String(localized: "As served · no drink", comment: "Setup quiz: what the serve leaves out"))]
        }
    }

    static let key = "leanr.region"
    /// The country chosen, or Australia for anyone who set up before there was a choice.
    static var saved: MenuRegion {
        UserDefaults.standard.string(forKey: key).flatMap(MenuRegion.init(rawValue:)) ?? .australia
    }
    /// What setup offers first: the phone's own region when it's one Leanr has menus for.
    static var suggested: MenuRegion {
        switch Locale.current.region?.identifier {
        case "US": .unitedStates
        case "NZ": .newZealand
        case "CA": .canada
        case "GB": .unitedKingdom
        case "ZA": .southAfrica
        case "IN": .india
        case "SG": .singapore
        case "EG": .egypt
        default: .australia
        }
    }

    /// A chain id from the nickname tables (written with Australian ids) in the menu in use: "mcd" is "us-mcd" in the US menu.
    /// Hungry Jack's is Burger King everywhere else ("hj" finds "us-bk").
    static func chain(_ id: String, in chainNames: [String: String]) -> String? {
        if chainNames[id] != nil { return id }
        let bare = allCases.map(\.chainPrefix).filter { !$0.isEmpty }.reduce(id) { $0.hasPrefix($1) ? String($0.dropFirst($1.count)) : $0 }
        for prefix in allCases.map(\.chainPrefix) where !prefix.isEmpty {
            for candidate in bare == "hj" ? ["hj", "bk"] : [bare] where chainNames[prefix + candidate] != nil { return prefix + candidate }
        }
        return nil
    }
}
