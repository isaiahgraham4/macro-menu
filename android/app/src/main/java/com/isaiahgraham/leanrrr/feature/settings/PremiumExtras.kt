package com.isaiahgraham.leanrrr.feature.settings

import com.isaiahgraham.leanrrr.data.Food
import com.isaiahgraham.leanrrr.data.MenuCatalog
import com.isaiahgraham.leanrrr.data.MenuRegion
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor

// The rules behind three Even Leanrrr features, kept free of Compose, location and notifications so they can be checked on
// their own. A port of PremiumExtras.swift; SmartExtras.kt does the side effects.

/** Swift's `.rounded()`: halves go away from zero. */
private fun Double.roundedHalfUp(): Double = if (this >= 0) floor(this + 0.5) else ceil(this - 0.5)

/** The lowest daily calorie target Leanrrr will work out for anyone, by the calculator or by adaptive targets. */
object CalorieFloor {
    const val VALUE = 1200.0

    /**
     * Maintenance plus the goal's adjustment, held at the floor when a deficit would take it lower. A maintenance already under
     * the floor is left alone rather than raised, since that's what the person burns.
     */
    fun target(maintenance: Double, adjustment: Double): Double {
        val target = maintenance + adjustment
        return if (adjustment < 0) maxOf(target, minOf(VALUE, maintenance)) else target
    }

    /** True when the floor, not the chosen pace, decided the target. */
    fun holds(maintenance: Double, adjustment: Double): Boolean = target(maintenance, adjustment) > maintenance + adjustment
}

/**
 * Adaptive targets: once a week, nudge the daily calorie target toward measured maintenance plus the chosen pace (the
 * calculator's Goal, saved as `calc.adjustment`). Needs the weight trend and enough logging to measure maintenance.
 */
object AdaptiveTargets {
    const val ON_KEY = "leanr.adaptive.on"
    /** When the last weekly check ran, in seconds since 1970. */
    const val LAST_CHECK_KEY = "leanr.adaptive.lastCheck"
    /** The last change made, "2,050 → 1,950 Cal on 3 Dec", for Settings. */
    const val LAST_CHANGE_KEY = "leanr.adaptive.lastChange"
    /** The pace taken from a hand-set target, for people who never chose one in Calculate my macros. */
    const val PACE_KEY = "leanr.adaptive.pace"
    /** Where Calculate my macros saves its Goal. */
    const val CALCULATOR_KEY = "calc.adjustment"
    const val INTERVAL: Long = 7L * 24 * 3600
    /** At most this much in one week, so a noisy fortnight of weigh-ins can't swing the target. */
    const val MAX_STEP = 150.0
    /** Smaller differences are left alone. */
    const val MIN_CHANGE = 50.0
    /** Never set a target below this. */
    const val FLOOR = CalorieFloor.VALUE
    /** The fastest pace Leanrrr offers, about 1 kg a week either way. */
    const val MAX_PACE = 1100.0

    /**
     * The pace to aim for: the calculator's Goal when one was chosen there, otherwise the pace already worked out from a
     * hand-set target, otherwise the gap the current target has from measured maintenance (so a deficit someone typed in
     * themselves is kept, not walked back up to maintenance). The second value is true when a new pace was worked out and
     * should be saved.
     */
    fun pace(calculator: Double?, saved: Double?, current: Double, maintenance: Double): Pair<Double, Boolean> {
        if (calculator != null) return calculator to false
        if (saved != null) return saved to false
        if (!current.isFinite() || !maintenance.isFinite() || current <= 0 || maintenance <= 0) return 0.0 to false
        return (((current - maintenance) / 25).roundedHalfUp() * 25).coerceIn(-MAX_PACE, MAX_PACE) to true
    }

    /** `lastCheck` and `now` in seconds since 1970. */
    fun isDue(lastCheck: Long?, now: Long): Boolean = lastCheck?.let { now - it >= INTERVAL } ?: true

    /** The new calorie target, or null when the current one is close enough. */
    fun proposal(current: Double, maintenance: Double, adjustment: Double): Double? {
        if (!current.isFinite() || !maintenance.isFinite() || !adjustment.isFinite() || current <= 0 || maintenance <= 0) return null
        val goal = CalorieFloor.target(maintenance, adjustment)
        val gap = goal - current
        if (abs(gap) < MIN_CHANGE) return null
        val new = maxOf(((current + gap.coerceIn(-MAX_STEP, MAX_STEP)) / 10).roundedHalfUp() * 10, minOf(FLOOR, goal))
        return if (new == current) null else new
    }

    /** The target values with the new calories. Protein and fat stay put; carbs take the difference (4 Cal a gram). */
    fun values(values: Map<String, Double>, calories: Double): Map<String, Double> {
        val updated = values.toMutableMap()
        val old = values["cal"]; val carbs = values["c"]
        if (old != null && carbs != null) updated["c"] = maxOf(0.0, (carbs + (calories - old) / 4).roundedHalfUp())
        updated["cal"] = calories
        return updated
    }
}

/** Menu change alerts: when a menu update lands, say which of your pinned foods or saved-meal items changed or left the menu. */
object MenuChangeAlerts {
    const val ON_KEY = "leanr.menuAlerts.on"
    const val ID_PREFIX = "menu.change."
    /** Smaller changes (rounding, a relabelled serve) aren't worth a notification. */
    const val CALORIE_THRESHOLD = 20.0
    const val PROTEIN_THRESHOLD = 3.0

    sealed class Kind {
        data object Removed : Kind()
        data class Changed(val oldCal: Double, val newCal: Double) : Kind()
    }
    data class Change(val name: String, val kind: Kind)

    /** Changes to the watched foods between two versions of a menu. Foods that weren't on the old menu are ignored. */
    fun changes(watched: List<Food>, old: MenuCatalog, new: MenuCatalog): List<Change> {
        val before = LinkedHashMap<String, Food>().apply { old.foods.forEach { putIfAbsent(it.id, it) } }
        val after = LinkedHashMap<String, Food>().apply { new.foods.forEach { putIfAbsent(it.id, it) } }
        val seen = mutableSetOf<String>()
        val found = mutableListOf<Change>()
        for (food in watched) {
            if (!seen.add(food.id)) continue
            val was = before[food.id] ?: continue
            val now = after[food.id]
            if (now != null) {
                if (abs(now.cal - was.cal) >= CALORIE_THRESHOLD || abs(now.p - was.p) >= PROTEIN_THRESHOLD) {
                    found += Change(was.name, Kind.Changed(was.cal, now.cal))
                }
            } else {
                found += Change(was.name, Kind.Removed)
            }
        }
        return found
    }

    /** The notification, title then body: one change spelled out, or a count. */
    fun message(changes: List<Change>): Pair<String, String>? {
        val first = changes.firstOrNull() ?: return null
        if (changes.size > 1) {
            val names = changes.take(3).joinToString(", ") { it.name }
            return "${changes.size} of your foods changed" to "$names changed on the latest menus. Open Leanrrr to see the new numbers."
        }
        return when (val kind = first.kind) {
            Kind.Removed -> "${first.name} is off the menu" to "It’s gone from the latest menu. What you’ve logged keeps its numbers."
            is Kind.Changed -> "${first.name} changed" to
                "Now ${kind.newCal.roundedHalfUp().toInt()} Cal, was ${kind.oldCal.roundedHalfUp().toInt()}. Leanrrr has the new numbers."
        }
    }
}

/** Travel mode: switch to the menus of the country you're in, and back again when you're home. */
object TravelMode {
    const val ON_KEY = "leanr.travel.on"
    /** The country you were using before travel mode switched, so it can switch back. */
    const val HOME_KEY = "leanr.travel.home"
    /**
     * The country the phone was last found in. Travel mode only acts when this changes, so choosing another country's menus
     * by hand (browsing US menus from home) isn't undone.
     */
    const val LAST_COUNTRY_KEY = "leanr.travel.lastCountry"

    sealed class Action {
        data object None : Action()
        data class SwitchTo(val region: MenuRegion) : Action()
        data class ReturnHome(val region: MenuRegion) : Action()
    }

    /**
     * What to do on finding yourself in `country` (an ISO code from the location). `deviceCountry` is the phone's own region
     * setting: on the first check after travel mode is switched on there's no last country, and being in the phone's own
     * country means you're home, so menus chosen by hand (US menus browsed from Australia) are kept.
     */
    fun action(current: MenuRegion, country: String?, lastCountry: String?, home: MenuRegion?, deviceCountry: String? = null): Action {
        val code = country?.uppercase() ?: return Action.None
        if (code == lastCountry?.uppercase()) return Action.None
        if (lastCountry == null && home == null && code == deviceCountry?.uppercase()) return Action.None
        val here = MenuRegion.fromRaw(code)
        if (home != null && home != current && code == home.raw) return Action.ReturnHome(home)
        // A country Leanrrr has no menus for leaves things as they are.
        if (here == null || here == current) return Action.None
        return Action.SwitchTo(here)
    }
}
