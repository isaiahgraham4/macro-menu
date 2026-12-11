import Foundation

/// One part of a restaurant meal you can change: a KFC box's drink, side 1 and side 2, a McDonald's meal's fries.
/// Built by `Scripts/meals.py`: each slot's swaps share the modifier id `meal-<slot>`, so only one is on at a time, and
/// the first of them names the slot and what comes in the meal.
struct ComboSlot: Identifiable {
    let id: String
    /// "Drink", "Side 1", as it comes in the menu data (English).
    let title: String
    /// What comes in the meal, e.g. "Pepsi Max (regular)".
    let included: String
    /// The swaps, each the difference from `included`.
    let choices: [Modifier]

    /// The title in the reader's language where it's a common word; anything else stays as the menu has it.
    var displayTitle: String {
        var words = title.split(separator: " ").map(String.init)
        let number = words.count > 1 && Int(words.last!) != nil ? words.removeLast() : nil
        let word = words.joined(separator: " ")
        let shown: String = switch word {
        case "Drink": String(localized: "Drink", comment: "A meal's drink, which can be swapped")
        case "Side": String(localized: "Side", comment: "A meal's side (chips, coleslaw…), which can be swapped")
        case "Chips": String(localized: "Chips", comment: "A meal's chips or fries, which can be swapped")
        case "Main": String(localized: "Main", comment: "A meal's main item, which can be swapped")
        case "Chicken": String(localized: "Chicken", comment: "A meal's chicken, which can be swapped")
        case "Burger": String(localized: "Burger", comment: "A meal's burger, which can be swapped")
        case "Sauce": String(localized: "Sauce", comment: "A meal's sauce, which can be swapped")
        case "Dip": String(localized: "Dip", comment: "A meal's dip, which can be swapped")
        case "Cookie": String(localized: "Cookie", comment: "A meal's cookie, which can be swapped")
        case "Dessert": String(localized: "Dessert", comment: "A meal's dessert, which can be swapped")
        default: word
        }
        guard let number else { return shown }
        return shown + " " + number   // "Side 2" reads the same way round in every language the app has
    }
}

extension Modifier {
    /// What a meal swap changes to: "Coleslaw (regular)" for "Swap Chips (regular) for Coleslaw (regular)".
    var choiceName: String { to ?? (name.hasPrefix("Swap to ") ? String(name.dropFirst(8)) : name) }
}

extension Food {
    /// A meal's slots, in menu order. Empty for anything else, and for menu data from before slots were named
    /// (those swaps stay in the Swaps list).
    var comboSlots: [ComboSlot] {
        var order: [String] = []
        var groups: [String: [Modifier]] = [:]
        for mod in modifiers ?? [] where mod.kind == "s" && mod.id.hasPrefix("meal-") {
            if groups[mod.id] == nil { order.append(mod.id) }
            groups[mod.id, default: []].append(mod)
        }
        return order.compactMap { id in
            guard let mods = groups[id], let head = mods.first(where: { $0.slot != nil }),
                  let title = head.slot, let included = head.from else { return nil }
            return ComboSlot(id: id, title: title, included: included, choices: mods)
        }
    }
}
