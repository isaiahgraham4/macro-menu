package com.isaiahgraham.leanrrr.billing

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.isaiahgraham.leanrrr.BuildConfig
import com.isaiahgraham.leanrrr.data.LeanrJson
import com.isaiahgraham.leanrrr.data.Prefs
import com.isaiahgraham.leanrrr.ui.theme.AppAccent
import com.isaiahgraham.leanrrr.ui.theme.ColourPack
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * Even Leanrrr (called Premium in code): custom app colours, colour packs, background tints and icons, separate macro colours,
 * the Calories & macros and All targets widgets, choosing which meal reminders you get, menu scan and Plan ahead.
 * Locked users fall back to the defaults; nothing they've logged is affected. Observable, so screens redraw when it changes.
 */
object Premium {
    /** While false nothing is locked, the Even Leanrrr screens are hidden and Google Play is never contacted. */
    const val SUBSCRIPTIONS_ENABLED = true
    /** Set by [Purchases] from Google Play (or the remembered entitlement until Play answers). */
    var unlockedState by mutableStateOf(false)
    /** Debug builds only: the "Force Even Leanrrr on" switch in Settings, for testing the unlocked screens without buying. */
    var forcedState by mutableStateOf(false)
    val isUnlocked: Boolean get() = !SUBSCRIPTIONS_ENABLED || unlockedState || (BuildConfig.DEBUG && forcedState)

    const val FORCE_KEY = "debug.forcePremium"

    /** The partner packs this Google account owns (ids from [PartnerPacks.all]). Set by [Purchases] from Google Play, or the remembered set until Play answers. */
    var ownedPacks by mutableStateOf<Set<String>>(emptySet())
    /** Debug builds only: unlocks every partner pack for testing (`-LeanrForcePacks` on iOS). */
    var forcedPacksState by mutableStateOf(false)
    const val FORCE_PACKS_KEY = "debug.forcePacks"

    /** Whether this account owns a partner colour pack (Sunshine, Revved, Anytime, Sanctuary). Owning it is enough: no Even Leanrrr needed. */
    fun owns(pack: String): Boolean {
        if (!SUBSCRIPTIONS_ENABLED) return true
        if (BuildConfig.DEBUG && forcedPacksState) return true
        return pack in ownedPacks
    }

    /**
     * Whether a look that belongs to `pack` (null for the everyday ones) can be used: a gym's look needs only that gym's pack,
     * everything else needs Even Leanrrr.
     */
    fun allows(pack: String?): Boolean = if (pack != null) owns(pack) else isUnlocked

    /**
     * Whether a gym look should be offered at all: the gym's pack, colours, icon and background stay out of Settings until
     * the pack is owned. Redeeming the gym's code is the way in.
     */
    fun shows(pack: String?): Boolean = if (pack != null) owns(pack) else true

    /** Whether a stored colour choice (preset or custom "#RRGGBB") can be drawn. */
    fun allowsColour(raw: String?): Boolean {
        if (raw == null) return false
        return allows(AppAccent.fromRaw(raw)?.partnerPack)
    }

    /**
     * The macro colours to draw with: the chosen ones this person can use, the defaults for the rest. An owned gym pack's
     * own three macro colours count as usable together, even the everyday ones in it, so the pack works in full without Even Leanrrr.
     */
    fun macroChoices(protein: String?, carbs: String?, fat: String?): Map<String, String> {
        val chosen = buildMap { protein?.let { put("p", it) }; carbs?.let { put("c", it) }; fat?.let { put("f", it) } }
        val pack = ColourPack.all.firstOrNull { it.partner != null && it.protein.raw == protein && it.carbs.raw == carbs && it.fat.raw == fat }
        val partner = pack?.partner
        if (partner != null && owns(partner.pack)) return chosen
        return chosen.filterValues { allowsColour(it) }
    }
}

/**
 * The rules for who has Even Leanrrr, kept free of Play Billing so they can be checked on their own (PremiumAccess.swift).
 * The product IDs must match the products created in Google Play Console.
 */
object PremiumAccess {
    const val YEARLY = "premium_yearly"
    const val MONTHLY = "premium_monthly"
    const val WEEKLY = "premium_weekly"
    /** A one-off purchase that never ends. Also given away free with Google Play promo codes. */
    const val LIFETIME = "premium_lifetime"
    /** The auto-renewing plans, longest first, so it's listed first on the Even Leanrrr screen. */
    val subscriptionIDs = listOf(YEARLY, MONTHLY, WEEKLY)
    /** Everything that gives Premium. */
    val productIDs = subscriptionIDs + LIFETIME

    /**
     * A paid-up purchase as of the last time Google Play was asked, remembered so Premium doesn't flicker off at launch or
     * offline while Play is still answering. Play doesn't tell apps when a subscription period ends, so `expires` is usually
     * null and `checked` (when Play last confirmed it) decides how long it's believed.
     */
    @Serializable
    data class Entitlement(
        val productID: String,
        val expires: Long? = null,
        val renews: Boolean? = null,
        val trial: Boolean? = null,
        val checked: Long? = null,
    )

    /** How long a remembered subscription is still believed while Google Play can't be reached. */
    const val REMEMBERED_GRACE: Long = 7L * 24 * 3600

    fun isRemembered(entitlement: Entitlement?, now: Instant = Instant.now()): Boolean {
        if (entitlement == null || entitlement.productID !in productIDs) return false
        if (entitlement.productID == LIFETIME) return true
        entitlement.expires?.let { return it + REMEMBERED_GRACE > now.epochSecond }
        val checked = entitlement.checked ?: return false
        return checked + REMEMBERED_GRACE > now.epochSecond
    }

    /** The entitlement that lasts longest when more than one is active: a lifetime first, then a yearly, monthly, weekly. */
    fun best(entitlements: List<Entitlement>): Entitlement? = entitlements.minByOrNull { productIDs.indexOf(it.productID).let { i -> if (it.productID == LIFETIME) -1 else i } }

    const val CACHE_KEY = "leanr.premium.entitlement"

    fun load(): Entitlement? = Prefs.string(CACHE_KEY)?.let { runCatching { LeanrJson.decodeFromString<Entitlement>(it) }.getOrNull() }

    fun save(entitlement: Entitlement?) {
        if (entitlement == null) Prefs.remove(CACHE_KEY) else Prefs.set(CACHE_KEY, LeanrJson.encodeToString(Entitlement.serializer(), entitlement))
    }

    private val dateFormat = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.forLanguageTag("en-AU"))

    /** "Lifetime", "Renews automatically" or "Ends 3 Nov 2026" for the Even Leanrrr row in Settings. */
    fun statusText(entitlement: Entitlement?): String {
        if (entitlement?.productID == LIFETIME) return "Lifetime"
        if (entitlement == null) return "Active"
        val expires = entitlement.expires?.let { Instant.ofEpochSecond(it).atZone(ZoneId.systemDefault()).format(dateFormat) }
        if (expires != null && entitlement.trial == true) return if (entitlement.renews != false) "Free trial ends $expires, then renews" else "Free trial ends $expires"
        if (expires != null) return if (entitlement.renews != false) "Renews $expires" else "Ends $expires"
        return when (entitlement.renews) {
            true -> "Renews automatically"
            false -> "Ends when this period does"
            null -> "Active"
        }
    }
}

/** What Premium includes. Kept in one place so the paywall and the locked screens say the same thing. */
object PremiumFeatures {
    data class Feature(val key: String, val title: String, val detail: String)

    val all = listOf(
        Feature("menu", "Scan a menu", "Photograph any menu and see estimated calories and macros for each dish, then log it."),
        Feature("plan", "Plan ahead", "Plan tomorrow's meals now and tick them off with one tap when you eat them."),
        Feature("recipes", "Import recipes", "Paste a recipe's link and save it with the site's nutrition per serving, or build it from its ingredients."),
        Feature("colours", "App colours", "Pick a preset or any colour you like for buttons, tabs and progress bars."),
        Feature("packs", "Colour packs", "Matching sets of app icon, app colour, macro colours and background tint, from Warm to Ocean."),
        Feature("icons", "App icons", "More icon packs for your Home screen."),
        Feature("macros", "Macro colours", "Pick any colour for protein, carbs and fat, in the app and widgets."),
        Feature("widgets", "Two more widgets", "Calories & macros, and All targets."),
        Feature("reminders", "Meal and water reminders", "Choose which meals remind you, and when, pick when your weekly review arrives, and get nudged to drink water."),
        Feature("adaptive", "Adaptive targets", "Your calorie target moves each week to keep you on pace, from your log and weigh-ins."),
        Feature("menuAlerts", "Menu change alerts", "Hear when a food you've pinned or saved changes or leaves the menu."),
        Feature("travel", "Travel mode", "Switch to local menus when you're overseas, and back again when you're home."),
        Feature("order", "Restaurant order", "Put the restaurants you use most first when you filter and choose foods."),
    )
}

/**
 * The reminder that a free trial is about to turn into a paid plan, sent on day 5 of the week-long trial: two days before it
 * ends, so there's still time to cancel in Google Play without being charged. The paywall promises it. Kept free of Play
 * Billing and notifications so the timing and wording can be checked on their own (TrialReminder in PremiumAccess.swift).
 */
object TrialReminder {
    /** One booked at a time; booking again replaces it. Outside MealReminders' "reminder." prefix, which clears its own. */
    const val ID = "trial.ending"
    const val DAYS_BEFORE = 2L
    /** Morning, not the middle of the night when the trial happened to start late. */
    const val HOUR = 10

    /**
     * When to send it, or null when there's nothing to remind about: not in a trial, already set not to renew, Lifetime, or
     * too late to be useful.
     */
    fun fireDate(entitlement: PremiumAccess.Entitlement?, now: Instant, zone: ZoneId = ZoneId.systemDefault()): Instant? {
        if (entitlement == null || entitlement.trial != true || entitlement.renews == false || entitlement.productID == PremiumAccess.LIFETIME) return null
        val ends = Instant.ofEpochSecond(entitlement.expires ?: return null)
        val fire = ends.atZone(zone).minusDays(DAYS_BEFORE).toLocalDate().atTime(HOUR, 0).atZone(zone).toInstant()
        return if (fire > now && fire < ends) fire else null
    }

    const val TITLE = "Your free week ends in 2 days"

    private val dayFormat = DateTimeFormatter.ofPattern("d MMM", Locale.forLanguageTag("en-AU"))

    /** "Even Leanrrr renews at A$34.99 a year on 10 Dec. …". The price is left out when Google Play didn't answer. */
    fun body(price: String?, ends: Instant, zone: ZoneId = ZoneId.systemDefault()): String {
        val date = ends.atZone(zone).format(dayFormat)
        val renews = if (price != null) "Even Leanrrr renews at $price on $date." else "Even Leanrrr renews on $date."
        return "$renews To stop it, cancel in Google Play › Payments & subscriptions › Subscriptions before then."
    }
}
