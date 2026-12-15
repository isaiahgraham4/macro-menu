package com.isaiahgraham.leanrrr.data

import com.isaiahgraham.leanrrr.feature.progress.WeightTrend
import kotlinx.serialization.builtins.ListSerializer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import java.time.temporal.ChronoUnit

/**
 * Limits on what menu files, downloads and backups can hold: links open only as web pages, figures and recipe depth are
 * bounded, modifier keys are unique and dates stay in a range the day and trend maths can handle. Every bundled food passes.
 */
class ImportLimitsTest {
    private fun food(cal: Double = 500.0, nut: Map<String, Double>? = null, modifiers: List<Modifier>? = null) =
        Food(name = "Test", kj = cal * 4.184, cal = cal, p = 30.0, nut = nut, modifiers = modifiers)

    private fun mod(key: String, kj: Double = -200.0) = Modifier(key = key, id = key, kind = "r", name = "No $key", kj = kj, p = 0.0)

    @Test fun webLinksOpenOnlyAsWebPages() {
        assertEquals("https://www.kfc.com.au/nutrition", WebLink.safe("https://www.kfc.com.au/nutrition"))
        assertEquals("http://www.menchies.ca/frozen-yogurt-flavours", WebLink.safe("http://www.menchies.ca/frozen-yogurt-flavours"))
        assertEquals("HTTP://example.com/", WebLink.safe("HTTP://example.com/"))
        for (bad in listOf("leanr://scan", "tel:000", "intent://x#Intent;scheme=leanr;end", "javascript:alert(1)", "file:///data/x",
            "mailto:a@b.c", "https://", "https://user@example.com/", "", "   ", "not a url")) {
            assertNull(bad, WebLink.safe(bad))
        }
        assertNull(WebLink.safe(null))
    }

    @Test fun figuresAreBounded() {
        assertTrue(food(cal = 7245.0).isValid)
        assertFalse(food(cal = 1e9).isValid)
        assertFalse(food().copy(p = Food.MAX_FIGURE + 1).isValid)
        assertTrue(food(nut = mapOf("sodium" to 1_094_000.0)).isValid)
        assertFalse(food(nut = mapOf("sodium" to 1e12)).isValid)
        assertFalse(food(nut = mapOf("sodium" to Double.POSITIVE_INFINITY)).isValid)
        assertFalse(food().copy(recipeYield = 1e6).isValid)
        assertFalse(Goals(values = mapOf("cal" to 1e19)).isValid)
        assertFalse(food(modifiers = listOf(mod("r:sauce", kj = -1e12))).isValid)
    }

    @Test fun modifierKeysAreUnique() {
        assertTrue(food(modifiers = listOf(mod("r:sauce"), mod("r:cheese"))).isValid)
        assertFalse(food(modifiers = listOf(mod("r:sauce"), mod("r:sauce"))).isValid)
        // Once per kind, as on iOS.
        assertTrue(food(modifiers = listOf(mod("sauce"), mod("sauce").copy(kind = "a", kj = 200.0))).isValid)
        assertFalse(food(modifiers = listOf(mod("r:sauce", kj = Double.NaN))).isValid)
    }

    @Test fun recipesNestOnlySoDeep() {
        fun nested(levels: Int): Food = (0 until levels).fold(food()) { inner, _ -> food().copy(ingredients = listOf(Portion(food = inner))) }
        assertTrue(nested(Food.MAX_RECIPE_DEPTH).isValid)
        assertFalse(nested(Food.MAX_RECIPE_DEPTH + 1).isValid)
        assertFalse(nested(150).isValid)
        assertFalse(SavedMeal(name = "Deep", items = listOf(Portion(food = nested(150)))).isValid)
    }

    @Test fun datesAndDayKeysStayInRange() {
        val far = Instant.ofEpochSecond(31556889850000000)
        assertFalse(WeightEntry(date = far, kg = 80.0).isValid)
        assertFalse(WeightEntry(date = Instant.parse("1999-12-31T00:00:00Z"), kg = 80.0).isValid)
        assertFalse(WeightEntry(date = Instant.now().plusSeconds(3 * 24 * 3600), kg = 80.0).isValid)
        assertTrue(WeightEntry(date = Instant.parse("2026-01-01T00:00:00Z"), kg = 80.0).isValid)
        assertFalse(LogEntry(name = "x", items = listOf(Portion(food = food())), time = far).isValid)
        assertFalse(WaterSip(time = far, millilitres = 250.0).isValid)
        assertFalse(BodyMeasurement(date = far, values = mapOf("waist" to 80.0)).isValid)
        assertFalse(WeightGoal(kg = 70.0, startKg = 80.0, set = far).isValid)
        assertFalse(Fast(start = far, goalHours = 16.0).isValid)
        assertTrue(isDayKey("2026-12-18"))
        for (bad in listOf("2026-13-45", "9999-99-99", "0001-01-01", "2026-02-30", "Friday")) assertFalse(bad, isDayKey(bad))
        // A backup with such a weigh-in isn't valid, and the trend skips it rather than throwing.
        assertFalse(AppData(weights = listOf(WeightEntry(date = far, kg = 80.0))).isValid)
        val start = Instant.parse("2026-01-01T00:00:00Z")
        val points = WeightTrend.points(listOf(WeightEntry(date = start, kg = 80.0), WeightEntry(date = far, kg = 90.0),
            WeightEntry(date = start.plus(ChronoUnit.DAYS.duration.multipliedBy(2_000_000_000)), kg = 90.0)), ZoneOffset.UTC)
        assertEquals(1, points.size)
    }

    /** Saved data or a backup holding such a weigh-in still loads, with that weigh-in left out. */
    @Test fun outOfRangeRecordsAreDropped() {
        val good = WeightEntry(date = Instant.parse("2026-01-01T00:00:00Z"), kg = 80.0)
        val far = Instant.ofEpochSecond(31556889850000000)
        val data = AppData(weights = listOf(good, WeightEntry(date = far, kg = 90.0)),
            logs = mapOf("2026-12-01" to listOf(LogEntry(name = "x", items = listOf(Portion(food = food())), time = far)), "2026-13-45" to emptyList()),
            waterSips = listOf(WaterSip(time = far, millilitres = 250.0)),
            calorieBank = CalorieBank.Settings(opened = listOf("2026-12-01", "2999-01-01")))
        assertFalse(data.isValid)
        val dropped = data.droppingOutOfRangeDates(now = Instant.parse("2026-12-15T00:00:00Z"))
        assertTrue(dropped.isValid)
        assertEquals(listOf(good), dropped.weights)
        assertEquals(mapOf("2026-12-01" to emptyList<LogEntry>()), dropped.logs)
        assertEquals(emptyList<WaterSip>(), dropped.waterSips)
        assertEquals(listOf("2026-12-01"), dropped.calorieBank!!.opened)
        // Data within its limits comes back as it was.
        val fine = AppData(weights = listOf(good))
        assertEquals(fine, fine.droppingOutOfRangeDates())
    }

    @Test(timeout = 10_000) fun longGapsStayQuick() {
        val first = WeightEntry(date = Instant.parse("2000-01-02T00:00:00Z"), kg = 80.0)
        val last = WeightEntry(date = Instant.parse("2026-12-01T00:00:00Z"), kg = 70.0)
        val points = WeightTrend.points(listOf(first, last), ZoneOffset.UTC)
        assertEquals(2, points.size)
        assertEquals(70.0, points.last().trend, 0.05)
    }

    /** The shipped menu, supermarket and everyday foods (copied from ios/MacroMenu at build time) all pass the new checks. */
    @Test fun bundledFoodsStillPass() {
        val dir = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
            .map { File(it, "ios/MacroMenu") }.firstOrNull { it.isDirectory } ?: return
        var checked = 0
        for (file in dir.listFiles { f -> f.name.endsWith(".json") }!!.sortedBy { it.name }) {
            val text = file.readText()
            val foods = when {
                file.name.startsWith("MenuData") || file.name.startsWith("SupermarketFoods") -> {
                    val catalog = LeanrJson.decodeFromString(MenuCatalog.serializer(), text)
                    for (chain in catalog.chains) chain.url?.let { assertTrue("${file.name} ${chain.id} $it", WebLink.safe(it) != null) }
                    catalog.foods
                }
                file.name == "GenericFoods.json" || file.name == "SurveyFoods.json" -> LeanrJson.decodeFromString(ListSerializer(Food.serializer()), text)
                else -> continue
            }
            for (f in foods) assertTrue("${file.name} ${f.id}", f.isValid)
            checked += foods.size
        }
        assertTrue(checked > 10_000)
    }
}
