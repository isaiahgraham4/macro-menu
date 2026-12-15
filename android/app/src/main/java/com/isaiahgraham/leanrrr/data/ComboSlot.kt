package com.isaiahgraham.leanrrr.data

// A port of ios/MacroMenu/ComboSlot.swift, plus Food.swappingPart from Models.swift.

/**
 * One part of a restaurant meal you can change: a KFC box's drink, side 1 and side 2, a McDonald's meal's fries.
 * Built by `Scripts/meals.py`: each slot's swaps share the modifier id `meal-<slot>`, so only one is on at a time, and
 * the first of them names the slot and what comes in the meal.
 */
data class ComboSlot(
    val id: String,
    /** "Drink", "Side 1", as it comes in the menu data. The Android app is English only, so it's shown as it is (iOS translates the common words). */
    val title: String,
    /** What comes in the meal, e.g. "Pepsi Max (regular)". */
    val included: String,
    /** The swaps, each the difference from `included`. */
    val choices: List<Modifier>,
)

/** What a meal swap changes to: "Coleslaw (regular)" for "Swap Chips (regular) for Coleslaw (regular)". */
val Modifier.choiceName: String get() = to ?: if (name.startsWith("Swap to ")) name.drop(8) else name

/**
 * A meal's slots, in menu order. Empty for anything else, and for menu data from before slots were named
 * (those swaps stay in the Swaps list).
 */
val Food.comboSlots: List<ComboSlot>
    get() {
        val groups = LinkedHashMap<String, MutableList<Modifier>>()
        for (mod in modifiers ?: emptyList()) {
            if (mod.kind == "s" && mod.id.startsWith("meal-")) groups.getOrPut(mod.id) { mutableListOf() } += mod
        }
        return groups.mapNotNull { (id, mods) ->
            val head = mods.firstOrNull { it.slot != null } ?: return@mapNotNull null
            val title = head.slot ?: return@mapNotNull null
            val included = head.from ?: return@mapNotNull null
            ComboSlot(id, title, included, mods)
        }
    }

/**
 * A meal's parts line ("Zinger Burger + Chips (regular) + Pepsi Max (regular) · 886 g") with one part swapped.
 * The weight is left as listed. Unchanged when the part isn't in the line.
 */
fun Food.Companion.swappingPart(serve: String, from: String, to: String): String {
    val split = serve.lastIndexOf(" · ")
    val partsText = if (split >= 0) serve.substring(0, split) else serve
    val rest = if (split >= 0) serve.substring(split) else ""
    val parts = partsText.split(" + ").toMutableList()
    var i = parts.indexOf(from)
    if (i < 0) i = parts.indexOfFirst { it.endsWith(from) }
    if (i < 0) return serve
    parts[i] = if (parts[i] == from) to else parts[i].dropLast(from.length) + to
    return parts.joinToString(" + ") + rest
}
