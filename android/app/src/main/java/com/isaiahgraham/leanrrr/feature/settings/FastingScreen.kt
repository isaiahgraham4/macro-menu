package com.isaiahgraham.leanrrr.feature.settings

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Article
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import com.isaiahgraham.leanrrr.AppServices
import com.isaiahgraham.leanrrr.data.AppData
import com.isaiahgraham.leanrrr.data.Fast
import com.isaiahgraham.leanrrr.data.Fasting
import com.isaiahgraham.leanrrr.data.Prefs
import com.isaiahgraham.leanrrr.data.addFast
import com.isaiahgraham.leanrrr.data.deleteFast
import com.isaiahgraham.leanrrr.data.editFast
import com.isaiahgraham.leanrrr.data.endFast
import com.isaiahgraham.leanrrr.data.rememberBoolPref
import com.isaiahgraham.leanrrr.data.setFastGoal
import com.isaiahgraham.leanrrr.data.setFastStart
import com.isaiahgraham.leanrrr.data.startFast
import com.isaiahgraham.leanrrr.feature.find.StepperRow
import com.isaiahgraham.leanrrr.feature.meal.SwipeToDelete
import com.isaiahgraham.leanrrr.feature.today.DayPickerDialog
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

// A port of FastingView.swift: Settings → Fasting is the whole tracker (timer, window clock, plan, goal alert, stages, the last
// week, history and the research), and FastingAlert, the goal notification. The tracker is for adults only.

/** The fasting tracker's colour, kept apart from the accent the way water has cyan (systemIndigo). */
private val fastTint: Color @Composable get() = if (Leanr.colours.dark) Color(0xFF5E5CE6) else Color(0xFF5856D6)
/** The eating window's colour (systemOrange). */
private val eatTint: Color @Composable get() = if (Leanr.colours.dark) Color(0xFFFF9F0A) else Color(0xFFFF9500)

/** "Tue 8:00 pm". */
private fun dayAndTime(at: Instant): String =
    at.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("EEE ", Locale.getDefault())) + Fasting.timeText(at)

/** "Tue 15 Dec". */
private fun shortDay(at: Instant): String = at.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("EEE d MMM", Locale.getDefault()))

/** Settings → Fasting. */
@Composable
internal fun FastingScreen(onBack: () -> Unit) {
    val store = AppServices.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val ask = rememberNotificationAsk()
    var alert by rememberBoolPref(FastingAlert.ON_KEY, true)
    val adult = FastingAlert.adult
    var editing by remember { mutableStateOf<Fast?>(null) }
    var adding by remember { mutableStateOf(false) }
    // The ring ticks every second; everything else reads the same clock.
    var now by remember { mutableStateOf(Instant.now()) }
    LaunchedEffect(Unit) { while (true) { now = Instant.now(); delay(1000) } }

    if (editing != null || adding) {
        FastEditorScreen(editing, onDone = { editing = null; adding = false })
        return
    }

    /** Starting a fast with the alert on asks to send notifications, as iOS does when it books the alert. */
    fun started(ok: Boolean) {
        if (ok && alert) scope.launch { if (ask.request()) FastingAlert.refresh(context, store.data) }
    }

    val data = store.data
    val fast = Fasting.current(data)
    val goal = Fasting.goal(data)
    SettingsPage("Fasting", onBack) {
        if (adult) {
            item(key = "timer") {
                SettingsSection(footer = { FastActions(fast, now, started = ::started) }) {
                    Box(Modifier.fillMaxWidth().padding(vertical = 16.dp), contentAlignment = Alignment.Center) {
                        FastDial(fast, goal, now, Fasting.startMinute(data))
                    }
                    if (fast != null) {
                        androidx.compose.material3.HorizontalDivider(Modifier.padding(start = 16.dp), color = Leanr.colours.separator, thickness = 0.5.dp)
                        ValueRow("Started", dayAndTime(fast.start)) { editing = fast }
                        ValueRow(if (fast.reachedGoal(now)) "Goal reached" else "Goal", dayAndTime(fast.goalTime), divider = false)
                    }
                }
            }
            item(key = "window") {
                SettingsSection("Your fasting window",
                    footerText = "Drag the moon to change when you stop eating, and the fork and knife to change when you start again. " +
                        Fasting.timingNote(Fasting.startMinute(data))) {
                    FastingClock(Modifier.padding(vertical = 6.dp))
                }
            }
            item(key = "plan") { FastingPlanSection(goal) }
            item(key = "alert") {
                SettingsSection(footerText = "Fasts never change your calories or targets.") {
                    SwitchRow("Tell me when I reach my goal", alert, { on ->
                        alert = on
                        if (on && fast != null) scope.launch { ask.request(); FastingAlert.refresh(context, store.data) }
                        else FastingAlert.refresh(context, store.data)
                    }, divider = false)
                }
            }
            item(key = "stages") { StagesSection(fast, goal, now) }
            item(key = "week") { WeekSection(data, goal, now) }
            item(key = "history") { HistorySection(data, now, edit = { editing = it }, add = { adding = true }) }
        } else {
            item(key = "adults") { SettingsSection { NoteRow("The fasting tracker is for adults (18 and over).", primary = true) } }
        }
        fastingFacts()
    }
}

/** Start or end, and the quicker choices under them: from the planned start, from the last food, or at the food logged since. */
@Composable
private fun FastActions(fast: Fast?, now: Instant, started: (Boolean) -> Unit) {
    val store = AppServices.store
    val tint = fastTint
    val colours = ButtonDefaults.buttonColors(containerColor = tint, contentColor = Color.White)
    Column(Modifier.fillMaxWidth().padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        @Composable fun big(title: String, onClick: () -> Unit) =
            Button(onClick, Modifier.fillMaxWidth().height(50.dp), colors = colours, shape = RoundedCornerShape(12.dp)) { Text(title, style = LeanrType.headline) }
        @Composable fun small(title: String, onClick: () -> Unit) =
            Button(onClick, Modifier.fillMaxWidth(), colors = colours, shape = RoundedCornerShape(12.dp)) {
                Text(title, style = LeanrType.subheadline, textAlign = TextAlign.Center)
            }
        if (fast != null) {
            big("End fast") { store.endFast() }
            Fasting.foodDuring(fast, store.data, now)?.let { food ->
                small("End at ${Fasting.timeText(food)}, when food was logged") { store.endFast(food) }
            }
        } else {
            big("Start fast") { started(store.startFast()) }
            val planned = Fasting.missedStart(store.data, now)
            val food = if (planned == null) Fasting.lastFood(store.data, now) else null
            if (planned != null) small("Start from ${Fasting.timeText(planned)}, your planned start") { started(store.startFast(planned)) }
            else if (food != null) small("Start from last food, ${Fasting.timeText(food)}") { started(store.startFast(food)) }
        }
    }
}

/** The ring for the running fast, or the plan when there isn't one. */
@Composable
private fun FastDial(fast: Fast?, goal: Double, now: Instant, start: Int?) {
    val c = Leanr.colours
    val tint = fastTint
    val length = fast?.length(now) ?: 0.0
    val target = (fast?.goalHours ?: goal) * 3600
    val reached = fast != null && length >= target
    val progress = min(1.0, length / maxOf(target, 1.0)).toFloat()
    Box(Modifier.size(220.dp).semantics(mergeDescendants = true) {}, contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(220.dp)) {
            val width = 14.dp.toPx()
            val inset = width / 2
            val arcSize = Size(size.width - width, size.height - width)
            drawArc(tint.copy(alpha = 0.14f), 0f, 360f, false, Offset(inset, inset), arcSize, style = Stroke(width))
            if (progress > 0) drawArc(tint, -90f, 360f * progress, false, Offset(inset, inset), arcSize, style = Stroke(width, cap = StrokeCap.Round))
        }
        Column(Modifier.padding(28.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            if (fast != null) {
                Text(if (reached) "Goal reached" else "Fasting", style = LeanrType.label, color = if (reached) tint else c.secondaryText)
                val total = length.toLong()
                Text("%d:%02d:%02d".format(total / 3600, (total % 3600) / 60, total % 60), style = LeanrType.display(40f), color = c.text, maxLines = 1)
                Text(if (reached) "${Fasting.text(length - target)} past ${Fasting.planName(goal)}" else "${Fasting.text(target - length)} to go",
                    style = LeanrType.caption, color = c.secondaryText, maxLines = 1)
            } else {
                Text(Fasting.planName(goal), style = LeanrType.display(44f), color = c.text, maxLines = 1)
                Text("Fast ${goal.toInt()} hours, eat in ${24 - goal.toInt()}", style = LeanrType.caption, color = c.secondaryText, textAlign = TextAlign.Center)
                if (start != null) Text("${Fasting.clockText(start)} to ${Fasting.clockText(Fasting.endMinute(start, goal))}",
                    style = LeanrType.caption, color = c.secondaryText, maxLines = 1)
            }
        }
    }
}

/**
 * A 24 hour clock with the planned fast as an arc. Drag the moon to change when the fast starts (in 15 minute steps), and the
 * fork and knife to change when it ends, which changes the plan's hours. Midnight is at the top.
 */
@Composable
private fun FastingClock(modifier: Modifier = Modifier) {
    val store = AppServices.store
    val c = Leanr.colours
    val tint = fastTint
    val eat = eatTint
    val haptics = LocalHapticFeedback.current
    val density = LocalDensity.current
    var draggingStart by remember { mutableStateOf<Int?>(null) }
    var draggingHours by remember { mutableStateOf<Double?>(null) }
    val start = draggingStart ?: Fasting.startMinute(store.data)
    val hours = draggingHours ?: Fasting.goal(store.data)
    val end = Fasting.endMinute(start, hours)
    LaunchedEffect(draggingStart, draggingHours) { if (draggingStart != null || draggingHours != null) haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove) }

    val side = 260.dp
    val ring = 26.dp
    val radius = side / 2 - ring / 2 - 18.dp
    val handle = 34.dp
    fun point(minute: Int, r: Float): Offset {
        val angle = minute / 1440.0 * 2 * PI
        return Offset((sin(angle) * r).toFloat(), (-cos(angle) * r).toFloat())
    }
    /** The minute of the day under a point, measured from the clock's centre. */
    fun minuteAt(position: Offset, centre: Offset): Int {
        var angle = atan2((position.x - centre.x).toDouble(), -(position.y - centre.y).toDouble())
        if (angle < 0) angle += 2 * PI
        return (angle / (2 * PI) * 1440).toInt() % 1440
    }
    val description = "Fasting ${Fasting.clockText(start)} to ${Fasting.clockText(end)}. " +
        if (hours >= 24) "No eating window" else "Eating ${Fasting.clockText(end)} to ${Fasting.clockText(start)}"

    Box(modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Box(
            Modifier.size(side)
                .semantics {
                    contentDescription = description
                    customActions = listOf(
                        CustomAccessibilityAction("Fast starts 15 minutes later") { store.setFastStart(start + 15) },
                        CustomAccessibilityAction("Fast starts 15 minutes earlier") { store.setFastStart(start - 15) },
                        CustomAccessibilityAction("Eating starts an hour later") { store.setFastGoal(hours + 1) },
                        CustomAccessibilityAction("Eating starts an hour earlier") { store.setFastGoal(hours - 1) },
                    )
                }
                .pointerInput(Unit) {
                    val r = with(density) { radius.toPx() }
                    val grab = with(density) { (handle / 2 + 10.dp).toPx() }
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        val centre = Offset(size.width / 2f, size.height / 2f)
                        val currentStart = Fasting.startMinute(store.data)
                        val currentEnd = Fasting.endMinute(currentStart, Fasting.goal(store.data))
                        fun distance(minute: Int): Float { val p = centre + point(minute, r); return hypot(down.position.x - p.x, down.position.y - p.y) }
                        val toMoon = distance(currentStart); val toFork = distance(currentEnd)
                        // A touch away from both handles is left alone, so the page still scrolls.
                        val moving = when {
                            toMoon <= grab && toMoon <= toFork -> "start"
                            toFork <= grab -> "end"
                            else -> return@awaitEachGesture
                        }
                        down.consume()
                        fun update(position: Offset) {
                            val minute = minuteAt(position, centre)
                            if (moving == "start") draggingStart = ((minute / 15.0).roundToInt() * 15) % 1440
                            else {
                                val span = ((minute - currentStart + 1440) % 1440) / 60.0
                                val whole = if (Math.round(span) == 0L) 24.0 else Math.round(span).toDouble()
                                draggingHours = whole.coerceIn(Fasting.GOAL_RANGE.start, Fasting.GOAL_RANGE.endInclusive)
                            }
                        }
                        update(down.position)
                        drag(down.id) { change -> update(change.position); change.consume() }
                        draggingStart?.let { store.setFastStart(it) }
                        draggingHours?.let { store.setFastGoal(it) }
                        draggingStart = null; draggingHours = null
                    }
                },
            contentAlignment = Alignment.Center,
        ) {
            val tickColour = c.secondaryText
            Canvas(Modifier.size(side)) {
                val r = radius.toPx(); val w = ring.toPx()
                val centre = Offset(size.width / 2, size.height / 2)
                val topLeft = Offset(centre.x - r, centre.y - r)
                drawCircle(eat.copy(alpha = 0.18f), r, centre, style = Stroke(w))
                drawArc(tint, start / 1440f * 360f - 90f, min(hours / 24, 1.0).toFloat() * 360f, false, topLeft, Size(r * 2, r * 2), style = Stroke(w, cap = StrokeCap.Butt))
                for (hour in 0 until 24) {
                    val major = hour % 6 == 0
                    val outer = r - w / 2 - 10.dp.toPx() + (if (major) 4.dp.toPx() else 2.5.dp.toPx())
                    val inner = outer - (if (major) 8.dp.toPx() else 5.dp.toPx())
                    val a = hour * 15.0 / 180 * PI
                    drawLine(tickColour.copy(alpha = if (major) 0.6f else 0.25f),
                        centre + Offset((sin(a) * inner).toFloat(), (-cos(a) * inner).toFloat()),
                        centre + Offset((sin(a) * outer).toFloat(), (-cos(a) * outer).toFloat()), if (major) 2.dp.toPx() else 1.dp.toPx())
                }
            }
            // Hour labels at midnight, 6, midday and 6.
            for (hour in listOf(0, 6, 12, 18)) {
                val p = with(density) { point(hour * 60, (radius - ring / 2 - 28.dp).toPx()) }
                Text(Fasting.clockText(hour * 60).replace(":00", ""), style = LeanrType.caption2, color = c.secondaryText, maxLines = 1,
                    modifier = Modifier.offset { IntOffset(p.x.roundToInt(), p.y.roundToInt()) })
            }
            Column(Modifier.widthIn(max = radius * 1.25f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text("Fasting", style = LeanrType.label, color = tint)
                Text("${Fasting.clockText(start)} to ${Fasting.clockText(end)}", style = LeanrType.subheadline.copy(fontWeight = FontWeight.SemiBold), color = c.text, maxLines = 1)
                Text("Eating", style = LeanrType.label, color = eat, modifier = Modifier.padding(top = 6.dp))
                Text(if (hours >= 24) "No eating window" else "${Fasting.clockText(end)} to ${Fasting.clockText(start)}", style = LeanrType.subheadline, color = c.text, maxLines = 1)
            }
            ClockHandle(Icons.Filled.Bedtime, filled = true, offset = with(density) { point(start, radius.toPx()) }, size = handle)
            ClockHandle(Icons.Filled.Restaurant, filled = false, offset = with(density) { point(end, radius.toPx()) }, size = handle)
        }
    }
}

@Composable
private fun ClockHandle(icon: androidx.compose.ui.graphics.vector.ImageVector, filled: Boolean, offset: Offset, size: androidx.compose.ui.unit.Dp) {
    val tint = fastTint
    Box(
        Modifier.offset { IntOffset(offset.x.roundToInt(), offset.y.roundToInt()) }.size(size).clip(CircleShape)
            .background(if (filled) tint else Leanr.colours.card).border(2.dp, tint, CircleShape),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, null, tint = if (filled) Color.White else tint, modifier = Modifier.size(16.dp)) }
}

/** The usual plans, a stepper for anything from 10 to 24 hours, and what the research found for fasts of that length. */
@Composable
private fun FastingPlanSection(goal: Double) {
    val store = AppServices.store
    val c = Leanr.colours
    val tint = fastTint
    val note = Fasting.note(goal)
    SettingsSection("Plan",
        footerText = "Fast for ${goal.toInt()} hours and eat within the other ${24 - goal.toInt()}. Changing the plan also changes the fast that's going.") {
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (hours in Fasting.plans) {
                val chosen = goal == hours
                Text(Fasting.planName(hours), style = LeanrType.subheadline.copy(fontWeight = if (chosen) FontWeight.SemiBold else FontWeight.Normal),
                    color = if (chosen) tint else c.secondaryText, maxLines = 1,
                    modifier = Modifier.semantics { selected = chosen }.clip(CircleShape)
                        .background((if (chosen) tint else c.secondaryText).copy(alpha = 0.14f)).clickable { store.setFastGoal(hours) }
                        .padding(horizontal = 14.dp, vertical = 7.dp))
            }
        }
        androidx.compose.material3.HorizontalDivider(Modifier.padding(start = 16.dp), color = c.separator, thickness = 0.5.dp)
        StepperRow("Fast for ${goal.toInt()} hours", goal.toInt(), Fasting.GOAL_RANGE.start.toInt()..Fasting.GOAL_RANGE.endInclusive.toInt(),
            { store.setFastGoal(it.toDouble()) })
        Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.padding(horizontal = 16.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(note.title, style = LeanrType.headline, color = c.text)
            Text("Good for: ${note.goodFor}", style = LeanrType.subheadline.copy(fontWeight = FontWeight.Medium), color = tint)
            note.evidence.forEach { Text(it, style = LeanrType.subheadline, color = c.secondaryText) }
        }
    }
}

@Composable
private fun StagesSection(fast: Fast?, goal: Double, now: Instant) {
    val c = Leanr.colours
    val tint = fastTint
    val hours = fast?.hours(now)
    val target = fast?.goalHours ?: goal
    SettingsSection("During a fast",
        footerText = "Rough timings from fasting research. When the switch happens depends on what you last ate and how active you've been.") {
        Fasting.stages.forEach { stage ->
            val current = hours?.let { Fasting.stage(it).from == stage.from } ?: false
            Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.padding(horizontal = 16.dp, vertical = 10.dp)) {
                Text("${stage.from.toInt()} h", style = LeanrType.subheadline.copy(fontWeight = FontWeight.SemiBold), color = if (current) tint else c.secondaryText,
                    modifier = Modifier.width(48.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(stage.title, style = LeanrType.subheadline.copy(fontWeight = if (current) FontWeight.SemiBold else FontWeight.Normal), color = c.text)
                    Text(stage.detail, style = LeanrType.caption, color = c.secondaryText)
                }
                if (current) Text("Now", style = LeanrType.caption.copy(fontWeight = FontWeight.SemiBold), color = tint, modifier = Modifier.padding(start = 8.dp))
            }
            androidx.compose.material3.HorizontalDivider(Modifier.padding(start = 16.dp), color = c.separator, thickness = 0.5.dp)
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
            Text("${target.toInt()} h", style = LeanrType.subheadline.copy(fontWeight = FontWeight.SemiBold), color = c.secondaryText, modifier = Modifier.width(48.dp))
            Text("Your goal", style = LeanrType.subheadline, color = c.text)
        }
    }
}

@Composable
private fun WeekSection(data: AppData, goal: Double, now: Instant) {
    val summary = Fasting.week(data, now)
    val recent = Fasting.finished(data).take(14).reversed()
    if (summary.count == 0 && recent.isEmpty()) return
    SettingsSection("Last 7 days") {
        ValueRow("Fasts", "${summary.count}")
        ValueRow("Goal reached", "${summary.reached} of ${summary.count}")
        summary.averageHours?.let { ValueRow("Average", Fasting.text(it * 3600)) }
        summary.longestHours?.let { ValueRow("Longest", Fasting.text(it * 3600)) }
        val streak = Fasting.streak(data, now)
        if (streak > 0) ValueRow("Streak", "$streak days")
        if (recent.size >= 2) FastChart(recent, goal, now)
    }
}

/** Hours fasted for the last fasts, each bar full colour once it reached its goal, against a dashed goal line. */
@Composable
private fun FastChart(fasts: List<Fast>, goal: Double, now: Instant) {
    val c = Leanr.colours
    val tint = fastTint
    val measurer = androidx.compose.ui.text.rememberTextMeasurer()
    val small = LeanrType.caption2.copy(color = c.secondaryText)
    val top = maxOf(goal, fasts.maxOf { it.hours(now) }) * 1.1
    Canvas(Modifier.fillMaxWidth().height(156.dp).padding(horizontal = 16.dp, vertical = 8.dp)
        .semantics { contentDescription = "Hours fasted for your last ${fasts.size} fasts, against your goal" }) {
        val left = 28.dp.toPx(); val bottom = 16.dp.toPx()
        val plot = size.height - bottom
        fun y(hours: Double) = (plot * (1 - hours / top)).toFloat()
        for (mark in listOf(0.0, goal)) {
            val label = measurer.measure("${mark.toInt()} h", small)
            drawText(label, topLeft = Offset(0f, y(mark) - label.size.height / 2f))
        }
        val slot = (size.width - left) / fasts.size
        fasts.forEachIndexed { i, fast ->
            val h = fast.hours(now)
            val barWidth = minOf(slot * 0.6f, 18.dp.toPx())
            val x = left + slot * i + (slot - barWidth) / 2
            drawRoundRect(if (fast.reachedGoal(now)) tint else tint.copy(alpha = 0.35f), Offset(x, y(h)), Size(barWidth, plot - y(h)),
                androidx.compose.ui.geometry.CornerRadius(3.dp.toPx()))
        }
        drawLine(c.secondaryText, Offset(left, y(goal)), Offset(size.width, y(goal)), 1.dp.toPx(),
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx())))
        val first = measurer.measure(fasts.first().start.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("d MMM", Locale.getDefault())), small)
        drawText(first, topLeft = Offset(left, plot + 2.dp.toPx()))
        val last = measurer.measure(fasts.last().start.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("d MMM", Locale.getDefault())), small)
        drawText(last, topLeft = Offset(size.width - last.size.width, plot + 2.dp.toPx()))
    }
}

@Composable
private fun HistorySection(data: AppData, now: Instant, edit: (Fast) -> Unit, add: () -> Unit) {
    val store = AppServices.store
    val c = Leanr.colours
    val tint = fastTint
    val finished = Fasting.finished(data)
    SettingsSection("History", footerText = if (finished.isEmpty()) null else "Tap a fast to change its times. Swipe to delete.") {
        finished.take(60).forEach { fast ->
            androidx.compose.runtime.key(fast.id) {
                SwipeToDelete(onDelete = { store.deleteFast(fast.id) }) {
                    val reached = fast.reachedGoal(now)
                    Column {
                        Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.clickable { edit(fast) }.padding(horizontal = 16.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(shortDay(fast.start), style = LeanrType.subheadline, color = c.text)
                                fast.end?.let { Text("${Fasting.timeText(fast.start)} to ${Fasting.timeText(it)}", style = LeanrType.caption, color = c.secondaryText) }
                            }
                            Text(Fasting.text(fast.length(now)), style = LeanrType.subheadline.copy(fontWeight = FontWeight.Medium), color = c.text)
                            Spacer(Modifier.width(8.dp))
                            Icon(if (reached) Icons.Filled.CheckCircle else Icons.Outlined.Circle, if (reached) "Goal reached" else "Goal not reached",
                                tint = if (reached) tint else c.secondaryText, modifier = Modifier.size(22.dp))
                        }
                        androidx.compose.material3.HorizontalDivider(Modifier.padding(start = 16.dp), color = c.separator, thickness = 0.5.dp)
                    }
                }
            }
        }
        LinkRow("Add a past fast", Icons.Filled.Add, divider = false, chevron = false, titleColour = null, onClick = add)
    }
}

/** What the research says, who shouldn't fast, and the sources. Shown to everyone, under the tracker. */
private fun androidx.compose.foundation.lazy.LazyListScope.fastingFacts() {
    item(key = "summary") {
        val c = Leanr.colours
        val tint = fastTint
        SettingsSection("The research in short") {
            Fasting.summary.forEach { line ->
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)) {
                    Box(Modifier.padding(top = 8.dp, end = 10.dp).size(6.dp).clip(CircleShape).background(tint))
                    Text(line, style = LeanrType.body, color = c.text)
                }
            }
        }
    }
    item(key = "research") {
        SettingsSection("What the research says") {
            listOf(
                "In a review of 99 trials (BMJ 2025), every kind of intermittent fasting led to some weight loss compared with eating as usual, about the same as cutting calories every day. Alternate-day fasting did a little better in short trials, about 1.3 kg more, which the authors judged too small to matter.",
                "In a 12-month trial of 139 adults (NEJM 2022), people who cut calories and ate only between 8 am and 4 pm lost 8.0 kg, and people who only cut calories lost 6.3 kg. The gap wasn't statistically clear. An eating window mostly helps by making it easier to eat less.",
                "In a 12-week trial of 16:8 with no other changes (JAMA Internal Medicine 2020), weight loss was no better than eating three meals a day, and the fasting group lost a little more lean mass. Keep an eye on your protein target in your eating window.",
                "Timing may matter for blood sugar. In a small 5-week trial of 8 men with prediabetes (Cell Metabolism 2018), eating within 6 hours and finishing before 3 pm improved insulin sensitivity and blood pressure without any weight loss.",
                "After about 12 hours without food the body switches from glucose to fat and ketones. Researchers think this switch drives many of fasting's effects, but most of that evidence comes from animals and short human trials.",
            ).let { lines -> lines.forEachIndexed { i, line -> NoteRow(line, divider = i < lines.lastIndex, primary = true) } }
        }
    }
    item(key = "before") {
        SettingsSection("Before you fast", footerText = "From healthdirect, the Australian Government's health advice service. Leanrrr isn't medical advice.") {
            listOf(
                "Intermittent fasting isn't recommended for children and teenagers, older adults, or anyone who is underweight, pregnant or breastfeeding, has or has had an eating disorder, or takes daily medicine that must be taken with food.",
                "If you take diabetes medicines or are having cancer treatment, talk to your doctor first.",
                "You can drink water at any time, including while fasting. Expect to feel hungry at first, and maybe get headaches.",
                "Stop and see a doctor if you feel weak, anxious or irritable, can't concentrate, or can't do your usual activities.",
            ).let { lines -> lines.forEachIndexed { i, line -> NoteRow(line, divider = i < lines.lastIndex, primary = true) } }
        }
    }
    item(key = "sources") {
        val context = LocalContext.current
        SettingsSection("Sources") {
            Fasting.sources.forEachIndexed { i, (title, url) ->
                LinkRow(title, Icons.AutoMirrored.Outlined.Article, divider = i < Fasting.sources.lastIndex, chevron = false) { openUrl(context, url) }
            }
        }
    }
}

/** Changes a fast's times, or logs one that has already ended (`fast` null). */
@Composable
private fun FastEditorScreen(fast: Fast?, onDone: () -> Unit) {
    val store = AppServices.store
    val c = Leanr.colours
    val running = fast != null && fast.end == null
    val (initialStart, initialEnd) = remember {
        if (fast != null) fast.start to (fast.end ?: Instant.now())
        else {
            // Midday, today if it has passed or else yesterday, and before any fast that's going.
            val zone = ZoneId.systemDefault(); val now = Instant.now()
            val noon = LocalDate.now(zone).atTime(12, 0).atZone(zone).toInstant()
            val base = if (!noon.isAfter(now)) noon else noon.atZone(zone).minusDays(1).toInstant()
            val end = minOf(base, Fasting.current(store.data)?.start?.minusSeconds(60) ?: now)
            end.minusMillis((Fasting.goal(store.data) * 3_600_000).toLong()) to end
        }
    }
    var start by remember { mutableStateOf(initialStart) }
    var end by remember { mutableStateOf(initialEnd) }
    val now = Instant.now()
    val length = com.isaiahgraham.leanrrr.data.seconds(start, if (running) now else end)
    val valid = !start.isAfter(now) && (running || (end > start && !end.isAfter(now))) && length <= Fasting.LONGEST_FAST && length >= Fasting.SHORTEST

    fun save() {
        val saved = if (fast != null) store.editFast(fast.id, start, if (running) null else end) else store.addFast(start, end, Fasting.goal(store.data))
        if (saved) onDone() else store.refuse("That fast overlaps another one. Check the times.")
    }

    SettingsPage(if (fast == null) "Add a past fast" else if (running) "Change start" else "Change fast", onDone, actions = {
        TextButton(onClick = ::save, enabled = valid) { Text("Save", style = LeanrType.headline, color = if (valid) c.accent else c.tertiaryText) }
    }) {
        item {
            SettingsSection(footerText = if (valid) null else "A fast ends after it starts, can't be in the future and lasts up to a week.") {
                DateTimeRow("Started", start) { start = it }
                if (!running) DateTimeRow("Ended", end) { end = it }
                ValueRow("Length", if (length > 0) Fasting.text(length) else "–", divider = false)
            }
        }
        if (fast != null) item {
            SettingsSection {
                ButtonRow("Delete fast", divider = false, colour = if (c.dark) Color(0xFFFF453A) else Color(0xFFD70015)) { store.deleteFast(fast.id); onDone() }
            }
        }
    }
}

/** A date and a time, each tapped to change (DatePicker with date and time). Nothing after now. */
@Composable
private fun DateTimeRow(title: String, value: Instant, onChange: (Instant) -> Unit) {
    val c = Leanr.colours
    val zone = ZoneId.systemDefault()
    val local = value.atZone(zone)
    var pickingDay by remember { mutableStateOf(false) }
    var pickingTime by remember { mutableStateOf(false) }
    Column {
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 11.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(title, style = LeanrType.body, color = c.text, modifier = Modifier.weight(1f))
            Text(shortDay(value), style = LeanrType.body, color = c.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { pickingDay = true }.padding(6.dp))
            Text(Fasting.timeText(value), style = LeanrType.body, color = c.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { pickingTime = true }.padding(6.dp))
        }
        androidx.compose.material3.HorizontalDivider(Modifier.padding(start = 16.dp), color = c.separator, thickness = 0.5.dp)
    }
    if (pickingDay) DayPickerDialog(local.toLocalDate(), onPick = { day -> onChange(local.with(day).toInstant()) }, onDismiss = { pickingDay = false })
    if (pickingTime) TimePickerDialog(local.hour * 60 + local.minute, onPick = { minutes ->
        onChange(local.withHour(minutes / 60).withMinute(minutes % 60).withSecond(0).withNano(0).toInstant())
    }, onDismiss = { pickingTime = false })
}

@Composable
private fun TimePickerDialog(minutes: Int, onPick: (Int) -> Unit, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val state = androidx.compose.material3.rememberTimePickerState(minutes / 60, minutes % 60, android.text.format.DateFormat.is24HourFormat(context))
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton(onClick = { onDismiss(); onPick(state.hour * 60 + state.minute) }) { Text("Done") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
        text = { androidx.compose.material3.TimePicker(state) },
    )
}

/**
 * One notification when the running fast reaches its goal (FastingAlert in FastingView.swift), booked with AlarmManager the way
 * meal reminders are and posted by [ReminderReceiver], so like them it doesn't show while Leanrrr is open. Rebooked whenever the
 * running fast changes anywhere: Settings → Fasting, Undo, a restore or Delete all my data.
 */
object FastingAlert {
    const val ON_KEY = "fasting.alert"
    const val ID = "fasting.goal"
    const val CHANNEL = "fasting"
    /** The age category the iOS age check keeps (AgeCheck.categoryKey). */
    const val AGE_KEY = "age.category"
    private val ageCategories = setOf("under13", "from13to15", "from16to17", "adult")

    val isOn: Boolean get() = Prefs.bool(ON_KEY, true)
    /**
     * The tracker is for adults only, so no alert, and no tracker, once an age check says otherwise. Android has no age check
     * yet, so this stays true unless something saves an age category under the same key as iOS.
     */
    val adult: Boolean get() = Prefs.string(AGE_KEY)?.takeIf { it in ageCategories }?.let { it == "adult" } ?: true

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    /** Follows the running fast for the life of the app (ContentView's onChange on iOS). Called once from SettingsInstall. */
    fun install() {
        val store = AppServices.store
        scope.launch { snapshotFlow { Fasting.current(store.data) }.collect { refresh(AppServices.app, store.data) } }
    }

    private fun intent(context: Context, title: String? = null, body: String? = null): Intent =
        Intent(context, ReminderReceiver::class.java).setAction(ReminderReceiver.ACTION_FIRE).setData(Uri.parse("leanr-reminder://$ID")).also {
            if (title != null) it.putExtra("id", ID).putExtra("title", title).putExtra("body", body).putExtra("channel", CHANNEL)
        }

    fun refresh(context: Context, data: AppData) {
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        PendingIntent.getBroadcast(context, 0, intent(context), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE)?.let { alarms.cancel(it); it.cancel() }
        val fast = Fasting.current(data) ?: return
        val at = fast.goalTime
        if (!isOn || !adult || at.epochSecond - Instant.now().epochSecond <= 5 || !MealReminders.notificationsAllowed(context)) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "Fasting", NotificationManager.IMPORTANCE_DEFAULT)
            .apply { description = "When your fast reaches its goal." })
        val body = "You've fasted ${fast.goalHours.toInt()} hours, your ${Fasting.planName(fast.goalHours)} goal. End the fast in Leanrrr when you eat."
        val pending = PendingIntent.getBroadcast(context, 0, intent(context, "Fast complete", body),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        runCatching {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.toEpochMilli(), pending)
            } else {
                alarms.setWindow(AlarmManager.RTC_WAKEUP, at.toEpochMilli(), 10 * 60 * 1000L, pending)
            }
        }
    }
}
