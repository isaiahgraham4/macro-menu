package com.isaiahgraham.leanrrr.feature.settings

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.location.Geocoder
import android.location.Location
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Autorenew
import androidx.compose.material.icons.outlined.Flight
import androidx.compose.material.icons.outlined.NotificationImportant
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.isaiahgraham.leanrrr.AppServices
import com.isaiahgraham.leanrrr.MainActivity
import com.isaiahgraham.leanrrr.R
import com.isaiahgraham.leanrrr.billing.Premium
import com.isaiahgraham.leanrrr.data.MenuCatalog
import com.isaiahgraham.leanrrr.data.MenuRegion
import com.isaiahgraham.leanrrr.data.Prefs
import com.isaiahgraham.leanrrr.data.number
import com.isaiahgraham.leanrrr.data.rememberBoolPref
import com.isaiahgraham.leanrrr.feature.map.NearbyPlaces
import com.isaiahgraham.leanrrr.feature.progress.WeightTrend
import com.isaiahgraham.leanrrr.ui.AppLifecycle
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * The side effects of the Even Leanrrr smart extras (AppServices.swift and ContentView.swift): the weekly adaptive targets
 * check, menu change alerts when an update lands, and travel mode. The rules themselves are in PremiumExtras.kt.
 * Called once from Startup.register().
 */
object SmartExtras {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    const val MENU_CHANNEL = "menu-changes"

    /** Travel mode just switched to this country's menus; the alert offers to keep the old ones. */
    var travelSwitched by mutableStateOf<MenuRegion?>(null)
    /** Where travel mode last looked up the country. Lookups are throttled, so it only asks again after a real move. */
    private var travelLookedUp: Location? = null
    private var travelChecking = false

    fun install() {
        val store = AppServices.store
        store.foodsUpdating = { old, new -> alertMenuChanges(old, new) }
        AppLifecycle.onResume {
            checkAdaptiveTargets()
            // A newer menu is fetched every few hours when Leanrrr comes to the front (AppServices.checkMenu), which is when
            // menu change alerts can fire.
            scope.launch { runCatching { store.checkForUpdates() } }
            scope.launch { checkTravel(AppServices.app) }
        }
    }

    /** The foods someone cares about enough to hear when they change: pinned foods and the items in saved meals. */
    private val watchedFoods get() = AppServices.store.let { store -> store.pinnedFoods + store.data.meals.flatMap { meal -> meal.items.map { it.food } } }

    /** Even Leanrrr: a notification when a pinned food or saved-meal item changed or left the menu in this update. */
    private fun alertMenuChanges(old: MenuCatalog, new: MenuCatalog) {
        if (!Premium.isUnlocked || !Prefs.bool(MenuChangeAlerts.ON_KEY, true)) return
        val (title, body) = MenuChangeAlerts.message(MenuChangeAlerts.changes(watchedFoods, old, new)) ?: return
        val context = AppServices.app
        if (!MealReminders.notificationsAllowed(context)) {
            AppServices.store.notice = title   // no notifications allowed: say it in the app instead
            return
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(NotificationChannel(MENU_CHANNEL, "Menu changes", NotificationManager.IMPORTANCE_DEFAULT)
            .apply { description = "When a food you've pinned or saved changes or leaves the menu." })
        val id = MenuChangeAlerts.ID_PREFIX + (new.revision ?: Instant.now().epochSecond.toString())
        val open = Intent(context, MainActivity::class.java).setData(Uri.parse("leanr://today"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val content = PendingIntent.getActivity(context, id.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = NotificationCompat.Builder(context, MENU_CHANNEL)
            .setSmallIcon(R.drawable.settings_ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setContentIntent(content)
            .setAutoCancel(true)
            .build()
        runCatching { NotificationManagerCompat.from(context).notify(id, 0, notification) }
    }

    private val dayFormat = DateTimeFormatter.ofPattern("d MMM", Locale.forLanguageTag("en-AU"))

    /**
     * Even Leanrrr: once a week, moves the calorie target toward measured maintenance plus the chosen pace. Waits until
     * there's enough logging and weigh-ins to measure maintenance; does nothing while it's off.
     */
    fun checkAdaptiveTargets(now: Instant = Instant.now()) {
        val store = AppServices.store
        if (!Premium.isUnlocked || !Prefs.bool(AdaptiveTargets.ON_KEY)) return
        if (!AdaptiveTargets.isDue(Prefs.long(AdaptiveTargets.LAST_CHECK_KEY), now.epochSecond)) return
        // Marked as checked even when the maths fails on odd data, so one bad weigh-in can't fail on every return to the app.
        val measured = runCatching { WeightTrend.maintenance(store.data.logs, WeightTrend.points(store.data.weightLog), now = now) }
            .getOrElse { Prefs.set(AdaptiveTargets.LAST_CHECK_KEY, now.epochSecond); return } ?: return
        Prefs.set(AdaptiveTargets.LAST_CHECK_KEY, now.epochSecond)
        val values = store.goals.values
        val current = values["cal"] ?: return
        // Someone who typed their target in by hand keeps the deficit (or surplus) they chose.
        val (pace, derived) = AdaptiveTargets.pace(Prefs.double(AdaptiveTargets.CALCULATOR_KEY), Prefs.double(AdaptiveTargets.PACE_KEY),
            current, measured.calories)
        if (derived) Prefs.set(AdaptiveTargets.PACE_KEY, pace)
        val new = AdaptiveTargets.proposal(current, measured.calories, pace) ?: return
        if (!store.applyEstimatedTargets(AdaptiveTargets.values(values, new))) return
        val day = now.atZone(ZoneId.systemDefault()).format(dayFormat)
        Prefs.set(AdaptiveTargets.LAST_CHANGE_KEY, "${current.number} → ${new.number} Cal on $day")
        store.notice = "Calorie target updated to ${new.number} Cal"
    }

    /**
     * Even Leanrrr travel mode: when the phone turns up in another country Leanrrr has menus for, switch to them, and switch
     * back on getting home. Uses the location permission the map already has, only while Leanrrr is open.
     */
    suspend fun checkTravel(context: Context) {
        if (!Premium.isUnlocked || !Prefs.bool("leanr.onboarding.completed") || !Prefs.bool(TravelMode.ON_KEY) || travelChecking) return
        if (!NearbyPlaces.isAuthorized(context)) return
        travelChecking = true
        try {
            // A fresh fix on each open; when it lands somewhere new, SmartExtrasOverlay checks again.
            NearbyPlaces.request(context)
            val here = NearbyPlaces.location ?: return
            val last = travelLookedUp
            if (last != null && last.distanceTo(here) <= 50_000) return
            travelLookedUp = here
            val code = countryCode(context, here)
            if (code == null) { travelLookedUp = null; return }   // try again next time
            val store = AppServices.store
            val home = MenuRegion.fromRaw(Prefs.string(TravelMode.HOME_KEY))
            val action = TravelMode.action(store.region, code, Prefs.string(TravelMode.LAST_COUNTRY_KEY), home, Locale.getDefault().country)
            Prefs.set(TravelMode.LAST_COUNTRY_KEY, code)
            when (action) {
                is TravelMode.Action.SwitchTo -> {
                    val from = store.region
                    if (!useRegion(action.region)) return
                    if (home == null) Prefs.set(TravelMode.HOME_KEY, from.raw)
                    travelSwitched = action.region
                }
                is TravelMode.Action.ReturnHome -> {
                    if (!useRegion(action.region)) return
                    Prefs.remove(TravelMode.HOME_KEY)
                    store.notice = "Welcome home. Back to ${action.region.title} menus."
                }
                TravelMode.Action.None -> {}
            }
        } finally { travelChecking = false }
    }

    /** Switches country's menus, then looks for newer copies of them, as choosing a country in Settings does. */
    suspend fun useRegion(region: MenuRegion): Boolean {
        val store = AppServices.store
        if (region == store.region) return true
        if (!store.useRegion(region)) return false
        scope.launch { runCatching { store.checkForUpdates() } }
        return true
    }

    /** The ISO country code where `location` is, from the phone's geocoder. Null when there's no answer. */
    @Suppress("DEPRECATION")
    private suspend fun countryCode(context: Context, location: Location): String? = withContext(Dispatchers.IO) {
        if (!Geocoder.isPresent()) return@withContext null
        runCatching { Geocoder(context, Locale.ROOT).getFromLocation(location.latitude, location.longitude, 1)?.firstOrNull()?.countryCode }
            .getOrNull()?.takeIf { it.isNotBlank() }
    }
}

/**
 * The Smart extras section of Settings: adaptive targets, menu change alerts and travel mode, which come with Even Leanrrr.
 * Self-contained, so Settings shows it with one line.
 */
@Composable
internal fun SmartExtrasSection() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val unlocked = Premium.isUnlocked
    var adaptive by rememberBoolPref(AdaptiveTargets.ON_KEY, false)
    var menuAlerts by rememberBoolPref(MenuChangeAlerts.ON_KEY, true)
    var travel by rememberBoolPref(TravelMode.ON_KEY, false)
    val lastChange = Prefs.string(AdaptiveTargets.LAST_CHANGE_KEY)
    val notifications = rememberNotificationAsk()
    val locationAsk = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        NearbyPlaces.permissionChanged()
        scope.launch { SmartExtras.checkTravel(context) }
    }

    SettingsSection("Smart extras", footerText = "Adaptive targets moves your calorie target once a week toward what your log and weigh-ins say you burn, " +
        "plus the pace you chose in Calculate my macros (or, if you set your target yourself, the gap it already has), by up to 150 Cal at a time, " +
        "and never below 1,200 Cal. It starts once there are 10 logged days and two weeks of weigh-ins. Menu change alerts tell you when a pinned " +
        "food or an item in a saved meal changes or leaves the menu. Travel mode switches to the menus of the country you’re in, using your location " +
        "while Leanrrr is open, and switches back when you’re home.") {
        SwitchRow("Adaptive targets", adaptive, { on ->
            adaptive = on
            // Switched on again later, a hand-set target's pace is taken afresh from the target at the time.
            if (on) SmartExtras.checkAdaptiveTargets() else Prefs.remove(AdaptiveTargets.PACE_KEY)
        }, icon = Icons.Outlined.Autorenew, enabled = unlocked)
        if (adaptive && lastChange != null) ValueRow("Last change", lastChange)
        SwitchRow("Menu change alerts", menuAlerts, { on ->
            menuAlerts = on
            if (on) scope.launch { notifications.request() }
        }, icon = Icons.Outlined.NotificationImportant, enabled = unlocked)
        SwitchRow("Travel mode", travel, { on ->
            travel = on
            // Looked at afresh, so the country you're in now counts on the next check.
            Prefs.remove(TravelMode.LAST_COUNTRY_KEY)
            if (on) {
                if (NearbyPlaces.isAuthorized(context)) scope.launch { SmartExtras.checkTravel(context) }
                else locationAsk.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
            }
        }, icon = Icons.Outlined.Flight, enabled = unlocked, divider = !unlocked)
        if (!unlocked) PremiumPromptRow("These come with Even Leanrrr.")
    }
}

/**
 * Says travel mode switched menus, and offers to keep the home country's instead (TravelAlert in ContentView.swift). Also checks
 * again whenever the location the map uses moves. Place once in AppShell, over the tabs.
 */
@Composable
fun SmartExtrasOverlay() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    LaunchedEffect(NearbyPlaces.location) { SmartExtras.checkTravel(context) }
    val region = SmartExtras.travelSwitched ?: return
    val home = MenuRegion.fromRaw(Prefs.string(TravelMode.HOME_KEY))
    AlertDialog(
        onDismissRequest = { SmartExtras.travelSwitched = null },
        title = { Text("You’re in ${region.title}", style = LeanrType.headline) },
        text = {
            Text(if (home != null) "Leanrrr switched to ${region.title} restaurant menus. It’ll switch back to ${home.title} when you’re home."
                else "Leanrrr switched to ${region.title} restaurant menus.", style = LeanrType.subheadline)
        },
        confirmButton = { TextButton(onClick = { SmartExtras.travelSwitched = null }) { Text("OK") } },
        dismissButton = home?.let { h ->
            {
                TextButton(onClick = {
                    SmartExtras.travelSwitched = null
                    scope.launch { if (SmartExtras.useRegion(h)) Prefs.remove(TravelMode.HOME_KEY) }
                }) { Text("Keep ${h.title} menus") }
            }
        },
    )
}
