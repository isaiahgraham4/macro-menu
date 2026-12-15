package com.isaiahgraham.leanrrr.feature.settings

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.RemoveCircle
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import com.isaiahgraham.leanrrr.AppServices
import com.isaiahgraham.leanrrr.billing.Premium
import com.isaiahgraham.leanrrr.data.AppStore
import com.isaiahgraham.leanrrr.data.Chain
import com.isaiahgraham.leanrrr.data.Portion
import com.isaiahgraham.leanrrr.data.rememberStringPref
import com.isaiahgraham.leanrrr.ui.components.LeanrRow
import com.isaiahgraham.leanrrr.ui.theme.Leanr

// A port of ios/MacroMenu/RestaurantOrder.swift, plus AppStore.restaurant(of:) from AppStore.swift.

/**
 * The restaurants you use most, in your order, so their chips come first.
 * Kept as restaurant IDs on this phone; IDs from another country's menus wait there until you switch back.
 */
object RestaurantOrder {
    const val STORAGE_KEY = "restaurants.first"

    fun ids(raw: String): List<String> = raw.split(",").filter { it.isNotEmpty() }
    fun raw(ids: List<String>): String = ids.joinToString(",")

    /** Your restaurants first, in your order, then the rest as the menus list them. */
    fun sorted(chains: List<Chain>, raw: String, unlocked: Boolean = Premium.isUnlocked): List<Chain> {
        val first = favourites(chains, raw, unlocked)
        return first + chains.filter { chain -> first.none { it.id == chain.id } }
    }

    /**
     * Your restaurants in your order, as the chip rows use them: an Even Leanrrr extra, so none without it.
     * The picks stay saved and come back when Even Leanrrr does.
     */
    fun favourites(chains: List<Chain>, raw: String, unlocked: Boolean = Premium.isUnlocked): List<Chain> =
        if (unlocked) picked(chains, raw) else emptyList()

    /** Just your restaurants that this country's menus have, in your order, whether or not they're in use. */
    fun picked(chains: List<Chain>, raw: String): List<Chain> = ids(raw).mapNotNull { id -> chains.firstOrNull { it.id == id } }

    /** `raw` with this country's part of the list set to `first`, so other countries' picks stay put. */
    fun settingFirst(first: List<Chain>, restaurants: List<Chain>, raw: String): String {
        val here = restaurants.map { it.id }.toSet()
        return raw(first.map { it.id } + ids(raw).filter { it !in here })
    }

    /**
     * The restaurant the newest item in a meal comes from, so the next search opens on its menu.
     * Null when that item is a supermarket, everyday, community or your own food.
     */
    fun restaurant(items: List<Portion>, chains: List<Chain>): String? {
        val id = items.lastOrNull()?.food?.chain ?: return null
        return if (chains.any { it.id == id }) id else null
    }
}

/** The restaurant the newest item in a meal comes from, so the next search opens on its menu. */
fun AppStore.restaurant(items: List<Portion>): String? = RestaurantOrder.restaurant(items, catalog.chains)

/** Settings → Restaurant order: choose the restaurants that come first, and put them in order. */
@Composable
internal fun RestaurantOrderScreen(onBack: () -> Unit) {
    val store = AppServices.store
    val c = Leanr.colours
    var raw by rememberStringPref(RestaurantOrder.STORAGE_KEY, "")
    val restaurants = store.catalog.chains.filter { it.id != "mine" }
    val first = RestaurantOrder.picked(restaurants, raw)
    val others = restaurants.filter { chain -> first.none { it.id == chain.id } }
    // Moving and removing only with Even Leanrrr; without it the screen shows the saved picks, read-only.
    val unlocked = Premium.isUnlocked
    fun setFirst(chains: List<Chain>) { raw = RestaurantOrder.settingFirst(chains, restaurants, raw) }
    fun tint(enabled: Boolean) = if (enabled) c.accent else c.tertiaryText

    SettingsPage("Restaurant order", onBack) {
        if (!unlocked) item { SettingsSection { PremiumPromptRow("Choosing your restaurant order comes with Even Leanrrr.") } }
        item {
            SettingsSection("Shown first", footerText = if (first.isEmpty()) "Tap + on a restaurant below to put it first in the restaurant filters on Find and when choosing a food."
                else "These come first in the restaurant filters on Find and when choosing a food. Use the arrows to change the order.") {
                first.forEachIndexed { i, chain ->
                    LeanrRow(chain.name, divider = i < first.lastIndex, titleColour = if (unlocked) null else c.secondaryText, trailing = {
                        val up = unlocked && i > 0
                        val down = unlocked && i < first.lastIndex
                        IconButton(onClick = { setFirst(first.toMutableList().apply { add(i - 1, removeAt(i)) }) }, enabled = up) {
                            Icon(Icons.Filled.KeyboardArrowUp, "Move ${chain.name} up", tint = tint(up))
                        }
                        IconButton(onClick = { setFirst(first.toMutableList().apply { add(i + 1, removeAt(i)) }) }, enabled = down) {
                            Icon(Icons.Filled.KeyboardArrowDown, "Move ${chain.name} down", tint = tint(down))
                        }
                        IconButton(onClick = { setFirst(first - chain) }, enabled = unlocked) {
                            Icon(Icons.Filled.RemoveCircle, "Remove ${chain.name}", tint = if (unlocked) Color(0xFFD70015) else c.tertiaryText)
                        }
                    })
                }
            }
        }
        if (others.isNotEmpty()) item {
            SettingsSection("Other restaurants") {
                others.forEachIndexed { i, chain ->
                    LeanrRow(chain.name, divider = i < others.lastIndex, trailing = {
                        IconButton(onClick = { setFirst(first + chain) }, enabled = unlocked) {
                            Icon(Icons.Filled.AddCircle, "Put ${chain.name} first", tint = tint(unlocked))
                        }
                    })
                }
            }
        }
        if (first.isNotEmpty()) item {
            SettingsSection {
                ButtonRow("Reset to the usual order", divider = false, enabled = unlocked, colour = Color(0xFFD70015)) { setFirst(emptyList()) }
            }
        }
    }
}
