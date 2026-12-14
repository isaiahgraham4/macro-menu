package com.isaiahgraham.leanrrr.feature.progress

import android.content.Context
import android.content.Intent
import android.net.Uri
import com.isaiahgraham.leanrrr.data.AppData
import com.isaiahgraham.leanrrr.data.Moment
import com.isaiahgraham.leanrrr.data.Prefs
import java.time.Duration
import java.time.Instant

/**
 * When to ask for a Google Play rating: right after a moment worth being proud of has finished on screen, once someone has
 * used the app for a while (a port of ReviewPrompt.swift). Google Play limits how often its review sheet shows and may skip
 * it; these rules keep Leanrrr well inside that, so the ask lands on good days rather than the first one.
 */
object ReviewPrompt {
    const val LAST_ASKED_KEY = "leanr.review.lastAsked"
    const val LAST_VERSION_KEY = "leanr.review.lastVersion"
    /** The Google Play listing, for a "Rate Leanrrr" row in Settings. */
    const val WRITE_REVIEW_URL = "https://play.google.com/store/apps/details?id=com.isaiahgraham.leanrrr"
    const val FEWEST_LOGGED_DAYS = 5
    const val DAYS_BETWEEN = 120L

    /**
     * Shows Google Play's in-app review sheet. Null until the Play In-App Review library
     * (com.google.android.play:review-ktx) is added to the build; without it nothing is asked and nothing is recorded.
     */
    var request: ((Context) -> Unit)? = null

    /** A moment that says things are going well. Small or consolation moments don't count. */
    fun isProud(moment: Moment): Boolean = when (moment) {
        is Moment.AllTargets, is Moment.WeighIn, is Moment.GoalReached, is Moment.Restaurants, is Moment.MenuItems, is Moment.Regular -> true
        is Moment.Streak -> moment.days >= 7
        is Moment.Meals -> moment.count >= 25
        is Moment.Week -> moment.onTarget >= 3
        is Moment.Targets, is Moment.StreakSaved, is Moment.Steps, is Moment.Year -> false
    }

    fun shouldAsk(after: Moment, loggedDays: Int, lastAsked: Instant?, lastVersion: String?, version: String, now: Instant = Instant.now()): Boolean {
        if (!isProud(after) || loggedDays < FEWEST_LOGGED_DAYS || lastVersion == version) return false
        if (lastAsked == null) return true
        return Duration.between(lastAsked, now).toDays() >= DAYS_BETWEEN
    }

    /** Opens the Google Play listing to write a review: the Play Store app when it's there, the web page otherwise. */
    fun openStorePage(context: Context) {
        val app = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=${context.packageName}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(app) }.onFailure {
            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(WRITE_REVIEW_URL)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
        }
    }

    /** Once the last card of a run has gone, so the request never covers a moment. */
    fun askIfDue(context: Context, after: Moment, data: AppData) {
        val ask = request ?: return
        val version = runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull() ?: ""
        val lastAsked = Prefs.long(LAST_ASKED_KEY)?.let { Instant.ofEpochMilli(it) }
        if (!shouldAsk(after, data.loggedDays, lastAsked, Prefs.string(LAST_VERSION_KEY), version)) return
        Prefs.set(LAST_ASKED_KEY, Instant.now().toEpochMilli())
        Prefs.set(LAST_VERSION_KEY, version)
        ask(context)
    }
}

/** Days with at least one thing logged. */
val AppData.loggedDays: Int get() = logs.values.count { it.isNotEmpty() }
