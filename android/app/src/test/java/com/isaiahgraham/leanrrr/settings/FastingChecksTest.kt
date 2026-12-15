package com.isaiahgraham.leanrrr.settings

import com.isaiahgraham.leanrrr.data.AppData
import com.isaiahgraham.leanrrr.data.Fast
import com.isaiahgraham.leanrrr.data.Fasting
import com.isaiahgraham.leanrrr.data.Food
import com.isaiahgraham.leanrrr.data.LeanrJson
import com.isaiahgraham.leanrrr.data.LogEntry
import com.isaiahgraham.leanrrr.data.Portion
import com.isaiahgraham.leanrrr.data.dayKey
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.ZoneId

/** The fasting checks from ios/Tests/AppChecks.swift (fastingChecks). */
class FastingChecksTest {
    /** Swift's Date(timeIntervalSinceReferenceDate: 800_000_000). */
    private val t0: Instant = Instant.ofEpochSecond(978_307_200L + 800_000_000L)
    private fun at(hours: Double): Instant = t0.plusMillis((hours * 3_600_000).toLong())
    private val zone = ZoneId.systemDefault()

    @Test fun fasting() {
        var data = AppData()
        assertTrue(Fasting.isValid(data) && Fasting.current(data) == null && Fasting.goal(data) == 16.0)
        assertEquals("16:8", Fasting.planName(16.0)); assertEquals("12:12", Fasting.planName(12.0)); assertEquals("24 h", Fasting.planName(24.0))
        // Start, a second start is refused.
        data = Fasting.starting(at(0.0), 16.0, now = at(0.0), data = data)!!
        assertNull(Fasting.starting(at(1.0), 16.0, now = at(1.0), data = data))
        assertTrue(Fasting.current(data)?.start == at(0.0) && Fasting.isValid(data))
        assertEquals(0.0, Fasting.stage(2.0).from, 0.0); assertEquals(4.0, Fasting.stage(5.0).from, 0.0); assertEquals(12.0, Fasting.stage(13.0).from, 0.0)
        // Ending within a minute drops it as a mis-tap; a real end keeps it.
        var tapped = Fasting.starting(at(0.0), 16.0, now = at(0.0), data = AppData())!!
        tapped = Fasting.ending(at(0.0).plusSeconds(30), tapped)!!
        assertNull(tapped.fasts)
        data = Fasting.ending(at(16.5), data)!!
        val first = Fasting.finished(data)[0]
        assertTrue(first.reachedGoal(at(20.0)) && Math.abs(first.hours(at(20.0)) - 16.5) < 0.0001 && Fasting.current(data) == null)
        // A past fast can't overlap another, and an edit can't either.
        assertNull(Fasting.adding(at(10.0), at(20.0), 16.0, now = at(40.0), data = data))
        data = Fasting.adding(at(24.0), at(38.0), 16.0, now = at(40.0), data = data)!!
        val second = Fasting.finished(data)[0]
        assertFalse(second.reachedGoal(at(40.0)))
        assertNull(Fasting.editing(second.id, at(16.0), at(38.0), now = at(40.0), data = data))
        data = Fasting.editing(second.id, at(21.0), at(38.0), now = at(40.0), data = data)!!
        assertTrue(Fasting.finished(data)[0].reachedGoal(at(40.0)))
        assertNull("end before start", Fasting.editing(second.id, at(30.0), at(25.0), now = at(40.0), data = data))
        // Week and streak: two fasts reaching 16 h on two days in a row.
        val week = Fasting.week(data, now = at(40.0))
        assertTrue(week.count == 2 && week.reached == 2 && Math.abs((week.longestHours ?: 0.0) - 17) < 0.0001)
        assertTrue(Fasting.streak(data, now = at(40.0), zone = zone) >= 1)
        // Starting from the last food is offered only after the last fast ended.
        val wrap = Portion(food = Food(chain = "mine", name = "Wrap", kj = 1000.0, cal = 240.0, p = 20.0))
        var fed = data.copy(logs = data.logs + (dayKey(at(39.0), zone) to listOf(LogEntry(name = "Wrap", items = listOf(wrap), time = at(39.0)))))
        assertEquals(at(39.0), Fasting.lastFood(fed, now = at(40.0), zone = zone))
        assertNull(Fasting.lastFood(fed, now = at(38.5), zone = zone))
        fed = Fasting.starting(at(39.0), 16.0, now = at(40.0), data = fed)!!
        assertNull(Fasting.foodDuring(Fasting.current(fed)!!, fed, now = at(41.0), zone = zone))
        val key = dayKey(at(39.0), zone)
        fed = fed.copy(logs = fed.logs + (key to fed.logs[key]!! + LogEntry(name = "Wrap", items = fed.logs[key]!![0].items, time = at(40.5))))
        assertEquals(at(40.5), Fasting.foodDuring(Fasting.current(fed)!!, fed, now = at(41.0), zone = zone))
        assertTrue(Fasting.isValid(fed))
        // Deleting, and a goal outside the range is invalid.
        data = Fasting.deleting(second.id, data)
        assertEquals(1, Fasting.finished(data).size)
        var odd = data.copy(fastGoal = 40.0)
        assertTrue(!Fasting.isValid(odd) && !odd.isValid)
        odd = data.copy(fastFrom = 1440)
        assertFalse(Fasting.isValid(odd))
        // The planned window wraps past midnight, and a missed planned start is offered until the planned fast is over.
        assertTrue(Fasting.startMinute(AppData()) == 20 * 60 && Fasting.endMinute(20 * 60, 16.0) == 12 * 60)
        assertTrue(Fasting.endMinute(19 * 60, 24.0) == 19 * 60 && Fasting.endMinute(30, 10.0) == 630)
        var planned = AppData(fastFrom = 20 * 60)
        val eightPM = at(100.0).atZone(zone).toLocalDate().atStartOfDay(zone).toInstant().plusSeconds(20 * 3600)
        assertEquals(eightPM, Fasting.missedStart(planned, now = eightPM.plusSeconds(3600), zone = zone))
        assertNull("planned fast over", Fasting.missedStart(planned, now = eightPM.plusSeconds(17 * 3600), zone = zone))
        assertEquals(eightPM.atZone(zone).minusDays(1).toInstant(), Fasting.lastPlannedStart(planned, now = eightPM.minusSeconds(3600), zone = zone))
        planned = Fasting.starting(eightPM, 16.0, now = eightPM.plusSeconds(60), data = planned)!!
        assertNull("already fasting", Fasting.missedStart(planned, now = eightPM.plusSeconds(3600), zone = zone))
        // Every plan length has a note, and the stepper's ends fall in the first and last.
        for (hours in 10..24) assertTrue(Fasting.note(hours.toDouble()).evidence.isNotEmpty())
        assertEquals(Fasting.note(10.0), Fasting.note(12.0))
        assertNotEquals(Fasting.note(16.0), Fasting.note(18.0))
        assertEquals(Fasting.note(20.0), Fasting.note(24.0))
        // Older data without fasting fields still decodes.
        val decoded = LeanrJson.decodeFromString(AppData.serializer(), LeanrJson.encodeToString(AppData.serializer(), AppData()))
        assertTrue(decoded.fasts == null && decoded.isValid)
        val round = LeanrJson.decodeFromString(AppData.serializer(), LeanrJson.encodeToString(AppData.serializer(), fed))
        assertEquals(fed.fasts, round.fasts)
    }

    /** The JSON is the same as Swift's Codable: dates in seconds since 2001, no "end" while a fast is going, iOS's field names. */
    @Test fun jsonMatchesIos() {
        val running = Fast(id = "0A1B2C3D-0000-4000-8000-000000000001", start = t0, goalHours = 16.0)
        val json = LeanrJson.parseToJsonElement(LeanrJson.encodeToString(AppData.serializer(), AppData(fasts = listOf(running), fastGoal = 16.0, fastFrom = 1200))).jsonObject
        val fast = json["fasts"]!!.jsonArray[0].jsonObject
        assertEquals(setOf("id", "start", "goalHours"), fast.keys)
        assertEquals(800_000_000.0, fast["start"]!!.jsonPrimitive.content.toDouble(), 0.0)
        assertEquals("1200", json["fastFrom"]!!.jsonPrimitive.content)
        // A file from an iPhone, including the old Today switch, reads back.
        val ios = """{"version":2,"foods":[],"meals":[],"tray":[],"logs":{},"goalSets":[{"id":"G","name":"Every day","values":{"cal":2200,"p":150},
            "minimums":["p"],"mealCal":500,"mealProtein":40}],"dayGoals":{},"fasts":[{"id":"F","start":800000000,"end":800057600,"goalHours":16}],
            "fastGoal":18,"fastingOn":true,"fastFrom":1230}"""
        val data = Json(from = LeanrJson) {}.decodeFromString(AppData.serializer(), ios)
        assertTrue(data.isValid)
        assertNotNull(data.fasts?.single()?.end)
        assertEquals(true, data.fastingOn)
        assertTrue(data.fasts!!.single().reachedGoal(Instant.now()))
        assertEquals(18.0, Fasting.goal(data), 0.0)
        assertEquals(1230, Fasting.startMinute(data))
    }

    @Test fun durationText() {
        assertEquals("13h 20m", Fasting.text(13 * 3600 + 20 * 60.0))
        assertEquals("16h", Fasting.text(16 * 3600.0))
        assertEquals("45m", Fasting.text(45 * 60.0))
        assertEquals("0m", Fasting.text(-5.0))
    }
}
