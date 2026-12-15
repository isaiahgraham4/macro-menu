package com.isaiahgraham.leanrrr.billing

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.isaiahgraham.leanrrr.MainActivity
import com.isaiahgraham.leanrrr.R
import com.isaiahgraham.leanrrr.data.LeanrJson
import com.isaiahgraham.leanrrr.data.Prefs
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.Period
import java.time.ZoneId

/**
 * Books the day 5 trial reminder (see [TrialReminder]) as a local notification (TrialReminderBooking in Purchases.swift).
 * Never asks for permission itself: the paywall asks when the trial starts, so a refresh in the background can't put up a
 * prompt out of nowhere. Every answer from Google Play rebooks (or clears) it, so cancelling, converting early or starting a
 * trial anywhere in the app keeps it right.
 */
object TrialReminderBooking {
    const val CHANNEL = "trial-reminder"

    /**
     * A free trial started on this phone. Google Play doesn't tell apps when a trial ends, so the end is worked out from the
     * purchase time and the free phase of the offer that was bought ("P1W"). `token` is filled in once Play reports the purchase.
     */
    @Serializable
    data class TrialStart(val productID: String, val period: String, val asked: Long, val token: String? = null)

    const val TRIAL_KEY = "leanr.premium.trial"

    fun loadTrial(): TrialStart? = Prefs.string(TRIAL_KEY)?.let { runCatching { LeanrJson.decodeFromString<TrialStart>(it) }.getOrNull() }
    fun saveTrial(trial: TrialStart?) {
        if (trial == null) Prefs.remove(TRIAL_KEY) else Prefs.set(TRIAL_KEY, LeanrJson.encodeToString(TrialStart.serializer(), trial))
    }

    /** When a free phase that started at `startedMillis` ends, or null when the period can't be read. */
    fun trialEnd(startedMillis: Long, period: String, zone: ZoneId = ZoneId.systemDefault()): Instant? {
        val length = runCatching { Period.parse(period) }.getOrNull() ?: return null
        if (length.isZero || length.isNegative) return null
        return Instant.ofEpochMilli(startedMillis).atZone(zone).plus(length).toInstant()
    }

    /** Books the reminder for the entitlement Play just reported, or takes it back when there's nothing to remind about. */
    suspend fun sync(context: Context, entitlement: PremiumAccess.Entitlement?, now: Instant = Instant.now()) {
        cancel(context)
        val trial = entitlement ?: return
        val fire = TrialReminder.fireDate(trial, now) ?: return
        val ends = Instant.ofEpochSecond(trial.expires ?: return)
        if (!notificationsAllowed(context)) return
        if (Purchases.products[trial.productID] == null) runCatching { Purchases.loadProducts() }
        book(context, fire, ends, Purchases.products[trial.productID]?.let { recurringPrice(it) })
    }

    /** "A$34.99/year" from the plan's recurring pricing phase. */
    private fun recurringPrice(details: com.android.billingclient.api.ProductDetails): String? {
        val phase = details.subscriptionOfferDetails?.firstOrNull()?.pricingPhases?.pricingPhaseList?.lastOrNull() ?: return null
        val unit = when (phase.billingPeriod) { "P1Y" -> "year"; "P1M" -> "month"; "P1W", "P7D" -> "week"; else -> null }
        return if (unit != null) "${phase.formattedPrice}/$unit" else phase.formattedPrice
    }

    fun book(context: Context, fire: Instant, ends: Instant, price: String?) {
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pending = intent(context, TrialReminder.TITLE, TrialReminder.body(price, ends)) ?: return
        runCatching {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, fire.toEpochMilli(), pending)
            } else {
                alarms.setWindow(AlarmManager.RTC_WAKEUP, fire.toEpochMilli(), 30 * 60 * 1000L, pending)
            }
        }
    }

    fun cancel(context: Context) {
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        intent(context, null, null)?.let { alarms.cancel(it); it.cancel() }
    }

    private fun intent(context: Context, title: String?, body: String?): PendingIntent? {
        val intent = Intent(context, TrialReminderReceiver::class.java).setData(Uri.parse("leanr-reminder://${TrialReminder.ID}"))
        if (title != null) intent.putExtra("title", title).putExtra("body", body)
        val flags = PendingIntent.FLAG_IMMUTABLE or if (title == null) PendingIntent.FLAG_NO_CREATE else PendingIntent.FLAG_UPDATE_CURRENT
        return PendingIntent.getBroadcast(context, 0, intent, flags)
    }

    fun notificationsAllowed(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return false
        return NotificationManagerCompat.from(context).areNotificationsEnabled()
    }
}

/** Posts the trial reminder when its alarm goes off, even while Leanrrr is open. A tap opens Settings, which has Manage subscription. */
class TrialReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!TrialReminderBooking.notificationsAllowed(context)) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(NotificationChannel(TrialReminderBooking.CHANNEL, "Free trial", NotificationManager.IMPORTANCE_DEFAULT)
            .apply { description = "A reminder two days before a free trial turns into a paid plan." })
        val open = Intent(context, MainActivity::class.java).setData(Uri.parse("leanr://settings"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val content = PendingIntent.getActivity(context, TrialReminder.ID.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val body = intent.getStringExtra("body")
        val notification = NotificationCompat.Builder(context, TrialReminderBooking.CHANNEL)
            .setSmallIcon(R.drawable.settings_ic_notification)
            .setContentTitle(intent.getStringExtra("title") ?: TrialReminder.TITLE)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setContentIntent(content)
            .setAutoCancel(true)
            .build()
        runCatching { NotificationManagerCompat.from(context).notify(TrialReminder.ID, 0, notification) }
    }
}
