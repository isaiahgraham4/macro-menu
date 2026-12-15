package com.isaiahgraham.leanrrr.feature.settings

import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Calculate
import androidx.compose.material.icons.outlined.ConfirmationNumber
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.FormatListNumbered
import androidx.compose.material.icons.automirrored.outlined.DirectionsWalk
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Lightbulb
import androidx.compose.material.icons.outlined.MonitorHeart
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material.icons.outlined.Timer
import androidx.compose.material.icons.outlined.TipsAndUpdates
import androidx.compose.material.icons.automirrored.outlined.MenuBook
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.outlined.NotificationsActive
import androidx.compose.material.icons.outlined.Palette
import androidx.compose.material.icons.outlined.PanTool
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.TrackChanges
import androidx.compose.material.icons.outlined.Verified
import androidx.compose.material.icons.outlined.WaterDrop
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.isaiahgraham.leanrrr.AppServices
import com.isaiahgraham.leanrrr.BuildConfig
import com.isaiahgraham.leanrrr.billing.PartnerPacks
import com.isaiahgraham.leanrrr.billing.Premium
import com.isaiahgraham.leanrrr.billing.PremiumAccess
import com.isaiahgraham.leanrrr.billing.Purchases
import com.isaiahgraham.leanrrr.data.Goals
import com.isaiahgraham.leanrrr.data.MenuRegion
import com.isaiahgraham.leanrrr.data.Prefs
import com.isaiahgraham.leanrrr.data.WebLink
import com.isaiahgraham.leanrrr.data.rememberBoolPref
import com.isaiahgraham.leanrrr.feature.health.HealthConnectSettings
import com.isaiahgraham.leanrrr.feature.onboarding.OnboardingScreen
import com.isaiahgraham.leanrrr.ui.components.LeanrScreen
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import kotlinx.coroutines.launch
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** The pages Settings can push. */
private sealed interface Route {
    data object Targets : Route
    data class GoalEditor(val goal: Goals) : Route
    data object Calculator : Route
    data object Water : Route
    data object Steps : Route
    data object Appearance : Route
    data object ColourPacks : Route
    data object Fasting : Route
    data object Reminders : Route
    data object Sources : Route
    data class Legal(val document: LegalDocument) : Route
    data object Acknowledgements : Route
    data object Suggestions : Route
    data object Delete : Route
    data object RestaurantOrder : Route
}

/** Settings (SettingsView.swift), a sheet over the tabs with its own stack of pages. */
@Composable
fun SettingsSheet(onDismiss: () -> Unit) {
    val stack = remember { mutableStateListOf<Route>() }
    var showPremium by remember { mutableStateOf(false) }
    var showQuiz by remember { mutableStateOf(false) }
    fun push(route: Route) { stack += route }
    fun pop() { if (stack.isNotEmpty()) stack.removeAt(stack.lastIndex) }

    FullScreenSheet(onDismiss) {
        when (val route = stack.lastOrNull()) {
            null -> SettingsHome(onDismiss, ::push, openPremium = { showPremium = true }, openQuiz = { showQuiz = true })
            Route.Targets -> TargetsScreen(::pop, edit = { push(Route.GoalEditor(it)) })
            is Route.GoalEditor -> GoalEditorScreen(route.goal, ::pop)
            Route.Calculator -> TargetCalculatorScreen(::pop) { values ->
                val store = AppServices.store
                if (store.applyEstimatedTargets(values)) { pop(); store.notice = "Targets updated" }
            }
            Route.Water -> WaterSettingsScreen(::pop)
            Route.Steps -> StepsSettingsScreen(::pop)
            Route.Appearance -> AppearanceScreen(::pop, openPacks = { push(Route.ColourPacks) }, openPremium = { showPremium = true })
            Route.ColourPacks -> ColourPacksScreen(::pop, openPremium = { showPremium = true })
            Route.Fasting -> FastingScreen(::pop)
            Route.Reminders -> ReminderSettingsScreen(::pop)
            Route.Sources -> SourcesScreen(::pop)
            is Route.Legal -> LegalDocumentScreen(route.document, ::pop)
            Route.Acknowledgements -> AcknowledgementsScreen(::pop)
            Route.Suggestions -> SuggestionsScreen(::pop)
            Route.Delete -> DeleteDataScreen(::pop, onDeleted = { stack.clear(); onDismiss() })
            Route.RestaurantOrder -> RestaurantOrderScreen(::pop)
        }
    }
    if (showPremium) PremiumSheet(onDismiss = { showPremium = false })
    if (showQuiz) FullScreenSheet(onDismiss = { showQuiz = false }, dismissOnBack = true) {
        OnboardingScreen(finished = { showQuiz = false }, askCountry = false)
    }
}

private val menuDateFormat = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.forLanguageTag("en-AU"))

@Composable
private fun SettingsHome(onDismiss: () -> Unit, push: (Route) -> Unit, openPremium: () -> Unit, openQuiz: () -> Unit) {
    val store = AppServices.store
    val nav = AppServices.nav
    val c = Leanr.colours
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val unlocked = Premium.isUnlocked

    var suggestFoods by rememberBoolPref("today.suggestions", true)
    var liveDay by rememberBoolPref("liveDay", false)
    var featureTips by rememberBoolPref(FeatureTips.ENABLED_KEY, true)
    var countryFailed by remember { mutableStateOf(false) }
    var checking by remember { mutableStateOf(false) }

    val currentPack = rememberCurrentPack()

    LeanrScreen("Settings", showSettings = false, actions = { TextButton(onClick = onDismiss) { Text("Done", style = LeanrType.headline, color = c.accent) } }) {
        if (Premium.SUBSCRIPTIONS_ENABLED) item {
            SettingsSection {
                LinkRow("Even Leanrrr", if (unlocked) Icons.Outlined.Verified else Icons.Outlined.AutoAwesome, divider = false, chevron = false,
                    trailingText = if (unlocked) (if (Premium.unlockedState) PremiumAccess.statusText(Purchases.entitlement) else "Turned on for testing") else "See what's included",
                    onClick = openPremium)
            }
        }
        item {
            // Every colour setting is on one Appearance page; the row names the colour pack in use.
            SettingsSection(footerText = "Theme, colour packs, app colour, background, app icon and macro colours.") {
                LinkRow("Appearance", Icons.Outlined.Palette, divider = false,
                    trailingText = currentPack?.takeIf { !it.isLocked }?.name ?: "Your own mix") { push(Route.Appearance) }
            }
        }
        item {
            SettingsSection("Restaurant menus", footerText = "Country changes which restaurants Leanrrr shows. Restaurant order puts the ones you use most first. Foods you’ve logged or saved keep their numbers. Supermarket ready meals and snacks are in Australia, New Zealand, the US, Canada, the UK and South Africa. Copycat Kitchen is only in Australia.") {
                MenuPickerRow("Country", MenuRegion.entries, store.region, { it.title }, { region ->
                    if (region != store.region) scope.launch {
                        if (store.useRegion(region)) runCatching { store.checkForUpdates() } else countryFailed = true
                    }
                }, icon = Icons.Outlined.Language)
                LinkRow("Restaurant order", Icons.Outlined.FormatListNumbered, divider = false) { push(Route.RestaurantOrder) }
            }
        }
        item {
            SettingsSection("Targets") {
                LinkRow("Targets & target sets", Icons.Outlined.TrackChanges) { push(Route.Targets) }
                LinkRow("Calculate my macros", Icons.Outlined.Calculate, chevron = false) { push(Route.Calculator) }
                LinkRow("Water target", Icons.Outlined.WaterDrop) { push(Route.Water) }
                LinkRow("Steps", Icons.AutoMirrored.Outlined.DirectionsWalk) { push(Route.Steps) }
                LinkRow("Fasting", Icons.Outlined.Timer) { push(Route.Fasting) }
                SwitchRow("Suggest foods for what's left", suggestFoods, { suggestFoods = it }, icon = Icons.Outlined.Lightbulb)
                SwitchRow("Show tips for features I haven't tried", featureTips, { featureTips = it }, icon = Icons.Outlined.AutoAwesome)
                LinkRow("Reminders", Icons.Outlined.Notifications, divider = false) { push(Route.Reminders) }
            }
        }
        item(key = "smart-extras") { SmartExtrasSection() }
        // Its own section under Smart extras, like iOS.
        item(key = "calorie-bank") { CalorieBankSection() }
        item {
            SettingsSection(footerText = "Shows the calories you have left in an ongoing notification, so you can see them from the lock screen and the notification shade. It updates as you log.") {
                SwitchRow("Calories in an ongoing notification", liveDay, { liveDay = it; store.refreshWidgets() }, icon = Icons.Outlined.NotificationsActive, divider = false)
            }
        }
        item {
            SettingsSection("Health Connect", footerText = "Saves the food and water you log and your weigh-ins to Health Connect, and reads your weight, active energy and steps. To choose exactly what Leanrrr can read or write, open Health Connect → App permissions → Leanrrr.") {
                HealthConnectSettings()
            }
        }
        item {
            SettingsSection("Backup", footerText = "Android keeps a copy of your foods, logs, targets and weigh-ins in your Google account backup, and puts it back when you set up a new phone. Your current meal and settings like colours stay on each phone.") {
                NoteRow("Backed up with your Google account", primary = true)
            }
        }
        item { BackupSection() }
        item {
            SettingsSection("Suggestions", footerText = "A restaurant you'd like added, a feature idea or a food that looks wrong.") {
                LinkRow("Suggest something", Icons.Outlined.TipsAndUpdates) { push(Route.Suggestions) }
                LinkRow("Rate Leanrrr on Google Play", Icons.Outlined.StarOutline, divider = false, chevron = false) { com.isaiahgraham.leanrrr.feature.progress.ReviewPrompt.openStorePage(context) }
            }
        }
        item {
            SettingsSection("About") {
                ValueRow("App", "Leanrrr")
                ValueRow("Developer", AppInfo.DEVELOPER)
                AppInfo.contactEmail?.let { email -> ValueRow("Contact", email) { openUrl(context, "mailto:$email") } }
                ButtonRow("Play the calorie quiz", onClick = openQuiz)
                ButtonRow("Take the tour of the tabs") { nav.tourRequested = true }
                LinkRow("Menu sources", Icons.Outlined.Info) { push(Route.Sources) }
                ValueRow("Menu updated", store.menuDate?.atZone(ZoneId.systemDefault())?.format(menuDateFormat) ?: "Built in")
                LinkRow(if (checking) "Checking for updated menus…" else "Check for updated menus", Icons.Outlined.Refresh, chevron = false) {
                    if (checking) return@LinkRow
                    checking = true
                    scope.launch {
                        val before = store.catalog.revision to store.listVersions
                        val ok = runCatching { store.checkForUpdates(force = true) }.isSuccess
                        checking = false
                        store.notice = when {
                            !ok -> "Couldn’t check for updates. Try again later."
                            before != (store.catalog.revision to store.listVersions) -> "Food data updated"
                            else -> "Your food data is up to date"
                        }
                    }
                }
                ValueRow("Version", BuildConfig.VERSION_NAME, divider = false)
            }
        }
        item {
            SettingsSection("Privacy and legal") {
                LinkRow("Privacy policy", Icons.Outlined.PanTool) { push(Route.Legal(LegalDocument.PRIVACY)) }
                // Washington's My Health My Data Act wants its own policy, linked from the app's settings and the store page.
                LinkRow("Consumer health data", Icons.Outlined.MonitorHeart) { push(Route.Legal(LegalDocument.HEALTH_DATA)) }
                LinkRow("Terms of use", Icons.Outlined.Description) { push(Route.Legal(LegalDocument.TERMS)) }
                LinkRow("Acknowledgements", Icons.AutoMirrored.Outlined.MenuBook) { push(Route.Acknowledgements) }
                LinkRow("Delete all my data", Icons.Outlined.Delete, titleColour = Color(0xFFD70015), divider = false) { push(Route.Delete) }
            }
        }
        if (Premium.SUBSCRIPTIONS_ENABLED) item {
            // Last in Settings, shown with or without Even Leanrrr so a code can still be used.
            // Google Play's own page for promo codes made in Play Console (Apple's offer code sheet on iOS).
            SettingsSection(footerText = if (unlocked) "Got a code for Even Leanrrr or from your gym? You can still enter it in Google Play."
                else "Got a code for Even Leanrrr or from your gym? Enter it in Google Play.") {
                LinkRow("Redeem a code", Icons.Outlined.ConfirmationNumber, divider = false, chevron = false) { Purchases.redeemCode(context) }
            }
        }
        if (BuildConfig.DEBUG) item {
            SettingsSection("Debug", footerText = "Debug builds only. Unlocks every Even Leanrrr feature without buying, for testing.") {
                SwitchRow("Force Even Leanrrr on", Premium.forcedState, { Purchases.force(it) })
                SwitchRow("Unlock every partner pack", Premium.forcedPacksState, { Purchases.forcePacks(it) }, divider = false)
            }
        }
    }
    if (countryFailed) MessageAlert("Couldn’t load that menu", "Your restaurant menus haven’t changed.") { countryFailed = false }
}

/** Why a swatch is locked, for its spoken label: "needs a Sunshine Fitness code" or "needs Even Leanrrr". */
internal fun lockReason(partnerPack: String?): String =
    PartnerPacks.partner(partnerPack)?.let { "needs ${it.aCode}" } ?: "needs Even Leanrrr"

/** Where each chain's figures come from (SourcesView in Components.swift). */
@Composable
private fun SourcesScreen(onBack: () -> Unit) {
    val store = AppServices.store
    val context = LocalContext.current
    SettingsPage("Menu sources", onBack) {
        item {
            SettingsSection {
                NoteRow("${store.region.menuNote} Missing nutrients stay unknown. Custom orders and recipes are estimates based on their ingredients.", primary = true)
            }
        }
        (store.catalog.chains.filter { it.id != "mine" } + store.supermarketChains).forEach { chain ->
            item(key = chain.id) {
                SettingsSection(chain.name) {
                    val link = WebLink.safe(chain.url)
                    NoteRow(chain.src ?: "", divider = link != null)
                    link?.let { url -> ButtonRow("View source", divider = false) { openUrl(context, url) } }
                }
            }
        }
    }
}

