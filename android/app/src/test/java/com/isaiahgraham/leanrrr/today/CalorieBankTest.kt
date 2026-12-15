package com.isaiahgraham.leanrrr.today

import com.isaiahgraham.leanrrr.data.AppData
import com.isaiahgraham.leanrrr.data.AppStore
import com.isaiahgraham.leanrrr.data.DietInfo
import com.isaiahgraham.leanrrr.data.CalorieBank
import com.isaiahgraham.leanrrr.data.Food
import com.isaiahgraham.leanrrr.data.Goals
import com.isaiahgraham.leanrrr.data.LeanrJson
import com.isaiahgraham.leanrrr.data.LogEntry
import com.isaiahgraham.leanrrr.data.Portion
import com.isaiahgraham.leanrrr.data.PortionSetup
import com.isaiahgraham.leanrrr.data.dayKey
import com.isaiahgraham.leanrrr.feature.find.Assistant
import com.isaiahgraham.leanrrr.feature.find.DietFilter
import com.isaiahgraham.leanrrr.feature.find.DietOption
import com.isaiahgraham.leanrrr.feature.today.PortionAmount
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * The calorie bank (calorieBankChecks in ios/Tests/AppChecks.swift): what each day under target saves, the daily and weekly
 * caps, going over, unlogged days, opening it, the Monday reset and merging. Fixed dates, so it passes on any day of the week.
 * Also the logged-meal editor's servings ↔ grams amounts (PortionAmountField).
 */
class CalorieBankTest {
    /** Monday 14 Dec 2026 to Monday 21 Dec. */
    private fun day(d: Int): LocalDate = LocalDate.of(2026, 12, d)
    private fun noon(d: Int): Instant = day(d).atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant()

    private fun eat(cal: Double, d: Int, data: AppData): AppData {
        val key = dayKey(day(d))
        val entry = LogEntry(name = "Meal", items = listOf(Portion(food = Food(chain = "mine", name = "Meal", kj = cal * 4.184, cal = cal, p = 30.0))), time = noon(d))
        return data.copy(logs = data.logs + (key to ((data.logs[key] ?: emptyList()) + entry)))
    }

    private val goals = Goals(values = mapOf("cal" to 2000.0, "p" to 150.0))

    private fun week(): AppData {
        var data = AppData(goalSets = listOf(goals))
        data = eat(1700.0, 14, data)   // +300
        data = eat(1300.0, 15, data)   // 700 under, saves the 500 a day most
        // Wednesday 16th: nothing logged, so nothing saved.
        data = eat(2100.0, 17, data)   // over by 100
        return data
    }

    @Test fun savesAndSpends() {
        assertEquals(DayOfWeek.MONDAY, day(14).dayOfWeek)
        var data = week()
        assertEquals("off banks nothing", 0.0, CalorieBank.balance(data, goals, day(18)), 0.0)
        assertTrue(CalorieBank.isValid(data) && data.isValid)
        data = data.copy(calorieBank = CalorieBank.Settings())
        assertTrue("Monday starts the week", CalorieBank.earlierDays(day(14)).isEmpty())
        assertEquals("Sunday is in the same week", 6, CalorieBank.earlierDays(day(20)).size)
        assertEquals(0.0, CalorieBank.balance(data, goals, day(14)), 0.0)
        assertEquals(300.0, CalorieBank.balance(data, goals, day(15)), 0.0)
        assertEquals(800.0, CalorieBank.balance(data, goals, day(17)), 0.0)
        assertEquals(700.0, CalorieBank.balance(data, goals, day(18)), 0.0)
        // The day that saved 500 is named to check for a missed meal; the 300 day isn't.
        assertEquals(CalorieBank.Day(dayKey(day(15)), 500.0), CalorieBank.dayToCheck(data, goals, day(18)))
        assertEquals(listOf(300.0, 500.0, -100.0), CalorieBank.ledger(data, goals, day(18)).days.map { it.saved })
        // A day logged under 60% of its target is probably missing a meal, so it doesn't count.
        assertEquals(700.0, CalorieBank.balance(eat(1100.0, 16, data), goals, day(18)), 0.0)
        assertEquals("a 62% day counts: held at the 1,000 limit, then Thursday takes 100", 900.0, CalorieBank.balance(eat(1250.0, 16, data), goals, day(18)), 0.0)
        // The weekly limit holds it, and going over still takes from what's held.
        val small = data.copy(calorieBank = data.calorieBank!!.copy(limit = 500.0))
        assertEquals(400.0, CalorieBank.balance(small, goals, day(18)), 0.0)
        // A day's own target set counts for that day.
        val special = data.copy(dayGoals = data.dayGoals + (dayKey(day(14)) to Goals(values = mapOf("cal" to 1800.0))))
        assertEquals(100.0, CalorieBank.balance(special, goals, day(15)), 0.0)
        // Nothing is added until it's opened; then that day's target and what's left include the balance.
        assertEquals(0.0, CalorieBank.extra(data, goals, day(18)), 0.0)
        data = CalorieBank.setting(true, day(18), data)
        assertTrue(CalorieBank.isOpen(data, dayKey(day(18))) && CalorieBank.isValid(data, today = day(18)) && data.copy(calorieBank = null).isValid)
        assertEquals(700.0, CalorieBank.extra(data, goals, day(18)), 0.0)
        assertEquals(700.0, CalorieBank.extra(data, goals, noon(18)), 0.0)
        assertEquals(0.0, CalorieBank.extra(data, goals, day(17)), 0.0)
        assertEquals(2700.0, Assistant.remaining(data, goals, noon(18)).calories!!, 0.0)
        data = eat(2500.0, 18, data)
        assertEquals(200.0, Assistant.remaining(data, goals, noon(18)).calories!!, 0.0)
        // Friday went 500 over the plain target, so 200 of the bank is left for the weekend.
        assertEquals(200.0, CalorieBank.balance(data, goals, day(19)), 0.0)
        // It's empty again on Monday.
        assertEquals(0.0, CalorieBank.balance(data, goals, day(21)), 0.0)
        // Putting it back, and old open days are dropped.
        val closed = CalorieBank.setting(false, day(18), data)
        assertFalse(CalorieBank.isOpen(closed, dayKey(day(18))))
        assertEquals(0.0, CalorieBank.extra(closed, goals, day(18)), 0.0)
        val old = CalorieBank.setting(true, day(18), data.copy(calorieBank = data.calorieBank!!.copy(opened = listOf("2026-10-01"))))
        assertEquals(listOf(dayKey(day(18))), old.calorieBank!!.opened)
        // Off leaves the data as it is.
        val off = week()
        assertEquals(off, CalorieBank.setting(true, day(18), off))
    }

    @Test fun mergesValidatesAndDecodes() {
        // Merging: open days from both copies; a copy with it off takes the other's.
        val a = CalorieBank.Settings(limit = 750.0, opened = listOf("2026-12-18"))
        val b = CalorieBank.Settings(limit = 1000.0, opened = listOf("2026-12-11"))
        assertEquals(CalorieBank.Settings(limit = 750.0, opened = listOf("2026-12-11", "2026-12-18")), CalorieBank.merged(a, b))
        assertEquals(b, CalorieBank.merged(null, b))
        assertEquals(a, CalorieBank.merged(a, null))
        // Only the offered limits, and real day keys.
        val data = week().copy(calorieBank = CalorieBank.Settings())
        val odd = data.copy(calorieBank = CalorieBank.Settings(limit = 600.0))
        assertFalse(CalorieBank.isValid(odd) || odd.isValid)
        assertFalse(CalorieBank.isValid(data.copy(calorieBank = CalorieBank.Settings(opened = listOf("Friday")))))
        // Saved data from before the bank still decodes, with it off, and nothing is written while it's off.
        val before = LeanrJson.encodeToString(AppData.serializer(), AppData())
        assertFalse(before.contains("calorieBank"))
        assertFalse(CalorieBank.isOn(LeanrJson.decodeFromString<AppData>(before)))
        // On, it's written the way iOS Codable writes it: both keys, always.
        val on = LeanrJson.encodeToString(AppData.serializer(), AppData(calorieBank = CalorieBank.Settings()))
        assertTrue(on.contains("\"calorieBank\":{\"limit\":1000.0,\"opened\":[]}"))
        val fromIOS = LeanrJson.decodeFromString<AppData>("""{"version":2,"foods":[],"meals":[],"tray":[],"logs":{},"goalSets":[],"dayGoals":{},"calorieBank":{"limit":750,"opened":["2026-12-18"]}}""")
        assertEquals(CalorieBank.Settings(750.0, listOf("2026-12-18")), fromIOS.calorieBank)
    }

    @Test fun servingsOrGrams() {
        val weight = Pair(244.0, "g")
        // Shown in servings, or as the weight to a tenth.
        assertEquals(1.5, PortionAmount.shown(1.5, weight, byWeight = false), 0.0)
        assertEquals(366.0, PortionAmount.shown(1.5, weight, byWeight = true), 0.0)
        assertEquals(1.0 / 3, PortionAmount.shown(1.0 / 3, null, byWeight = true), 0.0)
        assertEquals(81.3, PortionAmount.shown(1.0 / 3, weight, byWeight = true), 0.0)
        // Typing grams saves servings; the log keeps servings.
        assertEquals(0.5, PortionAmount.servings(122.0, 1.0, weight, byWeight = true)!!, 1e-9)
        assertEquals(2.0, PortionAmount.servings(2.0, 1.0, weight, byWeight = false)!!, 0.0)
        // Typing the weight it already shows doesn't change the servings behind it (a third stays a third).
        assertNull(PortionAmount.servings(81.3, 1.0 / 3, weight, byWeight = true))
        // Nothing, zero or a negative amount changes nothing.
        assertNull(PortionAmount.servings(0.0, 1.0, weight, byWeight = true))
        assertNull(PortionAmount.servings(-1.0, 1.0, null, byWeight = false))
        assertNull(PortionAmount.servings(Double.NaN, 1.0, null, byWeight = false))
        // Without a serving weight it's servings either way.
        assertEquals(3.0, PortionAmount.servings(3.0, 1.0, null, byWeight = true)!!, 0.0)
        assertEquals("mL", PortionAmount.unitName(Pair(250.0, "mL")))
        assertEquals("Grams", PortionAmount.unitName(weight))

        // Foods start the way they were logged; a recipe's weighed ingredients start in grams.
        val yoghurt = Food(name = "Yoghurt", kj = 400.0, cal = 96.0, p = 10.0, serve = "1 tub (170 g)")
        val toast = Food(name = "Toast", kj = 400.0, cal = 96.0, p = 3.0, serve = "1 slice")
        val weighed = Portion(id = "A", food = yoghurt, quantity = 1.0, setup = PortionSetup(baseID = yoghurt.id, byWeight = true))
        val servings = Portion(id = "B", food = yoghurt)
        val noWeight = Portion(id = "C", food = toast, setup = PortionSetup(baseID = toast.id, byWeight = true))
        val recipe = Portion(id = "D", food = Food(name = "Bowl", kj = 800.0, cal = 192.0, p = 13.0, recipeYield = 1.0,
            ingredients = listOf(Portion(id = "E", food = yoghurt), Portion(id = "F", food = toast))))
        val start = PortionAmount.startsByWeight(LogEntry(name = "Breakfast", items = listOf(weighed, servings, noWeight, recipe)))
        assertEquals(mapOf("A" to true, "E" to true), start)
    }

    /** Allergens a chain doesn't publish ship as "not stated" (unk, iOS 4de73e6), and an allergen filter leaves the item out. */
    @Test fun unstatedAllergensAreLeftOut() {
        fun item(diet: DietInfo) = Food(chain = "us-mcd", name = "Burger", kj = 2000.0, cal = 478.0, p = 26.0, diet = diet)
        val noPeanuts = DietFilter(setOf(DietOption.PEANUT))
        assertTrue(noPeanuts.allows(item(DietInfo(meat = listOf("beef"), al = listOf("milk")))))
        assertFalse(noPeanuts.allows(item(DietInfo(meat = listOf("beef"), al = listOf("milk"), unk = listOf("peanut")))))
        // Another allergen not stated doesn't hide it from a peanut filter.
        assertTrue(noPeanuts.allows(item(DietInfo(meat = listOf("beef"), al = listOf("milk"), unk = listOf("sesame")))))
        assertFalse(noPeanuts.allows(item(DietInfo(meat = listOf("beef")))))
    }

    /** Even Leanrrr parity with iOS: a backup can't switch the bank on, or open days on it, without Premium. */
    @Test fun backupCantUnlockTheBank() {
        val current = eat(1700.0, 15, eat(1700.0, 14, AppData(goalSets = listOf(goals))))
        val backup = current.copy(calorieBank = CalorieBank.Settings(limit = 1500.0, opened = listOf(dayKey(LocalDate.now()))))
        assertTrue(backup.isValid)
        val locked = AppStore.merged(current, AppStore.withoutLockedExtras(backup, unlocked = false))
        assertNull(locked.calorieBank)
        assertEquals(0.0, CalorieBank.extra(locked, goals, LocalDate.now()), 0.0)
        // A bank already on here keeps its own days, and gets none from the file.
        val on = current.copy(calorieBank = CalorieBank.Settings())
        assertEquals(CalorieBank.Settings(), AppStore.merged(on, AppStore.withoutLockedExtras(backup, unlocked = false)).calorieBank)
        // Unlocked, the file's open day comes across.
        val unlocked = AppStore.merged(current, AppStore.withoutLockedExtras(backup, unlocked = true))
        assertEquals(listOf(dayKey(LocalDate.now())), unlocked.calorieBank!!.opened)
    }

    /** Open days are bounded: none more than two days ahead, at most a year's worth, and older saved data is trimmed to fit. */
    @Test fun openDaysAreBounded() {
        val data = week()
        val ahead = data.copy(calorieBank = CalorieBank.Settings(opened = listOf("2026-12-18", "2026-12-21")))
        assertTrue(CalorieBank.isValid(ahead, today = day(19)))
        assertFalse(CalorieBank.isValid(ahead, today = day(18)))
        assertEquals(listOf("2026-12-18"), CalorieBank.withinLimits(ahead.calorieBank, today = day(18))!!.opened)
        val many = (0..CalorieBank.OPENED_LIMIT).map { dayKey(LocalDate.of(2020, 1, 1).plusDays(it.toLong())) }
        val tooMany = data.copy(calorieBank = CalorieBank.Settings(opened = many))
        assertFalse(CalorieBank.isValid(tooMany, today = day(18)))
        val trimmed = CalorieBank.withinLimits(tooMany.calorieBank, today = day(18))!!
        assertEquals(many.drop(1), trimmed.opened)
        assertNull(CalorieBank.withinLimits(null))
    }
}
