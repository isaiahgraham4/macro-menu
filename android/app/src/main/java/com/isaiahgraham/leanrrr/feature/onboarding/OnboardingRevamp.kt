package com.isaiahgraham.leanrrr.feature.onboarding

import android.Manifest
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.filled.TrendingDown
import androidx.compose.material.icons.automirrored.filled.TrendingUp
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckBox
import androidx.compose.material.icons.filled.CheckBoxOutlineBlank
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.CreditCard
import androidx.compose.material.icons.filled.DragHandle
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.LockOpen
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.outlined.TrackChanges
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.health.connect.client.PermissionController
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.ProductDetails
import com.isaiahgraham.leanrrr.AppServices
import com.isaiahgraham.leanrrr.BuildConfig
import com.isaiahgraham.leanrrr.billing.Premium
import com.isaiahgraham.leanrrr.billing.PremiumAccess
import com.isaiahgraham.leanrrr.billing.PremiumFeatures
import com.isaiahgraham.leanrrr.billing.Purchases
import com.isaiahgraham.leanrrr.billing.TrialReminderBooking
import com.isaiahgraham.leanrrr.data.Food
import com.isaiahgraham.leanrrr.data.MenuRegion
import com.isaiahgraham.leanrrr.data.Prefs
import com.isaiahgraham.leanrrr.feature.health.HealthSync
import com.isaiahgraham.leanrrr.feature.map.NearbyPlaces
import com.isaiahgraham.leanrrr.feature.settings.FullScreenSheet
import com.isaiahgraham.leanrrr.feature.settings.LegalDocument
import com.isaiahgraham.leanrrr.feature.settings.LegalDocumentScreen
import com.isaiahgraham.leanrrr.feature.settings.TargetCalculatorScreen
import com.isaiahgraham.leanrrr.feature.settings.featureIcon
import com.isaiahgraham.leanrrr.feature.settings.rememberNotificationAsk
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import kotlinx.coroutines.launch
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.text.NumberFormat
import java.util.Currency
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

// A redesigned first run that ends on the Even Leanrrr paywall (OnboardingRevamp.swift). Every new install sees it while
// subscriptions are on; people who finished onboarding before keep the free tier, and the older OnboardingScreen is kept for
// the quiz replay in Settings and for when subscriptions are switched off. As on iOS, the paywall has no way past it: a new
// install starts the free week (or buys), and cancelling before the week ends carries on with the free tier.

/** Who goes through which first run, kept free of Compose so it can be checked on its own. */
object FirstRun {
    enum class Flow { REVAMP, CLASSIC }

    /**
     * The first run to show, or null once onboarding is done (existing installs never see the paywall). New installs get the
     * revamp that ends on the paywall; the older onboarding is only left for when subscriptions are switched off, since the
     * paywall would then have nothing to sell.
     */
    fun flow(onboardingCompleted: Boolean, subscriptionsEnabled: Boolean): Flow? = when {
        onboardingCompleted -> null
        subscriptionsEnabled -> Flow.REVAMP
        else -> Flow.CLASSIC
    }

    /** About 7,700 Cal per kg of body weight, so each kg a week is about 1,100 Cal a day. */
    fun adjustment(goals: Set<Goal>, pace: Double): Double = (paceDirection(goals) ?: 0.0) * pace * 1100

    /** -1 when losing, +1 when gaining, null when maintaining or doing both at once (recomposition holds weight steady). */
    fun paceDirection(goals: Set<Goal>): Double? = when (goals) {
        setOf(Goal.LOSE) -> -1.0
        setOf(Goal.GAIN) -> 1.0
        else -> null
    }

    /** Losing fat and building muscle can go together; staying where you are can't go with either. */
    fun toggle(goals: Set<Goal>, option: Goal): Set<Goal> = when {
        option in goals -> goals - option
        option == Goal.MAINTAIN -> setOf(Goal.MAINTAIN)
        else -> goals - Goal.MAINTAIN + option
    }

    /**
     * The free phase ("P1W") of the offer a plan would be bought with, as (price in micros, billing period) pairs, when it
     * starts free. Google Play only lists a free trial to accounts still eligible for it, so someone who has had the free
     * week before is never told it's free.
     */
    fun freeTrial(phases: List<Pair<Long, String>>): String? = phases.firstOrNull { it.first == 0L }?.second
}

/** The answers from the first run, used to word the plan screen. */
enum class Goal(val title: String, val detail: String) {
    LOSE("Lose fat", "Eat out without undoing the week"),
    MAINTAIN("Stay where I am", "Keep takeaway from creeping up"),
    GAIN("Build muscle", "Hit protein from the drive-thru"),
}

private val Goal.icon: ImageVector
    get() = when (this) {
        Goal.LOSE -> Icons.AutoMirrored.Filled.TrendingDown
        Goal.MAINTAIN -> Icons.Filled.DragHandle
        Goal.GAIN -> Icons.AutoMirrored.Filled.TrendingUp
    }

private enum class EatOut(val perWeek: Int, val title: String) {
    FEW(2, "Once or twice a week"), SOME(4, "Three to five times"), LOTS(7, "Most days"),
}

private enum class Snag(val title: String) {
    UNKNOWN("I don’t know what’s in it"), GUESSING("I guess and log it wrong"), PROTEIN("Hitting protein"),
    LATE("Late-night orders"), SOCIAL("Eating out with friends"),
}

private enum class Step { WELCOME, GOAL, EAT_OUT, SNAGS, COUNTRY, QUIZ, PLAN, ACCESS, PAYWALL }

/** The questions between the welcome and the paywall, for the progress bar. */
private val questionSteps = listOf(Step.GOAL, Step.EAT_OUT, Step.SNAGS, Step.COUNTRY, Step.QUIZ, Step.PLAN, Step.ACCESS)

private val imperial: Boolean get() = Locale.getDefault().country in setOf("US", "LR", "MM")
private val paceFormat = DecimalFormat("0.##", DecimalFormatSymbols(Locale.US))
private val wholeFormat = DecimalFormat("#,##0", DecimalFormatSymbols(Locale.US))
private fun paceText(kg: Double): String = if (imperial) "${paceFormat.format(kg * 2)} lb" else "${paceFormat.format(kg)} kg"
private fun whole(value: Double): String = wholeFormat.format(value.roundToInt())

private val GUESS_RANGE = 100f..1600f

@Composable
fun OnboardingRevamp(complete: () -> Unit) {
    val store = AppServices.store
    val c = Leanr.colours
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var step by remember { mutableStateOf(Step.WELCOME) }
    var goals by remember { mutableStateOf(emptySet<Goal>()) }
    var pace by remember { mutableDoubleStateOf(0.5) }
    var eatOut by remember { mutableStateOf<EatOut?>(null) }
    var snags by remember { mutableStateOf(emptySet<Snag>()) }
    var guess by remember { mutableFloatStateOf(600f) }
    var revealed by remember { mutableStateOf(false) }
    var countryFailed by remember { mutableStateOf(false) }
    var estimatingTargets by remember { mutableStateOf(false) }
    var targetsSet by remember { mutableStateOf(false) }
    var locationAsked by remember { mutableStateOf(false) }

    // Shared with the target calculator, so it opens on the pace chosen here.
    fun saveAdjustment() = Prefs.set("calc.adjustment", FirstRun.adjustment(goals, pace))
    fun go(next: Step) { step = next }
    fun next() { Step.entries.getOrNull(step.ordinal + 1)?.let(::go) }
    BackHandler(enabled = step != Step.WELCOME) { Step.entries.getOrNull(step.ordinal - 1)?.let(::go) }

    val quizMeal: Food? = store.region.quiz.firstNotNullOfOrNull { (id, _) -> store.catalog.foods.firstOrNull { it.id == id } }
    /** A lean, high-protein order for the welcome card, never the quiz meal, so the answer isn't given away. */
    val welcomeMeal: Food? = store.catalog.foods
        .filter { it.cal in 380.0..650.0 && it.p >= 30 && it.c != null && it.f != null && it.id != quizMeal?.id }
        .maxByOrNull { it.p / it.cal }

    val locationAsk = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        locationAsked = true; NearbyPlaces.permissionChanged()
    }
    val healthAsk = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) { granted ->
        scope.launch { HealthSync.connect(granted) }
    }

    if (step == Step.PAYWALL) {
        HardPaywall(unlocked = complete, back = { go(Step.ACCESS) })
        return
    }

    Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
        if (step != Step.WELCOME) {
            val index = questionSteps.indexOf(step).coerceAtLeast(0)
            Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { Step.entries.getOrNull(step.ordinal - 1)?.let(::go) }) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = c.accent)
                }
                Row(Modifier.weight(1f).semantics { contentDescription = "Step ${index + 1} of ${questionSteps.size}" },
                    horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    questionSteps.indices.forEach { i ->
                        Box(Modifier.weight(1f).height(4.dp).clip(CircleShape).background(if (i <= index) c.accent else c.secondaryText.copy(alpha = 0.18f)))
                    }
                }
                Spacer(Modifier.width(48.dp))
            }
        }
        AnimatedContent(step, Modifier.weight(1f), transitionSpec = {
            (slideInHorizontally(tween(350)) { it / 3 } + fadeIn(tween(350))) togetherWith fadeOut(tween(200))
        }, label = "first run") { shown ->
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp)
                .padding(top = if (shown == Step.WELCOME) 40.dp else 12.dp, bottom = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Column(Modifier.widthIn(max = 600.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(if (shown == Step.WELCOME) 28.dp else 12.dp)) {
                    when (shown) {
                        Step.WELCOME -> Welcome(welcomeMeal)
                        Step.GOAL -> {
                            Title("What’s the goal?", "Pick one, or both if you’re losing fat and building muscle.")
                            Goal.entries.forEach { option ->
                                ChoiceRow(option in goals, option.icon, multiple = true, onClick = { goals = FirstRun.toggle(goals, option); saveAdjustment() }) {
                                    Text(option.title, style = LeanrType.headline, color = c.text)
                                    Text(option.detail, style = LeanrType.subheadline, color = c.secondaryText)
                                }
                            }
                            FirstRun.paceDirection(goals)?.let { direction ->
                                PaceChooser(direction, pace) { pace = it; saveAdjustment() }
                            }
                        }
                        Step.EAT_OUT -> {
                            Title("How often do you eat out?", "Takeaway, drive-thru, delivery, the work café. It all counts.")
                            EatOut.entries.forEach { option ->
                                ChoiceRow(eatOut == option, null, onClick = { eatOut = option }) { Text(option.title, style = LeanrType.headline, color = c.text) }
                            }
                        }
                        Step.SNAGS -> {
                            Title("What gets in the way?", "Pick any that sound like you.")
                            Snag.entries.forEach { option ->
                                ChoiceRow(option in snags, null, multiple = true, onClick = { snags = if (option in snags) snags - option else snags + option }) {
                                    Text(option.title, style = LeanrType.headline, color = c.text)
                                }
                            }
                        }
                        Step.COUNTRY -> {
                            Title("Where do you eat?", "Menus differ by country. Pick yours and we’ll load them.")
                            val suggested = MenuRegion.suggested
                            (listOf(suggested) + MenuRegion.entries.filter { it != suggested }).forEach { region ->
                                ChoiceRow(false, if (region == suggested) Icons.Filled.LocationOn else null, navigates = true, onClick = {
                                    scope.launch { if (store.useRegion(region)) next() else countryFailed = true }
                                }) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Text(region.title, style = LeanrType.headline, color = c.text)
                                        if (region == suggested) Text("Suggested", style = LeanrType.label, color = c.secondaryText)
                                    }
                                }
                            }
                        }
                        Step.QUIZ -> Quiz(quizMeal, guess, { guess = it }, revealed, eatOut)
                        Step.PLAN -> Plan(goals, pace, eatOut, snags, targetsSet) { estimatingTargets = true }
                        Step.ACCESS -> {
                            Title("Two quick things.", "Both are optional, and you can turn them on later in Settings.")
                            AccessRow(Icons.Filled.LocationOn, "Find food near you", "Closest restaurants on the map. Only while Leanrrr is open.",
                                done = locationAsked || NearbyPlaces.isAuthorized(context)) {
                                locationAsk.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
                            }
                            if (HealthSync.available) AccessRow(Icons.Filled.Favorite, "Connect Health Connect",
                                "Save what you log, and bring in weight and active energy.", done = HealthSync.enabled) { healthAsk.launch(HealthSync.permissions) }
                        }
                        Step.PAYWALL -> {}
                    }
                }
            }
        }
        if (step != Step.COUNTRY) {
            val (title, enabled) = when (step) {
                Step.WELCOME -> "Get started" to true
                Step.GOAL -> "Continue" to goals.isNotEmpty()
                Step.EAT_OUT -> "Continue" to (eatOut != null)
                Step.SNAGS -> (if (snags.isEmpty()) "Skip" else "Continue") to true
                Step.QUIZ -> (if (revealed || quizMeal == null) "Continue" else "Reveal the calories") to true
                Step.PLAN -> "Start my plan" to true
                else -> "Continue" to true
            }
            Column(Modifier.widthIn(max = 600.dp).fillMaxWidth().align(Alignment.CenterHorizontally).padding(start = 24.dp, end = 24.dp, top = 10.dp, bottom = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                PrimaryButton(title, enabled) { if (step == Step.QUIZ && !revealed && quizMeal != null) revealed = true else next() }
                if (step == Step.WELCOME) Text("Already have Even Leanrrr? You can restore it on the last screen.", style = LeanrType.caption,
                    color = c.secondaryText, textAlign = TextAlign.Center)
            }
        }
    }

    if (estimatingTargets) FullScreenSheet(onDismiss = { estimatingTargets = false }) {
        TargetCalculatorScreen(onCancel = { estimatingTargets = false }) { values ->
            if (store.applyEstimatedTargets(values)) { estimatingTargets = false; targetsSet = true }
        }
    }
    if (countryFailed) AlertDialog(
        onDismissRequest = { countryFailed = false },
        confirmButton = { TextButton(onClick = { countryFailed = false }) { Text("OK") } },
        title = { Text("Couldn’t load that menu", style = LeanrType.headline) },
        text = { Text("Try again, or choose another country and change it later in Settings.", style = LeanrType.subheadline) },
    )
}

// MARK: Steps

@Composable
private fun Title(text: String, sub: String? = null) {
    val c = Leanr.colours
    Column(Modifier.padding(bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(text, style = LeanrType.largeTitle, color = c.text)
        if (sub != null) Text(sub, style = LeanrType.body, color = c.secondaryText)
    }
}

@Composable
private fun Welcome(meal: Food?) {
    val c = Leanr.colours
    val store = AppServices.store
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Filled.Eco, null, tint = c.accent, modifier = Modifier.size(26.dp))
        Spacer(Modifier.width(8.dp))
        Text("Leanrrr", style = LeanrType.title2Display, color = c.accent)
    }
    Column(Modifier.semantics(mergeDescendants = true) {}) {
        Text("Eat out.", style = LeanrType.display(48f), color = c.text, maxLines = 1)
        Text("Stay on track.", style = LeanrType.display(48f), color = c.text, maxLines = 1, modifier = Modifier.offset(y = (-12).dp))
    }
    OrderTicket(meal, meal?.let { store.chainName(it.chain) }, Modifier.padding(horizontal = 6.dp).rotate(-2f))
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Point(Icons.Filled.Search, "Calories and macros for every menu item")
        Point(Icons.Filled.Restaurant, "Build an order around your targets")
        Point(Icons.Filled.CalendarMonth, "Log it in two taps and keep your streak")
    }
}

@Composable
private fun PaceChooser(direction: Double, pace: Double, choose: (Double) -> Unit) {
    val c = Leanr.colours
    Column(Modifier.padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(if (direction < 0) "How fast do you want to lose?" else "How fast do you want to gain?", style = LeanrType.headline, color = c.text)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(0.25, 0.5, 0.75, 1.0).forEach { kg ->
                val selected = pace == kg
                Column(
                    Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (selected) c.accent.copy(alpha = 0.1f) else c.card)
                        .border(if (selected) 2.dp else 1.dp, if (selected) c.accent else c.secondaryText.copy(alpha = 0.2f), RoundedCornerShape(14.dp))
                        .clickable { choose(kg) }.padding(vertical = 12.dp)
                        .semantics(mergeDescendants = true) { contentDescription = (if (direction < 0) "Lose " else "Gain ") + paceText(kg) + " a week" },
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(paceText(kg), style = LeanrType.headline.copy(fontWeight = FontWeight.Bold), color = if (selected) c.accent else c.text)
                    Text("a week", style = LeanrType.caption2, color = if (selected) c.accent else c.text)
                }
            }
        }
        val daily = whole(pace * 1100)
        val base = if (direction < 0) "About $daily Cal a day under maintenance." else "About $daily Cal a day over maintenance."
        val note = if (pace < 1) base else base + " " + if (direction < 0) "That’s fast, and best if you have a fair bit to lose." else "At this pace a lot of the gain will be fat."
        Text(note, style = LeanrType.footnote, color = c.secondaryText)
    }
}

@Composable
private fun Quiz(meal: Food?, guess: Float, setGuess: (Float) -> Unit, revealed: Boolean, eatOut: EatOut?) {
    val c = Leanr.colours
    val store = AppServices.store
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Timer, null, tint = c.accent, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Text("QUICK TEST", style = LeanrType.subheadline.copy(fontWeight = FontWeight.Bold, letterSpacing = 1.5.sp), color = c.accent)
        }
        // The question is the point of this screen, so it gets the headline, not a grey subtitle.
        Text("How many calories do you reckon are in this?", style = LeanrType.largeTitle, color = c.text)
    }
    if (meal == null) {
        if (!store.foodsLoaded) Box(Modifier.fillMaxWidth().padding(48.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = c.accent) }
        return
    }
    CuttingBoard(Modifier.fillMaxWidth().padding(horizontal = 4.dp).rotate(-1.5f)) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 22.dp).semantics(mergeDescendants = true) {}) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text("ON THE BOARD", style = LeanrType.caption.copy(fontWeight = FontWeight.Bold, letterSpacing = 2.sp), color = BOARD_INK, modifier = Modifier.weight(1f))
                Text(store.chainName(meal.chain), style = LeanrType.subheadline.copy(fontWeight = FontWeight.SemiBold), color = BOARD_INK)
            }
            Text(meal.name, style = LeanrType.display(34f), color = BOARD_INK, textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().padding(top = 22.dp, bottom = 18.dp))
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(meal.serve, style = LeanrType.subheadline, color = BOARD_INK, modifier = Modifier.weight(1f))
                val shown by animateFloatAsState(if (revealed) meal.cal.toFloat() else 0f, tween(if (revealed) 1000 else 0), label = "reveal")
                Text(if (revealed) "${whole(shown.toDouble())} Cal" else "??? Cal", style = LeanrType.headline.copy(fontWeight = FontWeight.Black),
                    color = if (revealed) Color(0.96f, 0.92f, 0.85f) else BOARD_INK,
                    modifier = Modifier.clip(CircleShape).background(BOARD_INK.copy(alpha = if (revealed) 1f else 0.12f)).padding(horizontal = 12.dp, vertical = 6.dp))
            }
        }
    }
    if (revealed) QuizReveal(meal, guess.toDouble(), eatOut)
    else Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(c.card)
        .border(1.dp, c.secondaryText.copy(alpha = 0.2f), RoundedCornerShape(22.dp)).padding(20.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text("YOUR GUESS", style = LeanrType.caption.copy(fontWeight = FontWeight.Bold, letterSpacing = 2.sp), color = c.secondaryText)
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(whole(guess.toDouble()), style = LeanrType.display(62f), color = c.text)
            Text("CAL", style = LeanrType.display(24f), color = c.secondaryText, modifier = Modifier.padding(bottom = 10.dp))
        }
        Slider(guess, { setGuess((it / 25).roundToInt() * 25f) }, valueRange = GUESS_RANGE, steps = 59,
            colors = SliderDefaults.colors(thumbColor = c.accent, activeTrackColor = c.accent),
            modifier = Modifier.semantics { contentDescription = "Your calorie guess, ${guess.toInt()} calories" })
        Row(Modifier.fillMaxWidth()) {
            Text(whole(GUESS_RANGE.start.toDouble()), style = LeanrType.label, color = c.secondaryText, modifier = Modifier.weight(1f))
            Text(whole(GUESS_RANGE.endInclusive.toDouble()), style = LeanrType.label, color = c.secondaryText)
        }
    }
}

@Composable
private fun QuizReveal(meal: Food, guess: Double, eatOut: EatOut?) {
    val c = Leanr.colours
    val gap = meal.cal - guess
    val close = abs(gap) <= 50
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(c.card)
        .border(1.dp, c.secondaryText.copy(alpha = 0.2f), RoundedCornerShape(22.dp)).padding(20.dp).semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(if (close) Icons.Filled.Verified else Icons.Filled.Warning, null, tint = if (close) c.accent else c.over)
            Text(when {
                close -> "Within 50. Nice."
                gap > 0 -> "${abs(gap).roundToInt()} Cal too low."
                else -> "${abs(gap).roundToInt()} Cal too high."
            }, style = LeanrType.display(28f), color = c.text)
        }
        GuessScale(guess, meal.cal)
        when {
            close -> Text("Most people miss by 200 or more.", style = LeanrType.callout, color = c.secondaryText)
            eatOut != null && gap > 50 -> Text(buildAnnotatedString {
                append("Miss by that ${eatOut.perWeek} times a week and it’s about ")
                withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append("${(gap * eatOut.perWeek).roundToInt()} calories") }
                append(" you never counted.")
            }, style = LeanrType.callout, color = c.secondaryText)
            else -> Text("Leanrrr has the real numbers for every item, so you never have to guess.", style = LeanrType.callout, color = c.secondaryText)
        }
    }
}

/** A line from the lowest to the highest guess, marking where you guessed and where the meal really sits. */
@Composable
private fun GuessScale(guess: Double, actual: Double) {
    val c = Leanr.colours
    var shown by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { shown = true }
    val moved by animateFloatAsState(if (shown) actual.toFloat() else guess.toFloat(), tween(900, delayMillis = 150), label = "scale")
    fun fraction(value: Float) = ((value.coerceIn(GUESS_RANGE) - GUESS_RANGE.start) / (GUESS_RANGE.endInclusive - GUESS_RANGE.start))
    BoxWithConstraints(Modifier.fillMaxWidth().height(78.dp)) {
        val width = maxWidth
        val guessX = width * fraction(guess.toFloat())
        val actualX = width * fraction(moved)
        Box(Modifier.align(Alignment.CenterStart).fillMaxWidth().height(6.dp).clip(CircleShape).background(c.secondaryText.copy(alpha = 0.15f)))
        Box(Modifier.align(Alignment.CenterStart).offset(x = minOf(guessX, actualX)).width(abs((actualX - guessX).value).dp).height(6.dp)
            .clip(CircleShape).background(c.over.copy(alpha = 0.45f)))
        Marker("You", guess, guessX, c.secondaryText, above = false)
        Marker("Real", actual, actualX, c.accent, above = true)
    }
}

@Composable
private fun androidx.compose.foundation.layout.BoxScope.Marker(label: String, value: Double, x: androidx.compose.ui.unit.Dp, colour: Color, above: Boolean) {
    Box(Modifier.align(Alignment.CenterStart).offset(x = x - 30.dp).width(60.dp).height(78.dp), contentAlignment = Alignment.Center) {
        Box(Modifier.size(16.dp).clip(CircleShape).background(Leanr.colours.card).padding(3.dp).clip(CircleShape).background(colour))
        Column(Modifier.offset(y = if (above) (-28).dp else 28.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(label.uppercase(), style = LeanrType.caption2.copy(fontWeight = FontWeight.Bold, letterSpacing = 1.sp), color = colour)
            Text(whole(value), style = LeanrType.subheadline.copy(fontWeight = FontWeight.Black), color = colour)
        }
    }
}

@Composable
private fun Plan(goals: Set<Goal>, pace: Double, eatOut: EatOut?, snags: Set<Snag>, targetsSet: Boolean, estimate: () -> Unit) {
    val c = Leanr.colours
    val direction = FirstRun.paceDirection(goals)
    Title("Your plan is ready.")
    val goalSummary = when {
        goals == setOf(Goal.LOSE, Goal.GAIN) -> "Lose fat, build muscle"
        Goal.LOSE in goals -> "Lose fat"
        Goal.GAIN in goals -> "Build muscle"
        else -> "Stay where I am"
    }
    val points = buildList {
        if (direction != null) {
            val daily = whole(pace * 1100)
            add(if (direction < 0) "A daily target about $daily Cal under maintenance" else "A daily target about $daily Cal over maintenance")
        }
        add(when {
            goals == setOf(Goal.LOSE, Goal.GAIN) -> "High-protein orders that still fit your calories"
            Goal.LOSE in goals -> "Lower-calorie swaps at the places you already go"
            Goal.GAIN in goals -> "The highest-protein order at every chain"
            else -> "Meals that fit your day before you order"
        })
        if (Snag.GUESSING in snags || Snag.UNKNOWN in snags) add("Real menu numbers, no more guessing")
        if (Snag.PROTEIN in snags) add("A protein score on everything you log")
        if (Snag.LATE in snags) add("Plan tomorrow tonight, tick it off later")
        if (Snag.SOCIAL in snags) add("Scan any menu when you’re out with friends")
        add("Weekly review of how you went")
    }
    CuttingBoard(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text("LEANRRR PLAN", style = LeanrType.caption.copy(fontWeight = FontWeight.Bold, letterSpacing = 2.sp), color = BOARD_INK)
            PlanLine("Goal", goalSummary)
            if (direction != null) PlanLine("Pace", (if (direction < 0) "Lose " else "Gain ") + paceText(pace) + " a week")
            PlanLine("Eating out", eatOut?.title ?: "Sometimes")
            HorizontalDivider(color = BOARD_INK.copy(alpha = 0.3f))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                points.forEach { point ->
                    Row(verticalAlignment = Alignment.Top) {
                        Icon(Icons.Filled.Check, null, tint = BOARD_INK, modifier = Modifier.size(20.dp))
                        Spacer(Modifier.width(10.dp))
                        Text(point, style = LeanrType.body, color = BOARD_INK)
                    }
                }
            }
        }
    }
    OutlinedButton(onClick = estimate, shape = RoundedCornerShape(14.dp), modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
        Icon(Icons.Outlined.TrackChanges, null, tint = c.accent)
        Spacer(Modifier.width(8.dp))
        Text(if (targetsSet) "Targets set. Change them" else "Work out my calorie target", style = LeanrType.headline, color = c.accent)
    }
    Text("Uses your age, height, weight and activity. Optional.", style = LeanrType.caption, color = c.secondaryText)
}

// MARK: Hard paywall

/** The offer a plan is bought with, as [Purchases.buy] chooses it. */
private fun offerPhases(details: ProductDetails?): List<ProductDetails.PricingPhase> {
    val offers = details?.subscriptionOfferDetails ?: return emptyList()
    val offer = offers.firstOrNull { it.offerId != null } ?: offers.firstOrNull() ?: return emptyList()
    return offer.pricingPhases.pricingPhaseList
}

/** The plans this Google account can still start a free week on. */
private fun trialPlans(products: Map<String, ProductDetails>): Set<String> =
    PremiumAccess.subscriptionIDs.filter { id -> FirstRun.freeTrial(offerPhases(products[id]).map { it.priceAmountMicros to it.billingPeriod }) != null }.toSet()

/** The Play price with its period ("A$34.99/year"). Debug builds fall back to the iOS StoreKit test prices, so the layout can be judged. */
private fun priceText(products: Map<String, ProductDetails>, id: String): String {
    val details = products[id]
    if (details != null) {
        if (details.productType == BillingClient.ProductType.INAPP) {
            return details.oneTimePurchaseOfferDetailsList?.firstOrNull()?.formattedPrice ?: details.oneTimePurchaseOfferDetails?.formattedPrice ?: "—"
        }
        val recurring = offerPhases(details).lastOrNull() ?: return "—"
        val unit = when (recurring.billingPeriod) { "P1Y" -> "year"; "P1M" -> "month"; "P1W", "P7D" -> "week"; else -> null }
        return if (unit != null) "${recurring.formattedPrice}/$unit" else recurring.formattedPrice
    }
    if (BuildConfig.DEBUG) return mapOf(PremiumAccess.YEARLY to "A$35.00/year", PremiumAccess.MONTHLY to "A$10.00/month",
        PremiumAccess.WEEKLY to "A$5.00/week", PremiumAccess.LIFETIME to "A$60.00")[id] ?: "—"
    return "—"
}

private fun perWeek(products: Map<String, ProductDetails>, id: String): String? {
    val recurring = offerPhases(products[id]).lastOrNull()
    if (recurring != null) return runCatching {
        NumberFormat.getCurrencyInstance().apply { currency = Currency.getInstance(recurring.priceCurrencyCode) }
            .format(recurring.priceAmountMicros / 1_000_000.0 / 52)
    }.getOrNull()
    return if (BuildConfig.DEBUG) "A$0.67" else null
}

/**
 * The paywall at the end of the first run: the free week (for accounts still eligible), the plans, Lifetime, Restore, Redeem
 * code, Terms and Privacy. Like iOS it has no skip; it's only ever shown here, once, and a lapsed trial keeps the free tier.
 */
@Composable
private fun HardPaywall(unlocked: () -> Unit, back: () -> Unit) {
    val c = Leanr.colours
    val context = LocalContext.current
    val activity = LocalActivity.current
    val scope = rememberCoroutineScope()
    val notifications = rememberNotificationAsk()
    var selected by remember { mutableStateOf(PremiumAccess.YEARLY) }
    var legal by remember { mutableStateOf<LegalDocument?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    var restoring by remember { mutableStateOf(false) }
    /** Set once the paywall has handed over, so Play's answer and a restore can't both finish onboarding. */
    var finished by remember { mutableStateOf(false) }
    /** Taken when the purchase sheet opens, in case the selection changes underneath it. */
    var startsTrial by remember { mutableStateOf(false) }
    BackHandler(onBack = back)
    LaunchedEffect(Unit) { Purchases.problem = null; Purchases.loadProducts() }
    // Someone who already has Even Leanrrr (a reinstall, a promo code) goes straight through.
    LaunchedEffect(Premium.isUnlocked) {
        if (!Premium.isUnlocked || finished) return@LaunchedEffect
        finished = true
        // The timeline promises a day 5 reminder, so ask now, then book it.
        if (startsTrial && notifications.request()) TrialReminderBooking.sync(context, Purchases.entitlement)
        unlocked()
    }

    val products = Purchases.products
    val trials = if (products.isEmpty() && BuildConfig.DEBUG) PremiumAccess.subscriptionIDs.toSet() else trialPlans(products)
    val isLifetime = selected == PremiumAccess.LIFETIME
    val hasTrial = !isLifetime && selected in trials
    val price = priceText(products, selected)

    Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = back) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = c.accent) }
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 24.dp).padding(top = 12.dp, bottom = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally) {
            Column(Modifier.widthIn(max = 600.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("EVEN LEANRRR", style = LeanrType.caption.copy(fontWeight = FontWeight.Bold, letterSpacing = 2.sp), color = c.accent)
                    Text(if (hasTrial) "Try it free for a week." else if (isLifetime) "Yours for good." else "Unlock Even Leanrrr.",
                        style = LeanrType.display(40f), color = c.text)
                }
                when {
                    hasTrial -> Column {
                        TimelineRow(Icons.Filled.LockOpen, "Today", "Everything unlocks. Scan menus, plan ahead, all of it.", last = false, filled = true)
                        TimelineRow(Icons.Filled.Notifications, "Day 5", "We send you a reminder that the trial is ending.", last = false, filled = false)
                        TimelineRow(Icons.Filled.CreditCard, "Day 7", "You’re charged $price unless you cancel before.", last = true, filled = false)
                    }
                    isLifetime -> Text("Pay once, keep Even Leanrrr forever. No subscription, no renewals.", style = LeanrType.headline, color = c.secondaryText)
                    else -> Text("Everything unlocks today. You’re charged $price now, and it renews until you cancel.", style = LeanrType.headline, color = c.secondaryText)
                }
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    PlanCard(selected == PremiumAccess.YEARLY, "Yearly", priceText(products, PremiumAccess.YEARLY),
                        perWeek(products, PremiumAccess.YEARLY)?.let { if (PremiumAccess.YEARLY in trials) "$it a week · 1 week free" else "$it a week" },
                        badge = "Best value") { selected = PremiumAccess.YEARLY }
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PlanCard(selected == PremiumAccess.MONTHLY, "Monthly", priceText(products, PremiumAccess.MONTHLY),
                            if (PremiumAccess.MONTHLY in trials) "1 week free" else "Renews monthly", compact = true, modifier = Modifier.weight(1f)) { selected = PremiumAccess.MONTHLY }
                        PlanCard(selected == PremiumAccess.WEEKLY, "Weekly", priceText(products, PremiumAccess.WEEKLY),
                            if (PremiumAccess.WEEKLY in trials) "1 week free" else "Renews weekly", compact = true, modifier = Modifier.weight(1f)) { selected = PremiumAccess.WEEKLY }
                    }
                    PlanCard(isLifetime, "Lifetime", priceText(products, PremiumAccess.LIFETIME), "One payment, never renews") { selected = PremiumAccess.LIFETIME }
                }
                // Only what Even Leanrrr adds, from the same list as the Even Leanrrr screen, so the two always agree.
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Text("WHAT EVEN LEANRRR ADDS", style = LeanrType.caption.copy(fontWeight = FontWeight.Bold, letterSpacing = 2.sp), color = c.secondaryText)
                    PremiumFeatures.all.forEach { feature ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(featureIcon(feature.key), null, tint = c.accent, modifier = Modifier.width(28.dp))
                            Spacer(Modifier.width(10.dp))
                            Text(feature.title, style = LeanrType.subheadline.copy(fontWeight = FontWeight.Medium), color = c.text)
                        }
                    }
                }
            }
        }
        Column(Modifier.fillMaxWidth().background(c.card.copy(alpha = 0.96f)).padding(horizontal = 24.dp).padding(top = 12.dp, bottom = 6.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Column(Modifier.widthIn(max = 600.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                PrimaryButton(if (hasTrial) "Start my free week" else if (isLifetime) "Buy Lifetime" else "Subscribe", enabled = activity != null) {
                    if (products[selected] == null || activity == null) {
                        problem = if (Purchases.available == false) Purchases.UNAVAILABLE_MESSAGE
                            else "Google Play isn’t answering right now. Check your connection and try again."
                    } else {
                        startsTrial = hasTrial
                        Purchases.buy(activity, selected)
                    }
                }
                Text(when {
                    hasTrial -> "1 week free, then $price. Renews automatically until cancelled. Cancel any time in Google Play before the trial ends."
                    isLifetime -> "$price, charged once."
                    else -> "$price, charged today. Renews automatically until cancelled. Cancel any time in Google Play at least a day before it renews."
                }, style = LeanrType.caption2, color = c.secondaryText, textAlign = TextAlign.Center)
                if (Purchases.pending) Text("Your purchase is waiting for Google Play to confirm it. Even Leanrrr turns on as soon as it does.",
                    style = LeanrType.caption2, color = c.secondaryText, textAlign = TextAlign.Center)
                Purchases.problem?.takeIf { products.isNotEmpty() }?.let { Text(it, style = LeanrType.caption2, color = c.over, textAlign = TextAlign.Center) }
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    SmallLink(if (restoring) "Restoring…" else "Restore") {
                        if (restoring) return@SmallLink
                        restoring = true
                        scope.launch {
                            val found = Purchases.restore()
                            restoring = false
                            if (!found) problem = Purchases.problem ?: "No Even Leanrrr purchase was found for this Google account."
                        }
                    }
                    SmallLink("Redeem code") { Purchases.redeemCode(context) }
                    SmallLink("Terms") { legal = LegalDocument.TERMS }
                    SmallLink("Privacy") { legal = LegalDocument.PRIVACY }
                }
            }
        }
    }
    legal?.let { document -> FullScreenSheet(onDismiss = { legal = null }) { LegalDocumentScreen(document, onBack = { legal = null }) } }
    problem?.let { message ->
        AlertDialog(onDismissRequest = { problem = null }, confirmButton = { TextButton(onClick = { problem = null }) { Text("OK") } },
            title = { Text("Couldn’t complete that", style = LeanrType.headline) }, text = { Text(message, style = LeanrType.subheadline) })
    }
}

// MARK: Pieces

/** The welcome card: a meal written up like a docket, with the numbers Leanrrr would show. */
@Composable
private fun OrderTicket(meal: Food?, chain: String?, modifier: Modifier = Modifier) {
    CuttingBoard(modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(24.dp).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth()) {
                Text("ORDER", style = LeanrType.caption.copy(fontWeight = FontWeight.Bold, letterSpacing = 2.sp), color = BOARD_INK, modifier = Modifier.weight(1f))
                Text(chain ?: "Leanrrr", style = LeanrType.label, color = BOARD_INK)
            }
            Text(meal?.name ?: "Grilled chicken burger", style = LeanrType.title, color = BOARD_INK, maxLines = 2)
            Row(Modifier.fillMaxWidth()) {
                listOf(Triple(meal?.cal ?: 520.0, "", "Cal"), Triple(meal?.p ?: 38.0, "g", "protein"), Triple(meal?.c ?: 45.0, "g", "carbs"),
                    Triple(meal?.f ?: 18.0, "g", "fat")).forEach { (value, suffix, unit) ->
                    Column(Modifier.weight(1f)) {
                        Text(whole(value) + suffix, style = LeanrType.title3.copy(fontWeight = FontWeight.Bold), color = BOARD_INK)
                        Text(unit, style = LeanrType.caption, color = BOARD_INK)
                    }
                }
            }
        }
    }
}

@Composable
private fun Point(icon: ImageVector, text: String) {
    val c = Leanr.colours
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = c.accent, modifier = Modifier.width(24.dp))
        Spacer(Modifier.width(10.dp))
        Text(text, style = LeanrType.subheadline.copy(fontWeight = FontWeight.Medium), color = c.text)
    }
}

/** One answer on a question screen. Single-choice rows show a ring; multiple-choice rows a box; rows that move straight on a chevron. */
@Composable
private fun ChoiceRow(selected: Boolean, icon: ImageVector?, multiple: Boolean = false, navigates: Boolean = false, onClick: () -> Unit,
                      label: @Composable ColumnScope.() -> Unit) {
    val c = Leanr.colours
    val shape = RoundedCornerShape(16.dp)
    Row(Modifier.fillMaxWidth().clip(shape).background(c.card).border(if (selected) 2.dp else 1.dp, if (selected) c.accent else c.secondaryText.copy(alpha = 0.2f), shape)
        .clickable(onClick = onClick).padding(16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        if (icon != null) Box(Modifier.size(36.dp).clip(CircleShape).background(c.accent.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = c.accent, modifier = Modifier.size(20.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp), content = label)
        when {
            navigates -> Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = c.secondaryText)
            else -> Icon(
                when { multiple && selected -> Icons.Filled.CheckBox; multiple -> Icons.Filled.CheckBoxOutlineBlank; selected -> Icons.Filled.CheckCircle; else -> Icons.Filled.RadioButtonUnchecked },
                if (selected) "Selected" else null, tint = if (selected) c.accent else c.secondaryText.copy(alpha = 0.5f))
        }
    }
}

@Composable
private fun PlanLine(label: String, value: String) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = LeanrType.subheadline, color = BOARD_INK, modifier = Modifier.weight(1f))
        Text(value, style = LeanrType.headline, color = BOARD_INK, textAlign = TextAlign.End)
    }
}

@Composable
private fun AccessRow(icon: ImageVector, title: String, detail: String, done: Boolean, allow: () -> Unit) {
    val c = Leanr.colours
    val shape = RoundedCornerShape(16.dp)
    Row(Modifier.fillMaxWidth().clip(shape).background(c.card).border(1.dp, c.secondaryText.copy(alpha = 0.2f), shape).padding(16.dp),
        verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Icon(icon, null, tint = c.accent, modifier = Modifier.size(28.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(title, style = LeanrType.headline, color = c.text)
            Text(detail, style = LeanrType.subheadline, color = c.secondaryText)
        }
        if (done) Icon(Icons.Filled.CheckCircle, "Done", tint = c.accent, modifier = Modifier.size(28.dp))
        else OutlinedButton(onClick = allow) { Text("Allow", style = LeanrType.subheadline.copy(fontWeight = FontWeight.SemiBold), color = c.accent) }
    }
}

@Composable
private fun TimelineRow(icon: ImageVector, title: String, detail: String, last: Boolean, filled: Boolean) {
    val c = Leanr.colours
    Row(Modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.size(34.dp).clip(CircleShape).background(if (filled) c.accent else c.accent.copy(alpha = 0.14f)), contentAlignment = Alignment.Center) {
                Icon(icon, null, tint = if (filled) Color.White else c.accent, modifier = Modifier.size(18.dp))
            }
            if (!last) Box(Modifier.width(2.dp).height(36.dp).background(c.accent.copy(alpha = 0.25f)))
        }
        Column(Modifier.padding(top = 6.dp, bottom = if (last) 0.dp else 14.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = LeanrType.headline, color = c.text)
            Text(detail, style = LeanrType.subheadline, color = c.secondaryText)
        }
    }
}

@Composable
private fun PlanCard(selected: Boolean, title: String, price: String, note: String?, badge: String? = null, compact: Boolean = false,
                     modifier: Modifier = Modifier, onClick: () -> Unit) {
    val c = Leanr.colours
    val shape = RoundedCornerShape(16.dp)
    Column(modifier.fillMaxWidth().clip(shape).background(if (selected) c.accent.copy(alpha = 0.08f) else c.card)
        .border(if (selected) 2.dp else 1.dp, if (selected) c.accent else c.secondaryText.copy(alpha = 0.2f), shape)
        .clickable(onClick = onClick).padding(if (compact) 14.dp else 16.dp)
        .semantics(mergeDescendants = true) { if (selected) contentDescription = "$title, selected" },
        verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, style = LeanrType.headline, color = c.text, modifier = Modifier.weight(1f))
            if (badge != null) Text(badge.uppercase(), style = LeanrType.caption2.copy(fontWeight = FontWeight.Bold, letterSpacing = 1.sp),
                color = if (c.dark) Color.Black else Color.White,
                modifier = Modifier.clip(CircleShape).background(c.accent).padding(horizontal = 8.dp, vertical = 4.dp))
            else if (!compact) Icon(if (selected) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked, null,
                tint = if (selected) c.accent else c.secondaryText.copy(alpha = 0.5f))
        }
        Text(price, style = (if (compact) LeanrType.subheadline else LeanrType.title3).copy(fontWeight = FontWeight.Bold), color = c.text)
        if (note != null) Text(note, style = LeanrType.caption, color = c.secondaryText)
    }
}

@Composable
private fun SmallLink(title: String, onClick: () -> Unit) {
    TextButton(onClick = onClick) { Text(title, style = LeanrType.label, color = Leanr.colours.secondaryText) }
}

@Composable
private fun PrimaryButton(title: String, enabled: Boolean = true, onClick: () -> Unit) {
    val c = Leanr.colours
    Button(onClick = onClick, enabled = enabled, colors = ButtonDefaults.buttonColors(containerColor = c.accent, contentColor = if (c.dark) Color.Black else Color.White),
        shape = RoundedCornerShape(14.dp), modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
        Text(title, style = LeanrType.headline.copy(fontWeight = FontWeight.Bold))
    }
}
