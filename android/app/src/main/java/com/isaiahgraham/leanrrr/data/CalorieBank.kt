package com.isaiahgraham.leanrrr.data

import kotlinx.serialization.Serializable
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters
import kotlin.math.max
import kotlin.math.min

/**
 * The calorie bank (Even Leanrrr): eat a bit under your target on some days and save the difference for a bigger meal
 * out later in the week. A port of CalorieBank.swift, kept free of Compose so the rules can be checked on their own.
 *
 * - The week runs Monday to Sunday, and the bank starts empty every Monday.
 * - Each day before today that has something logged adds what was left under its calorie target, at most [DAY_SAVE],
 *   so one barely-logged day can't fill the bank. A day over its target takes the difference back out.
 * - The bank never holds more than the weekly limit, or less than nothing.
 * - Nothing is spent until you open the bank on a day: that day's target becomes target + balance. What you don't eat
 *   of it stays banked; what you go over comes off the next day's balance, like any other day.
 * - Days without anything logged don't count either way, and nor do days logged under [FULL_DAY] of their target: those
 *   are far more likely a forgotten meal than eating that little, so forgetting to log doesn't bank calories.
 * - A day that saved [CHECK_ABOVE] or more is named on Today, so a meal missed there can be logged.
 *
 * Days are the log's day keys, so passing a fixed date makes every rule testable on any day of the week.
 */
object CalorieBank {
    /** Saved in AppData as "calorieBank": the same JSON names as iOS, so backups cross platforms. */
    @Serializable
    data class Settings(
        /** The most the bank holds in one week. */
        val limit: Double = DEFAULT_LIMIT,
        /** Days the bank was opened on ("2026-12-18"), kept for the last few weeks. */
        val opened: List<String> = emptyList(),
    )

    const val DEFAULT_LIMIT = 1000.0
    val LIMITS = listOf(500.0, 750.0, 1000.0, 1500.0)
    /** The most one day can add. */
    const val DAY_SAVE = 500.0
    /** A day logged under this share of its calorie target doesn't count: it's probably missing a meal. */
    const val FULL_DAY = 0.6
    /** A day that saved this much or more is worth checking for a missed meal. */
    const val CHECK_ABOVE = 400.0
    /** Days the bank was opened on are kept this long, then dropped. */
    const val KEEP_DAYS = 35L

    fun isOn(data: AppData): Boolean = data.calorieBank != null

    /** The days of `date`'s week before `date`, Monday first. Empty on a Monday. */
    fun earlierDays(before: LocalDate): List<String> {
        val monday = before.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        return generateSequence(monday) { it.plusDays(1) }.takeWhile { it < before }.map(::dayKey).toList()
    }

    /** One earlier day's part in the balance: what it added (or, when negative, took away). */
    data class Day(val day: String, val saved: Double)

    /** What's banked going into a day, and what each counted earlier day of its week added or took. */
    data class Ledger(val balance: Double, val days: List<Day>)

    /** What's banked going into `date`, and each counted day's part in it. Zero and no days when the bank is off. */
    fun ledger(data: AppData, goals: Goals, before: LocalDate): Ledger {
        val settings = data.calorieBank ?: return Ledger(0.0, emptyList())
        var balance = 0.0
        val days = mutableListOf<Day>()
        for (day in earlierDays(before)) {
            val items = (data.logs[day] ?: emptyList()).flatMap { it.items }
            if (items.isEmpty()) continue
            val target = (data.dayGoals[day] ?: goals).values["cal"] ?: continue
            val eaten = Nutrition(items).cal
            if (eaten < target * FULL_DAY) continue
            // The same on a day the bank was open: its target was target + balance, so what's left of that is
            // balance + (target - eaten), and going over takes from the balance.
            val next = min(settings.limit, max(0.0, balance + min(target - eaten, DAY_SAVE)))
            days += Day(day, next - balance)
            balance = next
        }
        return Ledger(balance, days)
    }

    fun balance(data: AppData, goals: Goals, before: LocalDate): Double = ledger(data, goals, before).balance

    /** The day that saved the most, when it saved [CHECK_ABOVE] or more, to check for a meal that wasn't logged. */
    fun dayToCheck(data: AppData, goals: Goals, before: LocalDate): Day? =
        ledger(data, goals, before).days.filter { it.saved >= CHECK_ABOVE }.maxByOrNull { it.saved }

    fun isOpen(data: AppData, day: String): Boolean = data.calorieBank?.opened?.contains(day) == true

    /** The calories the bank adds to `date`'s target: its balance when the bank is open that day, otherwise nothing. */
    fun extra(data: AppData, goals: Goals, on: LocalDate): Double =
        if (!isOpen(data, dayKey(on))) 0.0 else balance(data, goals, on)

    fun extra(data: AppData, goals: Goals, now: Instant, zone: ZoneId = ZoneId.systemDefault()): Double =
        extra(data, goals, now.atZone(zone).toLocalDate())

    /** Opens or closes the bank for a day, and drops days older than [KEEP_DAYS]. Unchanged while the bank is off. */
    fun setting(open: Boolean, on: LocalDate, data: AppData): AppData {
        val settings = data.calorieBank ?: return data
        val day = dayKey(on)
        val oldest = dayKey(on.minusDays(KEEP_DAYS))
        val opened = (settings.opened.filter { it != day } + (if (open) listOf(day) else emptyList())).filter { it >= oldest }.sorted()
        return data.copy(calorieBank = settings.copy(opened = opened))
    }

    /** The most days kept as opened: far more than [KEEP_DAYS], since a merge joins two copies' lists before either drops old ones. */
    const val OPENED_LIMIT = 366
    /** How far ahead of today a day may be opened: the bank only opens on today, and two days covers time zones apart. */
    const val DAYS_AHEAD = 2L

    fun isValid(data: AppData, today: LocalDate = LocalDate.now()): Boolean {
        val settings = data.calorieBank ?: return true
        val latest = dayKey(today.plusDays(DAYS_AHEAD))
        return settings.limit.isFinite() && settings.limit in LIMITS && settings.opened.size <= OPENED_LIMIT &&
            settings.opened.all { isDayKey(it) && it <= latest }
    }

    /** The settings with days opened too far ahead closed and only the latest [OPENED_LIMIT] kept, so saved data that was fine before these limits still loads. */
    fun withinLimits(settings: Settings?, today: LocalDate = LocalDate.now()): Settings? {
        settings ?: return null
        val latest = dayKey(today.plusDays(DAYS_AHEAD))
        return settings.copy(opened = settings.opened.filter { it <= latest }.sorted().takeLast(OPENED_LIMIT))
    }

    /** Both copies' open days, for a merge. A copy with the bank off takes the other's settings. */
    fun merged(current: Settings?, incoming: Settings?): Settings? {
        if (current == null) return incoming
        if (incoming == null) return current
        return current.copy(opened = (current.opened + incoming.opened).toSet().sorted())
    }
}

/** Turns the calorie bank on (with the default weekly limit) or off. Off forgets which days it was opened. */
fun AppStore.setCalorieBank(on: Boolean): Boolean {
    if (on == CalorieBank.isOn(data)) return true
    return change { it.copy(calorieBank = if (on) CalorieBank.Settings() else null) }
}

fun AppStore.setCalorieBankLimit(limit: Double): Boolean {
    if (limit !in CalorieBank.LIMITS || data.calorieBank == null) return false
    return change { state -> state.copy(calorieBank = state.calorieBank?.copy(limit = limit)) }
}

/** Adds what's banked to today's target, or takes it back off. */
fun AppStore.openCalorieBank(open: Boolean, on: LocalDate = LocalDate.now()): Boolean {
    if (!CalorieBank.isOn(data) || CalorieBank.isOpen(data, dayKey(on)) == open) return false
    return change(undo = if (open) "Used banked calories" else null) { CalorieBank.setting(open, on, it) }
}
