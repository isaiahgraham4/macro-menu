import SwiftUI
import MapKit
import CoreLocation
import UIKit

/// How to find a chain in Apple Maps and open its ordering app in that country's App Store.
struct ChainPlace: Sendable {
    /// Apple Maps search text.
    let query: String
    /// Lowercased name fragments a search result must contain, so "Subway" doesn't match a train station.
    let match: [String]
    let appName: String
    let appStoreID: Int
    /// A universal link the chain's app claims (checked in its apple-app-site-association file), so iOS
    /// opens the app when it's installed. Chains without one go to their App Store page, which shows
    /// "Open" when the app is installed.
    let appLink: URL?
    /// The App Store country the app id is from.
    var store = "au"

    /// False for a chain with no app of its own (appStoreID 0, such as In-N-Out): no app button is shown.
    var hasApp: Bool { appStoreID != 0 }
    var launchTitle: String { appLink == nil ? String(localized: "\(appName) on App Store") : String(localized: "Open \(appName)") }

    var storeURL: URL { URL(string: "https://apps.apple.com/\(store)/app/id\(appStoreID)")! }
    /// Whether a place's name is this chain. Each match word has to start a word ("jacks" isn't "Flapjacks"); one written with a
    /// trailing space must also end one, for short names inside longer words ("pret " isn't "Pretzels", "leon " isn't "Leonardo's").
    func matches(_ name: String?) -> Bool {
        let padded = " " + Self.words(name ?? "") + " "
        return match.contains { word in padded.contains(" " + Self.words(word) + (word.hasSuffix(" ") ? " " : "")) }
    }

    /// Lower case, with punctuation other than apostrophes and "&" turned into single spaces, so "Chick-fil-A" reads "chick fil a".
    static func words(_ text: String) -> String {
        text.lowercased().replacing(/[^\p{L}\p{N}'’&]+/, with: " ").trimmingCharacters(in: .whitespaces)
    }

    /// Keyed by chain id in MenuData.json. App Store ids are from the AU store (checked 26 Sep 2026; Zambrero and Boost Juice 30 Sep 2026; the last nine 31 Oct 2026; Coles and Woolworths 2 Nov 2026).
    static let all: [String: ChainPlace] = [
        "mcd": ChainPlace(query: "McDonald's", match: ["mcdonald"], appName: "MyMacca's", appStoreID: 1105300599, appLink: URL(string: "https://mcdonaldsau.smart.link/")),
        "kfc": ChainPlace(query: "KFC", match: ["kfc"], appName: "KFC", appStoreID: 725748250, appLink: URL(string: "https://www.kfc.com.au/")),
        "hj": ChainPlace(query: "Hungry Jack's", match: ["hungry jack"], appName: "Hungry Jack's", appStoreID: 518981155, appLink: URL(string: "https://www.hungryjacks.com.au/find-us")),
        "sub": ChainPlace(query: "Subway", match: ["subway"], appName: "Subway", appStoreID: 1570190122, appLink: nil),
        "gyg": ChainPlace(query: "Guzman y Gomez", match: ["guzman", "gyg"], appName: "GYG", appStoreID: 595292048, appLink: URL(string: "https://order.guzmanygomez.com.au/")),
        "nandos": ChainPlace(query: "Nando's", match: ["nando"], appName: "Nando's", appStoreID: 491221341, appLink: URL(string: "https://www.nandos.com.au/menu")),
        "oporto": ChainPlace(query: "Oporto", match: ["oporto"], appName: "Oporto", appStoreID: 920675672, appLink: URL(string: "https://oporto.onelink.me/wCf9/")),
        "rr": ChainPlace(query: "Red Rooster", match: ["red rooster"], appName: "Red Rooster", appStoreID: 958424854, appLink: URL(string: "https://redrooster-prd.onelink.me/nA6U/paid-appy")),
        "dominos": ChainPlace(query: "Domino's Pizza", match: ["domino"], appName: "Domino's", appStoreID: 336882722, appLink: URL(string: "https://order.dominos.com.au/")),
        "spud": ChainPlace(query: "Spudbar", match: ["spud"], appName: "Spudbar", appStoreID: 1398722121, appLink: nil),
        "zam": ChainPlace(query: "Zambrero", match: ["zambrero"], appName: "Zambrero", appStoreID: 1503449708, appLink: nil),
        "boost": ChainPlace(query: "Boost Juice", match: ["boost juice"], appName: "Boost Juice", appStoreID: 874205871, appLink: nil),
        "grilld": ChainPlace(query: "Grill'd", match: ["grill'd", "grilld", "grill’d"], appName: "Grill'd", appStoreID: 1228060909, appLink: URL(string: "https://www.grilld.com.au/menu")),
        "schnitz": ChainPlace(query: "Schnitz", match: ["schnitz"], appName: "Schnitz", appStoreID: 1530765524, appLink: URL(string: "https://order.schnitz.com.au/weborder")),
        "betty": ChainPlace(query: "Betty's Burgers", match: ["betty's", "bettys", "betty’s"], appName: "Betty's Burgers", appStoreID: 1499423312, appLink: nil),
        "fiveguys": ChainPlace(query: "Five Guys", match: ["five guys"], appName: "Five Guys", appStoreID: 683336616, appLink: nil),
        "crust": ChainPlace(query: "Crust Pizza", match: ["crust"], appName: "Crust", appStoreID: 479097479, appLink: nil),
        "donutking": ChainPlace(query: "Donut King", match: ["donut king"], appName: "Donut King", appStoreID: 1502521898, appLink: nil),
        "michels": ChainPlace(query: "Michel's Patisserie", match: ["michel's", "michels", "michel’s"], appName: "Michel's Loyalty", appStoreID: 1502522026, appLink: nil),
        "brumbys": ChainPlace(query: "Brumby's Bakery", match: ["brumby"], appName: "Brumby's Rewards", appStoreID: 1531861019, appLink: nil),
        "soul": ChainPlace(query: "Soul Origin", match: ["soul origin"], appName: "Soul Origin", appStoreID: 1536086153, appLink: nil),
        "rolld": ChainPlace(query: "Roll'd", match: ["roll'd", "rolld", "roll’d"], appName: "Roll'd", appStoreID: 1411683955, appLink: nil),
        "thisbowl": ChainPlace(query: "THISBOWL", match: ["thisbowl", "this bowl", "fishbowl"], appName: "THISBOWL", appStoreID: 6465208456, appLink: nil),
        "greenstreat": ChainPlace(query: "Greenstreat", match: ["greenstreat", "green streat"], appName: "Greenstreat", appStoreID: 6739724043, appLink: URL(string: "https://www.greenstreat.com.au/menu")),
        "jiro": ChainPlace(query: "Sushi Jiro", match: ["sushi jiro"], appName: "Sushi Jiro", appStoreID: 1529408456, appLink: nil),
        "yochi": ChainPlace(query: "Yo-Chi", match: ["yo-chi", "yochi", "yo chi"], appName: "Yo-Chi", appStoreID: 1539528624, appLink: nil),
        "pancakeparlour": ChainPlace(query: "The Pancake Parlour", match: ["pancake parlour"], appName: "The Pancake Parlour", appStoreID: 1352143185, appLink: nil),
        "krispykreme": ChainPlace(query: "Krispy Kreme", match: ["krispy kreme"], appName: "Krispy Kreme", appStoreID: 0, appLink: nil),
        "baskinrobbins": ChainPlace(query: "Baskin-Robbins", match: ["baskin"], appName: "Baskin-Robbins Australia", appStoreID: 1262975384, appLink: nil),
        "coldrock": ChainPlace(query: "Cold Rock", match: ["cold rock"], appName: "Cold Rock Ice Creamery", appStoreID: 1529234494, appLink: nil),
        "coles": ChainPlace(query: "Coles Supermarket", match: ["coles"], appName: "Coles", appStoreID: 529118855, appLink: nil),
        "woolworths": ChainPlace(query: "Woolworths", match: ["woolworths"], appName: "Woolworths", appStoreID: 975089690, appLink: nil),
        // US menu (`MenuRegion.unitedStates`). App Store ids are from the US store (checked 13 Nov 2026). No universal links yet,
        // so they open the App Store page, which shows "Open" when the app is installed.
        "us-mcd": ChainPlace(query: "McDonald's", match: ["mcdonald"], appName: "McDonald's", appStoreID: 922103212, appLink: nil, store: "us"),
        "us-cfa": ChainPlace(query: "Chick-fil-A", match: ["chick-fil-a", "chick fil a", "chickfila"], appName: "Chick-fil-A", appStoreID: 488818252, appLink: nil, store: "us"),
        "us-wendys": ChainPlace(query: "Wendy's", match: ["wendy's", "wendys", "wendy’s"], appName: "Wendy's", appStoreID: 540518599, appLink: nil, store: "us"),
        "us-tacobell": ChainPlace(query: "Taco Bell", match: ["taco bell"], appName: "Taco Bell", appStoreID: 497387361, appLink: nil, store: "us"),
        "us-panda": ChainPlace(query: "Panda Express", match: ["panda express"], appName: "Panda Express", appStoreID: 903990394, appLink: nil, store: "us"),
        "us-bk": ChainPlace(query: "Burger King", match: ["burger king"], appName: "Burger King", appStoreID: 638323895, appLink: nil, store: "us"),
        "us-popeyes": ChainPlace(query: "Popeyes", match: ["popeyes"], appName: "Popeyes", appStoreID: 1386566985, appLink: nil, store: "us"),
        // Added 22 Nov 2026 (US store ids checked that day).
        "us-arbys": ChainPlace(query: "Arby's", match: ["arby"], appName: "Arby's", appStoreID: 1348507359, appLink: nil, store: "us"),
        "us-fiveguys": ChainPlace(query: "Five Guys", match: ["five guys"], appName: "Five Guys", appStoreID: 457494327, appLink: nil, store: "us"),
        "us-deltaco": ChainPlace(query: "Del Taco", match: ["del taco"], appName: "Del Taco", appStoreID: 1114398020, appLink: nil, store: "us"),
        "us-epl": ChainPlace(query: "El Pollo Loco", match: ["el pollo loco"], appName: "El Pollo Loco", appStoreID: 1138437085, appLink: nil, store: "us"),
        "us-jitb": ChainPlace(query: "Jack in the Box", match: ["jack in the box"], appName: "Jack in the Box", appStoreID: 1283768751, appLink: nil, store: "us"),
        // Added 26 Nov 2026 (US store ids checked that day). In-N-Out has no app.
        "us-innout": ChainPlace(query: "In-N-Out Burger", match: ["in-n-out", "in n out"], appName: "In-N-Out", appStoreID: 0, appLink: nil, store: "us"),
        "us-hardees": ChainPlace(query: "Hardee's", match: ["hardee"], appName: "Hardee's", appStoreID: 1577790947, appLink: nil, store: "us"),
        "us-carlsjr": ChainPlace(query: "Carl's Jr.", match: ["carl's jr", "carls jr", "carl’s jr"], appName: "Carl's Jr.", appStoreID: 1577790958, appLink: nil, store: "us"),
        "us-chipotle": ChainPlace(query: "Chipotle Mexican Grill", match: ["chipotle"], appName: "Chipotle", appStoreID: 327228455, appLink: nil, store: "us"),
        "us-jimmyjohns": ChainPlace(query: "Jimmy John's", match: ["jimmy john"], appName: "Jimmy John's", appStoreID: 409366411, appLink: nil, store: "us"),
        "us-firehouse": ChainPlace(query: "Firehouse Subs", match: ["firehouse subs"], appName: "Firehouse Subs", appStoreID: 894658475, appLink: nil, store: "us"),
        "us-krispykreme": ChainPlace(query: "Krispy Kreme", match: ["krispy kreme"], appName: "Krispy Kreme", appStoreID: 482752836, appLink: nil, store: "us"),
        "us-jacks": ChainPlace(query: "Jack's Family Restaurants", match: ["jack's ", "jacks ", "jack’s "], appName: "Jack's", appStoreID: 1468067588, appLink: nil, store: "us"),
        // Added 10 Dec 2026 (US store ids checked that day).
        "us-culvers": ChainPlace(query: "Culver's", match: ["culver"], appName: "Culver's", appStoreID: 6450863099, appLink: nil, store: "us"),
        "us-kfc": ChainPlace(query: "KFC", match: ["kfc", "kentucky fried"], appName: "KFC US", appStoreID: 1538999662, appLink: nil, store: "us"),
        "us-pizzahut": ChainPlace(query: "Pizza Hut", match: ["pizza hut"], appName: "Pizza Hut", appStoreID: 321560858, appLink: nil, store: "us"),
        "us-potbelly": ChainPlace(query: "Potbelly", match: ["potbelly"], appName: "Potbelly", appStoreID: 835528979, appLink: nil, store: "us"),
        "us-mcalisters": ChainPlace(query: "McAlister's Deli", match: ["mcalister"], appName: "McAlister's Deli", appStoreID: 475738160, appLink: nil, store: "us"),
        "us-marcos": ChainPlace(query: "Marco's Pizza", match: ["marco's pizza", "marcos pizza", "marco’s pizza"], appName: "Marco's Pizza", appStoreID: 1437373132, appLink: nil, store: "us"),
        "us-papamurphys": ChainPlace(query: "Papa Murphy's", match: ["papa murphy"], appName: "Papa Murphy's", appStoreID: 1406873399, appLink: nil, store: "us"),
        "us-blaze": ChainPlace(query: "Blaze Pizza", match: ["blaze pizza"], appName: "Blaze Pizza", appStoreID: 1012031459, appLink: nil, store: "us"),
        "us-tacojohns": ChainPlace(query: "Taco John's", match: ["taco john"], appName: "Taco John's", appStoreID: 1068819250, appLink: nil, store: "us"),
        "us-jets": ChainPlace(query: "Jet's Pizza", match: ["jet's pizza", "jets pizza", "jet’s pizza"], appName: "Jet's Pizza", appStoreID: 1207435757, appLink: nil, store: "us"),
        "us-sheetz": ChainPlace(query: "Sheetz", match: ["sheetz"], appName: "Sheetz", appStoreID: 623188302, appLink: nil, store: "us"),
        "us-ihop": ChainPlace(query: "IHOP", match: ["ihop"], appName: "IHOP", appStoreID: 572284095, appLink: nil, store: "us"),
        "us-applebees": ChainPlace(query: "Applebee's", match: ["applebee"], appName: "Applebee's", appStoreID: 1036172835, appLink: nil, store: "us"),
        "us-chilis": ChainPlace(query: "Chili's", match: ["chili's", "chilis"], appName: "Chili's", appStoreID: 464383246, appLink: nil, store: "us"),
        "us-cinnabon": ChainPlace(query: "Cinnabon", match: ["cinnabon"], appName: "Cinnabon", appStoreID: 1532016072, appLink: nil, store: "us"),
        "us-auntieannes": ChainPlace(query: "Auntie Anne's", match: ["auntie anne"], appName: "Auntie Anne's Rewards", appStoreID: 733359914, appLink: nil, store: "us"),
        "us-carvel": ChainPlace(query: "Carvel", match: ["carvel"], appName: "Carvel", appStoreID: 1536963166, appLink: nil, store: "us"),
        "us-coldstone": ChainPlace(query: "Cold Stone Creamery", match: ["cold stone"], appName: "Cold Stone", appStoreID: 690080616, appLink: nil, store: "us"),
        "us-marbleslab": ChainPlace(query: "Marble Slab Creamery", match: ["marble slab"], appName: "Sweet Spot Rewards", appStoreID: 1383171101, appLink: nil, store: "us"),
        "us-gac": ChainPlace(query: "Great American Cookies", match: ["great american cookie"], appName: "Sweet Spot Rewards", appStoreID: 1383171101, appLink: nil, store: "us"),
        "us-baskin": ChainPlace(query: "Baskin-Robbins", match: ["baskin"], appName: "Baskin-Robbins", appStoreID: 1133765058, appLink: nil, store: "us"),
        "us-kolache": ChainPlace(query: "Kolache Factory", match: ["kolache factory"], appName: "KF-Rewards", appStoreID: 6753727000, appLink: nil, store: "us"),
        "us-tcby": ChainPlace(query: "TCBY", match: ["tcby"], appName: "TCBY", appStoreID: 1222063860, appLink: nil, store: "us"),
        "us-nothingbundt": ChainPlace(query: "Nothing Bundt Cakes", match: ["nothing bundt"], appName: "Nothing Bundt Cakes", appStoreID: 6473964435, appLink: nil, store: "us"),
        "us-andys": ChainPlace(query: "Andy's Frozen Custard", match: ["andy's frozen custard", "andys frozen custard"], appName: "Andy's Frozen Custard", appStoreID: 888471562, appLink: nil, store: "us"),
        "us-duckdonuts": ChainPlace(query: "Duck Donuts", match: ["duck donuts"], appName: "Duck Donuts Rewards", appStoreID: 6759538505, appLink: nil, store: "us"),
        "us-wetzels": ChainPlace(query: "Wetzel's Pretzels", match: ["wetzel"], appName: "Wetzel's Pretzels", appStoreID: 1637424029, appLink: nil, store: "us"),
        "us-bahamabucks": ChainPlace(query: "Bahama Buck's", match: ["bahama buck"], appName: "Bahama Buck's", appStoreID: 1589205521, appLink: nil, store: "us"),
        "us-shipley": ChainPlace(query: "Shipley Do-Nuts", match: ["shipley"], appName: "Shipley Do-Nuts Rewards", appStoreID: 6443627808, appLink: nil, store: "us"),
        "us-huddlehouse": ChainPlace(query: "Huddle House", match: ["huddle house"], appName: "Huddle House", appStoreID: 1203062990, appLink: nil, store: "us"),
        // Canada, UK and New Zealand menus. App Store ids from each country's store (checked 14 Nov 2026); no universal links yet.
        "ca-mcd": ChainPlace(query: "McDonald's", match: ["mcdonald"], appName: "McDonald's", appStoreID: 375695000, appLink: nil, store: "ca"),
        "ca-bk": ChainPlace(query: "Burger King", match: ["burger king"], appName: "Burger King", appStoreID: 1422864779, appLink: nil, store: "ca"),
        "ca-tims": ChainPlace(query: "Tim Hortons", match: ["tim hortons", "tim horton"], appName: "Tim Hortons", appStoreID: 1143883086, appLink: nil, store: "ca"),
        "ca-aw": ChainPlace(query: "A&W", match: ["a&w", "a & w"], appName: "A&W", appStoreID: 1236416092, appLink: nil, store: "ca"),
        "ca-popeyes": ChainPlace(query: "Popeyes", match: ["popeyes"], appName: "Popeyes Canada", appStoreID: 1536154976, appLink: nil, store: "ca"),
        "ca-sub": ChainPlace(query: "Subway", match: ["subway"], appName: "Subway", appStoreID: 901941015, appLink: nil, store: "ca"),
        "ca-marybrowns": ChainPlace(query: "Mary Brown's Chicken", match: ["mary brown"], appName: "Mary Brown's", appStoreID: 1471545209, appLink: nil, store: "ca"),
        "ca-cora": ChainPlace(query: "Cora", match: ["cora"], appName: "Cora", appStoreID: 0, appLink: nil, store: "ca"),
        "ca-boosterjuice": ChainPlace(query: "Booster Juice", match: ["booster juice"], appName: "Booster Rewards", appStoreID: 1528598899, appLink: nil, store: "ca"),
        "ca-menchies": ChainPlace(query: "Menchie's", match: ["menchie"], appName: "Menchie's", appStoreID: 0, appLink: nil, store: "ca"),
        "ca-baskinrobbins": ChainPlace(query: "Baskin-Robbins", match: ["baskin"], appName: "Baskin-Robbins", appStoreID: 0, appLink: nil, store: "ca"),
        "uk-mcd": ChainPlace(query: "McDonald's", match: ["mcdonald"], appName: "McDonald's", appStoreID: 1082476620, appLink: nil, store: "gb"),
        "uk-greggs": ChainPlace(query: "Greggs", match: ["greggs"], appName: "Greggs", appStoreID: 1098233626, appLink: nil, store: "gb"),
        "uk-kfc": ChainPlace(query: "KFC", match: ["kfc"], appName: "KFC", appStoreID: 933130307, appLink: nil, store: "gb"),
        "uk-nandos": ChainPlace(query: "Nando's", match: ["nando"], appName: "Nando's", appStoreID: 488574854, appLink: nil, store: "gb"),
        "uk-pret": ChainPlace(query: "Pret A Manger", match: ["pret ", "pret a manger"], appName: "Pret A Manger", appStoreID: 1530370563, appLink: nil, store: "gb"),
        "uk-sub": ChainPlace(query: "Subway", match: ["subway"], appName: "Subway", appStoreID: 6479604296, appLink: nil, store: "gb"),
        "uk-fiveguys": ChainPlace(query: "Five Guys", match: ["five guys"], appName: "Five Guys", appStoreID: 683336616, appLink: nil, store: "gb"),
        "uk-leon": ChainPlace(query: "LEON", match: ["leon "], appName: "LEON Club", appStoreID: 1600714344, appLink: nil, store: "gb"),
        "uk-costa": ChainPlace(query: "Costa Coffee", match: ["costa "], appName: "Costa Coffee Club", appStoreID: 578627826, appLink: nil, store: "gb"),
        "uk-itsu": ChainPlace(query: "itsu", match: ["itsu "], appName: "itsu rewards", appStoreID: 1494506910, appLink: nil, store: "gb"),
        "uk-wimpy": ChainPlace(query: "Wimpy", match: ["wimpy"], appName: "Wimpy", appStoreID: 0, appLink: nil, store: "gb"),
        "uk-benscookies": ChainPlace(query: "Ben's Cookies", match: ["ben's cookies", "bens cookies"], appName: "Ben's Cookies", appStoreID: 0, appLink: nil, store: "gb"),
        "uk-auntieannes": ChainPlace(query: "Auntie Anne's", match: ["auntie anne"], appName: "Auntie Anne's Rewards UK", appStoreID: 1438343075, appLink: nil, store: "gb"),
        "nz-mcd": ChainPlace(query: "McDonald's", match: ["mcdonald"], appName: "McDonald's", appStoreID: 1217507712, appLink: nil, store: "nz"),
        "nz-dominos": ChainPlace(query: "Domino's Pizza", match: ["domino"], appName: "Domino's", appStoreID: 415419062, appLink: nil, store: "nz"),
        "nz-sub": ChainPlace(query: "Subway", match: ["subway"], appName: "Subway", appStoreID: 1615002546, appLink: nil, store: "nz"),
        "nz-bk": ChainPlace(query: "Burger King", match: ["burger king"], appName: "Burger King NZ", appStoreID: 1011001920, appLink: nil, store: "nz"),
        "nz-burgerfuel": ChainPlace(query: "BurgerFuel", match: ["burgerfuel", "burger fuel"], appName: "BurgerFuel", appStoreID: 6462438428, appLink: nil, store: "nz"),
        "nz-muffinbreak": ChainPlace(query: "Muffin Break", match: ["muffin break"], appName: "Muffin Break", appStoreID: 0, appLink: nil, store: "nz"),
        "nz-krispykreme": ChainPlace(query: "Krispy Kreme", match: ["krispy kreme"], appName: "Krispy Kreme", appStoreID: 0, appLink: nil, store: "nz"),
        // South African menu. App Store ids from the ZA store (checked 20 Nov 2026); no universal links yet.
        "za-mcd": ChainPlace(query: "McDonald's", match: ["mcdonald"], appName: "McDonald's", appStoreID: 1217507712, appLink: nil, store: "za"),
        "za-nandos": ChainPlace(query: "Nando's", match: ["nando"], appName: "Nando's", appStoreID: 1316416867, appLink: nil, store: "za"),
        "za-wimpy": ChainPlace(query: "Wimpy", match: ["wimpy"], appName: "Wimpy Rewards", appStoreID: 1514418099, appLink: nil, store: "za"),
        "za-simplyasia": ChainPlace(query: "Simply Asia", match: ["simply asia"], appName: "Simply Asia", appStoreID: 1454641846, appLink: nil, store: "za"),
        "za-debonairs": ChainPlace(query: "Debonairs Pizza", match: ["debonairs"], appName: "Debonairs Pizza", appStoreID: 1048945719, appLink: nil, store: "za"),
        "za-kauai": ChainPlace(query: "Kauai", match: ["kauai"], appName: "Kauai", appStoreID: 1585206786, appLink: nil, store: "za"),
        "za-cinnabon": ChainPlace(query: "Cinnabon", match: ["cinnabon"], appName: "Cinnabon", appStoreID: 0, appLink: nil, store: "za"),
        "za-milkylane": ChainPlace(query: "Milky Lane", match: ["milky lane"], appName: "Milky Lane", appStoreID: 1527545018, appLink: nil, store: "za"),
        // Indian menu. App Store ids from the IN store (checked 20 Nov 2026); no universal links yet.
        "in-mcd": ChainPlace(query: "McDonald's", match: ["mcdonald"], appName: "McDonald's", appStoreID: 1217507712, appLink: nil, store: "in"),
        // Singapore menu. App Store ids from the SG store (checked 21 Nov 2026); no universal links yet.
        "sg-mcd": ChainPlace(query: "McDonald's", match: ["mcdonald"], appName: "McDonald's", appStoreID: 1217507712, appLink: nil, store: "sg"),
        "sg-kfc": ChainPlace(query: "KFC", match: ["kfc"], appName: "KFC Singapore", appStoreID: 876799229, appLink: nil, store: "sg"),
        "sg-bk": ChainPlace(query: "Burger King", match: ["burger king"], appName: "Burger King SG", appStoreID: 6752974058, appLink: nil, store: "sg"),
        // Egyptian menu. No app links yet (appStoreID 0): the EG store ids haven't been checked.
        "eg-kfc": ChainPlace(query: "KFC", match: ["kfc", "كنتاكي"], appName: "KFC", appStoreID: 0, appLink: nil, store: "eg"),
        "eg-mcd": ChainPlace(query: "McDonald's", match: ["mcdonald", "ماكدونالدز"], appName: "McDonald's", appStoreID: 0, appLink: nil, store: "eg"),
        "in-kfc": ChainPlace(query: "KFC", match: ["kfc"], appName: "KFC India", appStoreID: 915824379, appLink: nil, store: "in"),
        "in-pizzahut": ChainPlace(query: "Pizza Hut", match: ["pizza hut"], appName: "Pizza Hut India", appStoreID: 1597873835, appLink: nil, store: "in"),
        "in-bbqnation": ChainPlace(query: "Barbeque Nation", match: ["barbeque nation", "barbecue nation"], appName: "Barbeque Nation", appStoreID: 1080269411, appLink: nil, store: "in"),
        "in-theobroma": ChainPlace(query: "Theobroma", match: ["theobroma"], appName: "Theobroma", appStoreID: 6447297511, appLink: nil, store: "in"),
        "in-bwc": ChainPlace(query: "The Belgian Waffle Co.", match: ["belgian waffle"], appName: "The Belgian Waffle Co.", appStoreID: 0, appLink: nil, store: "in"),
        "in-naturals": ChainPlace(query: "Naturals Ice Cream", match: ["natural ice cream", "naturals"], appName: "Naturals Ice Cream", appStoreID: 0, appLink: nil, store: "in"),
    ]
}

/// One restaurant found near the user.
struct NearbyPlace: Identifiable {
    let chain: String
    let item: MKMapItem
    let distance: CLLocationDistance
    var id: ObjectIdentifier { ObjectIdentifier(item) }

    init(chain: String, item: MKMapItem, from here: CLLocation) {
        self.chain = chain; self.item = item
        let spot = NearbyPlace.coordinate(of: item)
        distance = here.distance(from: CLLocation(latitude: spot.latitude, longitude: spot.longitude))
    }
    var coordinate: CLLocationCoordinate2D { NearbyPlace.coordinate(of: item) }
    var address: String {
        if #available(iOS 26, *) { return item.address?.shortAddress ?? item.address?.fullAddress ?? "" }
        return item.placemark.title ?? ""
    }
    var distanceText: String {
        Measurement(value: distance, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }
    func directions() { item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault]) }

    static func coordinate(of item: MKMapItem) -> CLLocationCoordinate2D {
        if #available(iOS 26, *) { return item.location.coordinate }
        return item.placemark.coordinate
    }
}

/// The user's location (only while the app is in use) and the nearest restaurants of each chain.
@MainActor @Observable
final class LocationStore: NSObject, CLLocationManagerDelegate {
    private(set) var status: CLAuthorizationStatus = .notDetermined
    private(set) var location: CLLocation?
    private(set) var places: [String: [NearbyPlace]] = [:]
    private(set) var loading: Set<String> = []
    private(set) var failed = false
    private var openingApp = false
    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        status = manager.authorizationStatus
    }

    var isAuthorized: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }
    var isDenied: Bool { status == .denied || status == .restricted }
    func nearest(_ chain: String) -> NearbyPlace? { places[chain]?.first }

    /// Asks for "while using the app" permission the first time, then fetches the current location.
    func request() {
        failed = false
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
        else if isAuthorized { manager.requestLocation() }
    }

    /// Searches Apple Maps for any of `chains` not yet looked up from the current location.
    func load(_ chains: [String]) async {
        guard isAuthorized else { return }
        guard let here = location else { manager.requestLocation(); return }
        for chain in chains where places[chain] == nil && !loading.contains(chain) {
            await search(chain, near: here)
        }
    }

    /// Opens the chain's app when iOS can hand off to it, otherwise its App Store page.
    func openApp(_ place: ChainPlace) async {
        guard !openingApp else { return }
        openingApp = true
        defer { openingApp = false }
        // Ask iOS to launch the installed handler without opening Safari first.
        // Fall back only after iOS reports it cannot perform the app handoff.
        if let link = place.appLink, await UIApplication.shared.open(link, options: [.universalLinksOnly: true]) { return }
        await UIApplication.shared.open(place.storeURL)
    }

    private func search(_ chain: String, near here: CLLocation) async {
        loading.insert(chain)
        let found = await LocationStore.find(chain, near: here)
        loading.remove(chain)
        guard here === location else { return }
        places[chain] = found
    }

    /// A chain's restaurants within about 15 km of `here`, closest first.
    static func find(_ chain: String, near here: CLLocation) async -> [NearbyPlace] {
        guard let place = ChainPlace.all[chain] else { return [] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = place.query
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 30_000, longitudinalMeters: 30_000)
        let items = (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
        return items.filter { place.matches($0.name) }
            .map { NearbyPlace(chain: chain, item: $0, from: here) }
            .sorted { $0.distance < $1.distance }
    }

    private func authorizationChanged() {
        status = manager.authorizationStatus
        if isAuthorized { manager.requestLocation() }
    }

    private func moved() {
        guard let new = manager.location else { return }
        failed = false
        // Small moves keep the current results.
        if let old = location, old.distance(from: new) < 300 { return }
        location = new
        places = [:]
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { authorizationChanged() }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { moved() }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { if location == nil { failed = true } }
    }
}
