package com.isaiahgraham.leanrrr.billing

import com.isaiahgraham.leanrrr.data.Prefs

/**
 * The partner colour packs: the gyms (Sunshine, Revved, Anytime) and the Sanctuary Lakes residents' pack (Sanctuary).
 * Unlike the other packs they don't come with Even Leanrrr alone: each one needs its gym's code, or the pack bought on its
 * own. Kept free of Play Billing so it can be checked on its own (PartnerPacks in PremiumAccess.swift).
 *
 * A pack is owned when this Google account has either
 * - bought or redeemed the pack's own one-time product (a Google Play promo code for it counts), or
 * - any Even Leanrrr purchase made with that gym's offer (its offer id or tag contains [Partner.offerWord]).
 *
 * Ownership is held in [Premium.ownedPacks]; [Purchases] (Settings) sets it from Play and saves it with [save].
 */
object PartnerPacks {
    data class Partner(
        /** The `ColourPack` id, also the partner colour, icon and the key in the owned set. */
        val pack: String,
        val gym: String,
        /** The one-time product that unlocks the pack by itself. Must match Google Play Console. */
        val productID: String,
        /** Lower-case word in the gym's offer id or tag in Google Play Console. */
        val offerWord: String,
    ) {
        val id: String get() = pack
        /** "a Sunshine Fitness code", "an Anytime Fitness code". */
        val aCode: String get() = if (gym.first().uppercaseChar() in "AEIOU") "an $gym code" else "a $gym code"
    }

    val all = listOf(
        Partner("sunshine", "Sunshine Fitness", "pack_sunshine", "sunshine"),
        Partner("revved", "Revo Fitness", "pack_revved", "revo"),
        Partner("anytime", "Anytime Fitness", "pack_anytime", "anytime"),
        // Not a gym: Sanctuary Lakes residents, from the estate's community board.
        Partner("sanctuary", "Sanctuary Lakes", "pack_sanctuary", "sanctuary"),
    )
    val productIDs: List<String> get() = all.map { it.productID }

    fun partner(pack: String?): Partner? = all.firstOrNull { it.pack == pack }

    /** The pack a purchase gives, if any. `offer` is the offer id or tag when it was bought with a gym's offer. */
    fun pack(productID: String, offer: String?, revoked: Boolean = false): String? {
        if (revoked) return null
        all.firstOrNull { it.productID == productID }?.let { return it.pack }
        if (productID !in PremiumAccess.productIDs) return null
        val lower = offer?.lowercase() ?: return null
        return all.firstOrNull { lower.contains(it.offerWord) }?.pack
    }

    const val CACHE_KEY = "leanr.partnerPacks"

    /** The packs owned as of the last time Google Play was asked, so they don't flicker off at launch. */
    fun load(): Set<String> =
        Prefs.string(CACHE_KEY)?.split(",")?.map { it.trim() }?.filter { it.isNotEmpty() }?.toSet() ?: emptySet()

    fun save(packs: Set<String>) {
        if (packs.isEmpty()) Prefs.remove(CACHE_KEY) else Prefs.set(CACHE_KEY, packs.sorted().joinToString(","))
    }
}
