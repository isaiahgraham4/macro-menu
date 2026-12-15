package com.isaiahgraham.leanrrr.data

import kotlinx.serialization.Serializable
import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.roundToLong

// A port of Fasting.swift, plus the fasting parts of AppStore.swift as AppStore extensions. Kotlin's data classes are
// immutable, so each change returns the new AppData, or null where Swift's version returns false.

/** One fast: when it started, when it ended (null while it's still going) and how many hours it aimed for. Same JSON as iOS. */
@Serializable
data class Fast(
    val id: String = newId(),
    val start: AppleInstant,
    val end: AppleInstant? = null,
    val goalHours: Double,
) {
    val isValid: Boolean
        get() = goalHours.isFinite() && goalHours in Fasting.GOAL_RANGE && DateLimits.isSane(start) &&
            (end?.let { it > start && Duration.between(start, it).seconds <= Fasting.LONGEST_FAST && DateLimits.isSane(it) } ?: true)

    /** How long it has gone on, or went on once ended, in seconds. */
    fun length(now: Instant): Double = max(0.0, seconds(start, end ?: now))
    fun hours(now: Instant): Double = length(now) / 3600
    fun reachedGoal(now: Instant): Boolean = length(now) >= goalHours * 3600
    /** When the goal is (or was) reached. */
    val goalTime: Instant get() = start.plusMillis((goalHours * 3_600_000).roundToLong())
}

/** Seconds from one instant to another, with the fraction. */
internal fun seconds(from: Instant, to: Instant): Double = Duration.between(from, to).toNanos() / 1e9

/**
 * Time-restricted eating: a fast timer with a goal, a log of past fasts and what the research says about them.
 * It lives in Settings → Fasting, and is kept apart from food so it never touches calories or macros.
 */
object Fasting {
    const val DEFAULT_GOAL = 16.0
    val GOAL_RANGE = 10.0..24.0
    /** The usual plans: hours fasting, with the rest of the day as the eating window. */
    val plans = listOf(12.0, 14.0, 16.0, 18.0, 20.0)
    /** Nothing longer than a week is kept, so a timer left running by mistake can't sit in the log forever (seconds). */
    const val LONGEST_FAST = 7L * 24 * 3600
    const val HISTORY_LIMIT = 500
    /** An ended fast shorter than this was a mis-tap, so it's dropped rather than logged (seconds). */
    const val SHORTEST = 60L

    /** The fast usually starts at 8 pm, which puts a 16 hour fast's end at midday. */
    const val DEFAULT_START = 20 * 60
    const val MINUTES_IN_DAY = 24 * 60

    fun goal(data: AppData): Double = data.fastGoal ?: DEFAULT_GOAL
    /** When the daily fast is planned to start, in minutes after midnight. */
    fun startMinute(data: AppData): Int = data.fastFrom ?: DEFAULT_START
    /** When the planned fast ends and eating starts, in minutes after midnight. */
    fun endMinute(start: Int, hours: Double): Int = (start + (hours * 60).roundToInt()) % MINUTES_IN_DAY

    /** "8:00 pm" for 1200, in the phone's own clock format. */
    fun clockText(minute: Int): String {
        val m = ((minute % MINUTES_IN_DAY) + MINUTES_IN_DAY) % MINUTES_IN_DAY
        return LocalTime.of(m / 60, m % 60).format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT))
    }

    /** A time as "8:00 pm", in the phone's own clock format. */
    fun timeText(time: Instant, zone: ZoneId = ZoneId.systemDefault()): String =
        time.atZone(zone).toLocalTime().format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT))

    /** The latest time the planned fast started, today or yesterday. */
    fun lastPlannedStart(data: AppData, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Instant {
        val today = now.atZone(zone).toLocalDate().atStartOfDay(zone).plusSeconds(startMinute(data) * 60L)
        return if (!today.toInstant().isAfter(now)) today.toInstant() else today.minusDays(1).toInstant()
    }

    /**
     * The planned start, when it has passed without a fast being started and the planned fast isn't over yet, so the timer can
     * offer to start the fast from then.
     */
    fun missedStart(data: AppData, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Instant? {
        if (current(data) != null) return null
        val start = lastPlannedStart(data, now, zone)
        val since = seconds(start, now)
        val lastEnd = finished(data).mapNotNull { it.end }.maxOrNull()
        if (since < SHORTEST || since >= goal(data) * 3600 || (lastEnd != null && lastEnd > start)) return null
        return start
    }

    fun current(data: AppData): Fast? = data.fasts?.lastOrNull { it.end == null }
    /** Ended fasts, newest first. */
    fun finished(data: AppData): List<Fast> = (data.fasts ?: emptyList()).filter { it.end != null }.sortedByDescending { it.start }

    fun isValid(data: AppData): Boolean {
        val fasts = data.fasts ?: emptyList()
        return fasts.all { it.isValid } && fasts.count { it.end == null } <= 1 && fasts.map { it.id }.toSet().size == fasts.size &&
            fasts.size <= HISTORY_LIMIT && (data.fastGoal?.let { it.isFinite() && it in GOAL_RANGE } ?: true) &&
            (data.fastFrom?.let { it in 0 until MINUTES_IN_DAY } ?: true)
    }

    /** "16:8" for a 16 hour fast, or "24 h" for a whole day. */
    fun planName(hours: Double): String {
        val whole = hours.roundToInt()
        return if (whole >= 24) "24 h" else "$whole:${24 - whole}"
    }

    /** "13h 20m" (Duration's narrow units on iOS). */
    fun text(seconds: Double): String {
        val minutes = (max(0.0, seconds) / 60).roundToLong()
        val h = minutes / 60; val m = minutes % 60
        return when {
            h > 0 && m > 0 -> "${h}h ${m}m"
            h > 0 -> "${h}h"
            else -> "${m}m"
        }
    }

    // Changes

    /** Starts a fast unless one is already going. A start in the future is moved to now. */
    fun starting(at: Instant, goal: Double, now: Instant = Instant.now(), data: AppData): AppData? {
        val start = minOf(at, now)
        val fast = Fast(start = start, goalHours = goal)
        if (current(data) != null || goal !in GOAL_RANGE || seconds(at, now) > LONGEST_FAST || overlaps(fast, data.fasts ?: emptyList(), now)) return null
        return data.copy(fasts = trimmed((data.fasts ?: emptyList()) + fast))
    }

    /** Ends the running fast. One ended within a minute of starting is dropped, as a mis-tap. */
    fun ending(at: Instant, data: AppData): AppData? {
        val fasts = data.fasts?.toMutableList() ?: return null
        val index = fasts.indexOfLast { it.end == null }.takeIf { it >= 0 } ?: return null
        val length = seconds(fasts[index].start, at)
        if (length > LONGEST_FAST) return null
        if (length < SHORTEST) fasts.removeAt(index) else fasts[index] = fasts[index].copy(end = at)
        return data.copy(fasts = fasts.ifEmpty { null })
    }

    /** Changes a fast's times. The end must come after the start, and nothing may start in the future. */
    fun editing(id: String, start: Instant, end: Instant?, goal: Double? = null, now: Instant = Instant.now(), data: AppData): AppData? {
        val fasts = data.fasts ?: return null
        val index = fasts.indexOfFirst { it.id == id }.takeIf { it >= 0 } ?: return null
        if (start > now) return null
        val fast = fasts[index].copy(start = start, end = end?.let { minOf(it, now) }, goalHours = goal ?: fasts[index].goalHours)
        if (!fast.isValid || fast.length(now) > LONGEST_FAST || overlaps(fast, fasts, now)) return null
        return data.copy(fasts = fasts.replace(index, fast))
    }

    /** Logs a fast that has already ended. It can't overlap another fast or end in the future. */
    fun adding(start: Instant, end: Instant, goal: Double, now: Instant = Instant.now(), data: AppData): AppData? {
        val fast = Fast(start = start, end = end, goalHours = goal)
        if (!fast.isValid || end > now || seconds(start, end) < SHORTEST || overlaps(fast, data.fasts ?: emptyList(), now)) return null
        return data.copy(fasts = trimmed((data.fasts ?: emptyList()) + fast))
    }

    /** Whether a fast shares any time with another one in the list. */
    fun overlaps(fast: Fast, others: List<Fast>, now: Instant): Boolean {
        val end = fast.end ?: now
        return others.any { it.id != fast.id && it.start < end && (it.end ?: now) > fast.start }
    }

    fun deleting(id: String, data: AppData): AppData {
        val fasts = data.fasts ?: return data
        return data.copy(fasts = fasts.filter { it.id != id }.ifEmpty { null })
    }

    /** Keeps the newest fasts, and always the running one. */
    private fun trimmed(fasts: List<Fast>): List<Fast> =
        if (fasts.size <= HISTORY_LIMIT) fasts else fasts.sortedBy { it.start }.takeLast(HISTORY_LIMIT)

    // Reading the log

    /** The last food logged today or yesterday, if it was eaten before now. A fast can start from it. */
    fun lastFood(data: AppData, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Instant? {
        val lastEnd = finished(data).mapNotNull { it.end }.maxOrNull()
        return recentEntries(data, now, zone).map { it.time }
            .filter { it <= now && (lastEnd == null || it > lastEnd) && seconds(it, now) < 24 * 3600 }.maxOrNull()
    }

    /** The first food logged after a running fast began, so the timer can offer to end the fast then. */
    fun foodDuring(fast: Fast, data: AppData, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Instant? {
        if (fast.end != null) return null
        return recentEntries(data, now, zone).map { it.time }.filter { seconds(fast.start, it) >= SHORTEST && it <= now }.minOrNull()
    }

    private fun recentEntries(data: AppData, now: Instant, zone: ZoneId): List<LogEntry> {
        val yesterday = now.atZone(zone).minusDays(1).toInstant()
        return listOf(now, yesterday).flatMap { data.logs[dayKey(it, zone)] ?: emptyList() }
    }

    data class Week(val count: Int, val reached: Int, val averageHours: Double?, val longestHours: Double?)

    /** Fasts that ended in the last seven days. */
    fun week(data: AppData, now: Instant = Instant.now()): Week {
        val since = now.minusSeconds(7L * 24 * 3600)
        val fasts = finished(data).filter { (it.end ?: now) > since }
        val hours = fasts.map { it.hours(now) }
        return Week(fasts.size, fasts.count { it.reachedGoal(now) }, if (hours.isEmpty()) null else hours.average(), hours.maxOrNull())
    }

    /**
     * Days in a row ending with a fast that reached its goal, counted by the day each fast ended.
     * Today doesn't break the run until it's over, so a streak still shows while today's fast is going.
     */
    fun streak(data: AppData, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Int {
        val days = finished(data).filter { it.reachedGoal(now) }.mapNotNull { f -> f.end?.let { dayKey(it, zone) } }.toSet()
        var day = now.atZone(zone).toLocalDate()
        if (dayKey(day) !in days) day = day.minusDays(1)
        var count = 0
        while (dayKey(day) in days) { count += 1; day = day.minusDays(1) }
        return count
    }

    // What happens during a fast

    data class Stage(val from: Double, val title: String, val detail: String)

    /** Rough stages from the research on the metabolic switch (Anton et al. 2018; de Cabo and Mattson 2019). */
    val stages = listOf(
        Stage(0.0, "Digesting", "Your body is still using energy from your last meal."),
        Stage(4.0, "Running on stored glucose", "Blood sugar settles and the liver releases its stored glucose (glycogen) to keep you going."),
        Stage(12.0, "Metabolic switch",
            "For most people the liver's glycogen runs low after about 12 hours. The body turns to fat, breaking it into fatty acids and ketones for energy."),
    )

    fun stage(hours: Double): Stage = stages.lastOrNull { hours >= it.from } ?: stages[0]

    // What each plan length is good for

    /** What the trials found for fasts of about this length, shown under the plan when it's picked. */
    data class PlanNote(val title: String, val goodFor: String, val evidence: List<String>)

    fun note(hours: Double): PlanNote = when (hours.roundToInt()) {
        in Int.MIN_VALUE..12 -> PlanNote("A gentle start", "Building the habit and cutting out late-night snacks.", listOf(
            "Few trials test a 12 hour fast on its own, so expect small changes. Many adults spread their eating over 15 hours or more a day, so even this can shorten it (Cell Metabolism 2015).",
            "Around 12 hours is when most people's liver glycogen runs low and the body starts using more fat for energy (Obesity 2018).",
        ))
        in 13..15 -> PlanNote("A 10 hour eating window", "Blood sugar, blood pressure and cholesterol, especially with metabolic syndrome.", listOf(
            "In 19 adults with metabolic syndrome, 12 weeks of a 10 hour window lowered weight, belly fat, blood pressure and cholesterol. There was no comparison group (Cell Metabolism 2020).",
            "In a randomised trial of 108 adults with metabolic syndrome, an 8 to 10 hour window on top of usual care gave a small drop in HbA1c (long-term blood sugar) and a little more weight loss over 3 months (Annals of Internal Medicine 2024).",
        ))
        in 16..17 -> PlanNote("16:8, the most studied plan", "Eating a bit less without counting, and blood pressure.", listOf(
            "Eating only from 10 am to 6 pm, 23 adults with obesity ate about 340 Cal a day less, lost about 2.6% of their weight in 12 weeks and lowered systolic blood pressure by 7 mmHg (Nutrition and Healthy Aging 2018).",
            "With calories cut too, eating from 7 am to 3 pm led to 2.3 kg more weight loss than a 12 hour window over 14 weeks, and lower diastolic blood pressure (JAMA Internal Medicine 2022).",
            "On its own, with no other changes, 16:8 did no better for weight than three meals a day, and a little more lean mass was lost (JAMA Internal Medicine 2020).",
        ))
        in 18..19 -> PlanNote("A 6 hour eating window", "Insulin sensitivity, and eating less.", listOf(
            "Adults with obesity who ate only from 1 pm to 7 pm ate about 550 Cal a day less, lost about 3% of their weight in 8 weeks and had less insulin resistance (Cell Metabolism 2020).",
            "Men with prediabetes who ate within 6 hours and finished before 3 pm had better insulin sensitivity and blood pressure after 5 weeks, without losing weight (Cell Metabolism 2018).",
        ))
        else -> PlanNote("A 4 hour window or longer", "The same as a 6 hour window in trials so far, but harder to keep up.", listOf(
            "Eating only from 3 pm to 7 pm gave the same weight loss and insulin results as a 6 hour window over 8 weeks, with no extra benefit (Cell Metabolism 2020).",
            "Fasting a whole day is closer to alternate-day fasting, which did only slightly better than cutting calories every day in short trials (BMJ 2025).",
            "It's harder to reach your protein target in a short window. Talk to your doctor first if you take daily medicine.",
        ))
    }

    /** A line on when the eating window ends, since earlier windows did better for blood sugar in trials. */
    fun timingNote(startMinute: Int): String = when {
        startMinute <= 15 * 60 && startMinute >= 11 * 60 ->
            "Your eating window ends by 3 pm, like the early windows that did best for blood sugar and blood pressure in trials (Cell Metabolism 2018, JAMA Internal Medicine 2022)."
        startMinute > 20 * 60 || startMinute < 5 * 60 ->
            "Your eating window ends late. Most trials stopped eating by 7 pm, and one ended it at least 3 hours before bed (Annals of Internal Medicine 2024)."
        else ->
            "Most trials ended eating between 3 pm and 7 pm. Windows that end earlier did a little better for blood sugar (Cell Metabolism 2018, JAMA Internal Medicine 2022)."
    }

    /** The research in a few lines, shown above the details. */
    val summary = listOf(
        "Fasting mostly works by making it easier to eat less. With the same calories, it does about as well as an ordinary diet (BMJ 2025, NEJM 2022).",
        "Eating windows of 6 to 10 hours improved blood sugar, insulin or blood pressure in small trials, mostly in people with prediabetes or metabolic syndrome.",
        "Windows that end in the afternoon did better for blood sugar than ones that run late.",
        "Going below 6 hours added nothing in trials so far. Keep your protein up, since one 16:8 trial saw more lean mass lost.",
        "Most trials were small and lasted weeks or months, so the long-term effects aren't known yet.",
    )

    // Sources

    val sources: List<Pair<String, String>> = listOf(
        "Semnani-Azad et al., BMJ 2025: intermittent fasting vs other diets, 99 trials" to "https://pmc.ncbi.nlm.nih.gov/articles/PMC12175170/",
        "Liu et al., NEJM 2022: calorie restriction with or without time-restricted eating" to "https://pubmed.ncbi.nlm.nih.gov/35443107/",
        "Lowe et al., JAMA Internal Medicine 2020: 16:8 eating and weight loss" to "https://pubmed.ncbi.nlm.nih.gov/32986097/",
        "Sutton et al., Cell Metabolism 2018: early time-restricted eating in prediabetes" to "https://pmc.ncbi.nlm.nih.gov/articles/PMC5990470/",
        "Anton et al., Obesity 2018: flipping the metabolic switch" to "https://pmc.ncbi.nlm.nih.gov/articles/PMC5783752/",
        "Cienfuegos et al., Cell Metabolism 2020: 4 and 6 hour eating windows" to "https://pmc.ncbi.nlm.nih.gov/articles/PMC9407646/",
        "Wilkinson et al., Cell Metabolism 2020: a 10 hour eating window in metabolic syndrome" to "https://pmc.ncbi.nlm.nih.gov/articles/PMC6953486/",
        "Manoogian et al., Annals of Internal Medicine 2024: an 8 to 10 hour window in metabolic syndrome" to "https://pubmed.ncbi.nlm.nih.gov/39348690/",
        "Gabel et al., Nutrition and Healthy Aging 2018: an 8 hour eating window" to "https://pmc.ncbi.nlm.nih.gov/articles/PMC6004924/",
        "Jamshed et al., JAMA Internal Medicine 2022: eating from 7 am to 3 pm" to "https://pmc.ncbi.nlm.nih.gov/articles/PMC9361187/",
        "Gill and Panda, Cell Metabolism 2015: how long people really eat each day" to "https://pmc.ncbi.nlm.nih.gov/articles/PMC4635036/",
        "Johns Hopkins Medicine: de Cabo and Mattson's NEJM 2019 fasting review" to
            "https://www.hopkinsmedicine.org/news/newsroom/news-releases/2019/12/intermittent-fasting-live-fast-live-longer",
        "healthdirect (Australian Government): intermittent fasting" to "https://www.healthdirect.gov.au/intermittent-fasting",
    )
}

// The fasting parts of AppStore.swift.

/** Starts a fast, from now or an earlier time such as the last food logged. */
fun AppStore.startFast(at: Instant = Instant.now()): Boolean {
    if (Fasting.current(data) != null) return false
    if (Fasting.starting(at, Fasting.goal(data), data = data) == null) return false
    return change { Fasting.starting(at, Fasting.goal(it), data = it) ?: it }
}

/** Ends the running fast. The banner offers to undo it, so a mis-tap doesn't lose the fast. */
fun AppStore.endFast(at: Instant = Instant.now()): Boolean {
    val fast = Fasting.current(data) ?: return false
    if (Fasting.ending(at, data) == null) return false
    return change(undo = "Ended your fast after ${Fasting.text(seconds(fast.start, at))}") { Fasting.ending(at, it) ?: it }
}

fun AppStore.editFast(id: String, start: Instant, end: Instant?, goal: Double? = null): Boolean {
    if (Fasting.editing(id, start, end, goal, data = data) == null) return false
    return change { Fasting.editing(id, start, end, goal, data = it) ?: it }
}

/** Logs a fast that has already ended, such as one kept before using Leanrrr. */
fun AppStore.addFast(start: Instant, end: Instant, goal: Double): Boolean {
    if (Fasting.adding(start, end, goal, data = data) == null) return false
    return change { Fasting.adding(start, end, goal, data = it) ?: it }
}

fun AppStore.deleteFast(id: String): Boolean = change(undo = "Deleted a fast") { Fasting.deleting(id, it) }

/** Saves the fasting goal. A fast already going keeps the goal it started with unless `current` is set. */
fun AppStore.setFastGoal(hours: Double, current: Boolean = true): Boolean {
    if (!hours.isFinite()) return false
    val rounded = Math.round(hours).toDouble()
    if (rounded !in Fasting.GOAL_RANGE) return false
    return change { state ->
        val fasts = state.fasts
        val index = fasts?.indexOfLast { it.end == null } ?: -1
        state.copy(fastGoal = rounded, fasts = if (current && fasts != null && index >= 0) fasts.replace(index, fasts[index].copy(goalHours = rounded)) else fasts)
    }
}

/** Saves when the daily fast usually starts, in minutes after midnight, to the nearest 15 minutes. */
fun AppStore.setFastStart(minute: Int): Boolean {
    val rounded = (((minute / 15.0).roundToInt() * 15) % Fasting.MINUTES_IN_DAY + Fasting.MINUTES_IN_DAY) % Fasting.MINUTES_IN_DAY
    return change { it.copy(fastFrom = rounded) }
}
