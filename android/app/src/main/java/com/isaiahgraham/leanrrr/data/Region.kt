package com.isaiahgraham.leanrrr.data

import java.util.Locale

/**
 * The country whose restaurant menus Leanrrr shows, chosen in setup and in Settings. Each has its own bundled menu file;
 * supermarket ready meals and snacks have a file per country (`Scripts/supermarket-foods.py`), and Copycat Kitchen exists
 * only for Australia. Logged meals, saved meals and your own foods are copies, so they're kept whichever country is chosen.
 * A port of Region.swift.
 */
enum class MenuRegion(val raw: String, val title: String, val menuLabel: String, val chainPrefix: String, val openFoodFactsCountry: String) {
    AUSTRALIA("AU", "Australia", "Australian", "", "en:australia"),
    NEW_ZEALAND("NZ", "New Zealand", "New Zealand", "nz-", "en:new-zealand"),
    UNITED_STATES("US", "United States", "US", "us-", "en:united-states"),
    CANADA("CA", "Canada", "Canadian", "ca-", "en:canada"),
    UNITED_KINGDOM("GB", "United Kingdom", "UK", "uk-", "en:united-kingdom"),
    SOUTH_AFRICA("ZA", "South Africa", "South African", "za-", "en:south-africa"),
    INDIA("IN", "India", "Indian", "in-", "en:india"),
    SINGAPORE("SG", "Singapore", "Singapore", "sg-", "en:singapore"),
    EGYPT("EG", "Egypt", "Egyptian", "eg-", "en:egypt");

    /** Bundled menu asset: MenuData.json for Australia, MenuData-US.json and so on for the rest. */
    val menuFile: String get() = if (this == AUSTRALIA) "MenuData.json" else "MenuData-$raw.json"
    /** Chain ids of the supermarkets in this country's shelf file. They must match `SHOPS` in `Scripts/supermarket-foods.py`. */
    val supermarketIDs: List<String>
        get() = when (this) {
            AUSTRALIA -> listOf("coles", "woolworths")
            NEW_ZEALAND -> listOf("nz-woolworths", "nz-newworld", "nz-paknsave")
            UNITED_STATES -> listOf("us-walmart", "us-target", "us-kroger", "us-costco", "us-traderjoes", "us-wholefoods", "us-aldi", "us-meijer", "us-heb")
            CANADA -> listOf("ca-loblaws", "ca-sobeys", "ca-metro", "ca-walmart", "ca-costco")
            UNITED_KINGDOM -> listOf("uk-tesco", "uk-sainsburys", "uk-asda", "uk-morrisons", "uk-waitrose", "uk-ms", "uk-aldi", "uk-lidl", "uk-coop")
            SOUTH_AFRICA -> listOf("za-woolworths", "za-pnp", "za-checkers", "za-spar")
            INDIA, SINGAPORE, EGYPT -> emptyList()
        }
    /** Whether the delivery apps Leanrrr links to work here. None of them delivers in Egypt. */
    val hasDeliveryApps: Boolean get() = this != EGYPT
    val hasSupermarkets: Boolean get() = supermarketIDs.isNotEmpty()
    /** `SupermarketFoods.json` for Australia, which earlier versions shipped, and `SupermarketFoods-XX.json` for the rest. Null without one. */
    val supermarketFile: String?
        get() = if (!hasSupermarkets) null else if (this == AUSTRALIA) "SupermarketFoods.json" else "SupermarketFoods-$raw.json"
    /** Copycat Kitchen compares home recipes with Australian menu items. */
    val hasCopycatKitchen: Boolean get() = this == AUSTRALIA
    /** The Play Store country chains' ordering apps are linked in. */
    val storeCountry: String get() = if (this == UNITED_KINGDOM) "gb" else raw.lowercase()

    val menuNote: String
        get() = when (this) {
            AUSTRALIA -> "Bundled Australian menu snapshot from 24 September 2026."
            UNITED_STATES -> "Bundled US menu snapshot from 12–22 November 2026, from each chain’s own published nutrition."
            NEW_ZEALAND -> "Bundled New Zealand menu snapshot from 14–22 November 2026, from each chain’s own published nutrition."
            CANADA -> "Bundled Canadian menu snapshot from 14–22 November 2026, from each chain’s own published nutrition."
            UNITED_KINGDOM -> "Bundled UK menu snapshot from 14–22 November 2026, from each chain’s own published nutrition."
            SINGAPORE -> "Bundled Singapore menu snapshot from 21–22 November 2026, from each chain’s own published nutrition."
            EGYPT -> "Bundled Egyptian menu snapshot from 28 December 2026, from each chain’s own published nutrition."
            SOUTH_AFRICA -> "Bundled South African menu snapshot from 20–22 November 2026, from each chain’s own published nutrition."
            INDIA -> "Bundled Indian menu snapshot from 20–22 November 2026, from each chain’s own published nutrition."
        }

    /** The example under Find's Ask box. */
    val askExample: String
        get() = when (this) {
            AUSTRALIA -> "Ask Leanrrr: 40 g protein at Nando's"
            NEW_ZEALAND -> "Ask Leanrrr: 40 g protein at McDonald's"
            UNITED_STATES -> "Ask Leanrrr: 40 g protein at Chick-fil-A"
            CANADA -> "Ask Leanrrr: 40 g protein at Tim Hortons"
            UNITED_KINGDOM -> "Ask Leanrrr: 30 g protein at Greggs"
            SOUTH_AFRICA -> "Ask Leanrrr: 40 g protein at Nando's"
            INDIA -> "Ask Leanrrr: 30 g protein at KFC"
            SINGAPORE -> "Ask Leanrrr: 40 g protein at McDonald's"
            EGYPT -> "Ask Leanrrr: 30 g protein at KFC"
        }

    /** The three meals setup asks people to guess, with what the serve leaves out. */
    val quiz: List<Pair<String, String>>
        get() = when (this) {
            AUSTRALIA -> listOf("kfc:10-wicked-wings" to "10 wings · no sides or drink",
                "mcd:cheesy-double-quarter-pounder" to "Burger only · no sides or drink",
                "hj:triple-whopper-with-cheese" to "Burger only · no sides or drink")
            UNITED_STATES -> listOf("us-wendys:baconator" to "Burger only · no sides or drink",
                "us-mcd:double-quarter-pounder-with-cheese" to "Burger only · no sides or drink",
                "us-panda:the-original-orange-chicken" to "One entrée serve · no rice, noodles or drink")
            CANADA -> listOf("ca-bk:triple-whopper" to "Burger only · no sides or drink",
                "ca-mcd:poutine-large" to "Large poutine · no burger or drink",
                "ca-mcd:big-mac" to "Burger only · no sides or drink")
            UNITED_KINGDOM -> listOf("uk-mcd:double-quarter-pounder-with-cheese" to "Burger only · no sides or drink",
                "uk-greggs:steak-bake" to "One bake · no drink",
                "uk-mcd:chicken-selects-5-pc" to "5 pieces · no sauce, sides or drink")
            NEW_ZEALAND -> listOf("nz-mcd:double-quarter-pounder-w-cheese" to "Burger only · no sides or drink",
                "nz-dominos:mega-meatlovers-classic-crust-slice" to "One slice of a large classic crust",
                "nz-mcd:chicken-mcnuggets-20-pc" to "20 nuggets · no sauce, sides or drink")
            SOUTH_AFRICA -> listOf("za-nandos:1-2-chicken" to "Half chicken · no sides or drink",
                "za-mcd:mcfeast" to "Burger only · no sides or drink",
                "za-wimpy:mega-breakfast" to "As plated · no drink")
            INDIA -> listOf("in-mcd:veg-maharaja-mac" to "Burger only · no sides or drink",
                "in-kfc:hot-crispy-chicken-2-pc" to "2 pieces · no sides or drink",
                "in-pizzahut:margherita-pizza-medium-pan" to "A whole medium pan pizza, 6 slices")
            SINGAPORE -> listOf("sg-mcd:double-mcspicy" to "Burger only · no sides or drink",
                "sg-mcd:mccrispy-fried-chicken-spicy-2-pc" to "2 pieces · no sides or drink",
                "sg-mcd:big-breakfast" to "As served · no drink")
            EGYPT -> listOf("eg-kfc:mighty-zinger-sandwich" to "Burger only · no sides or drink",
                "eg-mcd:big-mac" to "Burger only · no sides or drink",
                "eg-mcd:big-breakfast" to "As served · no drink")
        }

    companion object {
        const val KEY = "leanr.region"
        fun fromRaw(raw: String?): MenuRegion? = entries.firstOrNull { it.raw == raw }
        /** The country chosen, or Australia for anyone who set up before there was a choice. */
        val saved: MenuRegion get() = fromRaw(Prefs.string(KEY)) ?: AUSTRALIA
        /** What setup offers first: the phone's own region when it's one Leanrrr has menus for. */
        val suggested: MenuRegion
            get() = when (Locale.getDefault().country) {
                "US" -> UNITED_STATES; "NZ" -> NEW_ZEALAND; "CA" -> CANADA; "GB" -> UNITED_KINGDOM
                "ZA" -> SOUTH_AFRICA; "IN" -> INDIA; "SG" -> SINGAPORE; "EG" -> EGYPT; else -> AUSTRALIA
            }

        /** A chain id from the nickname tables (written with Australian ids) in the menu in use. Hungry Jack's is Burger King elsewhere. */
        fun chain(id: String, chainNames: Map<String, String>): String? {
            if (chainNames.containsKey(id)) return id
            val prefixes = entries.map { it.chainPrefix }.filter { it.isNotEmpty() }
            val bare = prefixes.fold(id) { acc, p -> if (acc.startsWith(p)) acc.drop(p.length) else acc }
            for (prefix in prefixes) {
                for (candidate in if (bare == "hj") listOf("hj", "bk") else listOf(bare)) {
                    if (chainNames.containsKey(prefix + candidate)) return prefix + candidate
                }
            }
            return null
        }
    }
}
