package com.isaiahgraham.leanrrr.find

import com.isaiahgraham.leanrrr.data.Chain
import com.isaiahgraham.leanrrr.data.Food
import com.isaiahgraham.leanrrr.data.LogNotes
import com.isaiahgraham.leanrrr.data.Portion
import com.isaiahgraham.leanrrr.data.choiceName
import com.isaiahgraham.leanrrr.data.comboSlots
import com.isaiahgraham.leanrrr.data.swappingPart
import com.isaiahgraham.leanrrr.feature.find.choosing
import com.isaiahgraham.leanrrr.feature.find.picked
import com.isaiahgraham.leanrrr.feature.find.swapDifference
import com.isaiahgraham.leanrrr.feature.settings.RestaurantOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Checks from ios/Tests/AppChecks.swift for meal slot rows (ComboSlot), the parts line after a swap, Restaurant order and
 * a chain's one-time logNote, run against the bundled menu.
 */
class MealPartsAndOrderTest {
    private val catalog = FindChecksTest.catalog
    private fun food(id: String) = catalog.foods.first { it.id == id }

    @Test fun mealsShowOneRowPerPart() {
        // Meals (meals.py): KFC's published total; each slot's swaps are one group, so a side is swapped once, not stacked.
        val zingerBox = food("kfc:zinger-burger-box-regular")
        assertTrue(zingerBox.kj == 4289.0 && zingerBox.serve.startsWith("Zinger Burger + 2 × 1 Piece Wicked Boneless + Chips (regular)"))
        val gravyForChips = zingerBox.modifiers!!.first { it.name == "Swap Potato & Gravy (regular) for Chips (regular)" }
        assertTrue(gravyForChips.group == "meal-side-2" && gravyForChips.kj == 919.0)
        // The food screen shows a meal as one row per slot (ComboSlot): what comes in it, then the swaps.
        val boxSlots = zingerBox.comboSlots
        assertEquals(listOf("Chicken", "Side 1", "Side 2", "Drink"), boxSlots.map { it.title })
        assertEquals(listOf("2 × 1 Piece Wicked Boneless", "Chips (regular)", "Potato & Gravy (regular)", "Pepsi Max (regular)"), boxSlots.map { it.included })
        assertTrue(boxSlots[2].choices.any { it.choiceName == "Chips (regular)" && it.kj == 919.0 })
        assertTrue(boxSlots[3].choices.any { it.choiceName == "Pepsi Max (large)" } && boxSlots.all { slot -> slot.choices.all { it.group == it.id } })
        val mealsWithSwaps = catalog.foods.filter { f -> f.modifiers?.any { it.key.startsWith("s:meal-") } == true }
        assertTrue(mealsWithSwaps.isNotEmpty())
        assertTrue("every meal's swaps are shown as slots", mealsWithSwaps.all { it.comboSlots.isNotEmpty() })
        val mealSwaps = catalog.foods.flatMap { it.modifiers ?: emptyList() }.filter { it.key.startsWith("s:meal-") }
        assertTrue(mealSwaps.size > 3000 && mealSwaps.all { it.kind == "s" && it.group == it.id && it.id.startsWith("meal-") })
        // Older menu data without slot names has no slots, so its swaps stay in the Swaps list; other foods have none.
        assertTrue(zingerBox.copy(modifiers = zingerBox.modifiers!!.map { it.copy(slot = null) }).comboSlots.isEmpty())
        assertTrue(food("kfc:3-wicked-wings").comboSlots.isEmpty())
    }

    @Test fun aSwapChangesThePartsLine() {
        val zingerBox = food("kfc:zinger-burger-box-regular")
        val boxSlots = zingerBox.comboSlots
        // A swap changes the parts line too, so the food screen and the log say coleslaw, not chips.
        val slaw = boxSlots[1].choices.first { it.choiceName == "Coleslaw (regular)" }
        val lemonade = boxSlots[3].choices.first { it.choiceName == "Sparkling Raspberry Lemonade" }
        val swappedBox = zingerBox.customised(mapOf(slaw.key to 1.0, lemonade.key to 1.0))
        assertEquals("Zinger Burger + 2 × 1 Piece Wicked Boneless + Coleslaw (regular) + Potato & Gravy (regular) + Sparkling Raspberry Lemonade · 886 g", swappedBox.serve)
        assertEquals("A + B", Food.swappingPart("A + B", "C", "D"))
        assertEquals("A + 2 × D · 1 g", Food.swappingPart("A + 2 × B · 1 g", "B", "D"))
        // Nothing chosen: the food as listed.
        assertEquals(zingerBox.serve, zingerBox.customised(emptyMap()).serve)
    }

    @Test fun oneSwapPerSlot() {
        val slot = food("kfc:zinger-burger-box-regular").comboSlots[3]
        val large = slot.choices.first { it.choiceName == "Pepsi Max (large)" }
        val other = slot.choices.first { it.key != large.key }
        var changes = slot.choosing(large, emptyMap())
        assertEquals(large.key, slot.picked(changes)?.key)
        changes = slot.choosing(other, changes)
        assertEquals(other.key, slot.picked(changes)?.key)
        assertEquals(1, changes.values.count { it > 0 })
        assertNull(slot.picked(slot.choosing(null, changes)))
        // "+120 Cal · +4 g protein", or "Same calories".
        assertEquals("Same calories", swapDifference(large.copy(kj = 1.0, p = 0.2)))
        assertEquals("−50 Cal · +4 g protein", swapDifference(large.copy(kj = -50 * 4.184, p = 4.0)))
        assertEquals("+120 Cal", swapDifference(large.copy(kj = 120 * 4.184, p = 0.0)))
        assertNull(swapDifference(null))
    }

    @Test fun restaurantOrderPutsYourRestaurantsFirst() {
        val chains = listOf(Chain("mcd", "McDonald's"), Chain("kfc", "KFC"), Chain("hj", "Hungry Jack's"), Chain("rr", "Red Rooster"))
        // "us-mcd" is from another country's menus: it waits in the list until you switch back.
        val raw = "rr,us-mcd,kfc"
        assertEquals(listOf("rr", "kfc"), RestaurantOrder.favourites(chains, raw, unlocked = true).map { it.id })
        assertEquals(listOf("rr", "kfc", "mcd", "hj"), RestaurantOrder.sorted(chains, raw, unlocked = true).map { it.id })
        // An Even Leanrrr extra: without it the menus' own order, and the picks stay saved.
        assertTrue(RestaurantOrder.favourites(chains, raw, unlocked = false).isEmpty())
        assertEquals(chains, RestaurantOrder.sorted(chains, raw, unlocked = false))
        assertEquals(listOf("rr", "kfc"), RestaurantOrder.picked(chains, raw).map { it.id })
        // Changing the order changes only this country's part of the list.
        assertEquals("hj,mcd,us-mcd", RestaurantOrder.settingFirst(listOf(chains[2], chains[0]), chains, raw))
        assertEquals("us-mcd", RestaurantOrder.settingFirst(emptyList(), chains, raw))
        assertTrue(RestaurantOrder.ids("").isEmpty())
    }

    @Test fun mealSearchOpensOnTheNewestItemsRestaurant() {
        val chains = catalog.chains
        val bigMac = Portion(food = catalog.foods.first { it.chain == "mcd" })
        val zinger = Portion(food = food("kfc:zinger-burger-box-regular"))
        assertEquals("kfc", RestaurantOrder.restaurant(listOf(bigMac, zinger), chains))
        assertEquals("mcd", RestaurantOrder.restaurant(listOf(zinger, bigMac), chains))
        // As on iOS, the menus list "My foods" as a chain, so a meal ending in your own food opens on My foods.
        assertEquals("mine", RestaurantOrder.restaurant(listOf(bigMac, Portion(food = Food(name = "Toast", kj = 400.0, cal = 96.0, p = 3.0))), chains))
        // Everyday foods and empty meals open on All.
        assertNull(RestaurantOrder.restaurant(listOf(bigMac, Portion(food = Food(chain = Food.EVERYDAY, name = "Banana", kj = 400.0, cal = 96.0, p = 1.0))), chains))
        assertNull(RestaurantOrder.restaurant(emptyList(), chains))
    }

    @Test fun aChainsLogNoteShowsOnce() {
        // Sushi Jiro's note shows before the first of its rolls is logged, once; other chains have none.
        val jiro = catalog.chains.first { it.id == "jiro" }
        assertNotNull(jiro.logNote)
        val chain = { id: String -> catalog.chains.firstOrNull { it.id == id } }
        val roll = Portion(food = food("jiro:dragon-roll"))
        val bigMac = Portion(food = catalog.foods.first { it.chain == "mcd" })
        var raw: String? = null
        assertNull(LogNotes.note(listOf(bigMac), chain, LogNotes.seen(raw)) {})
        val note = LogNotes.note(listOf(bigMac, roll), chain, LogNotes.seen(raw)) {}
        assertTrue(note?.chain == "jiro" && note.title == "Sushi Jiro" && note.message.contains("middle of each range"))
        raw = LogNotes.marking("jiro", raw)
        assertNull(LogNotes.note(listOf(roll), chain, LogNotes.seen(raw)) {})
        // Marking twice keeps one entry; other chains' marks stay.
        assertEquals("jiro", LogNotes.marking("jiro", raw))
        assertEquals(setOf("jiro", "yochi"), LogNotes.seen(LogNotes.marking("yochi", raw)))
    }
}
