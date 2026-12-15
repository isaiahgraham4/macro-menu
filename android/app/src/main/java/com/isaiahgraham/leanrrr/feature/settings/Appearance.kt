package com.isaiahgraham.leanrrr.feature.settings

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Colorize
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.outlined.ColorLens
import androidx.compose.ui.platform.LocalContext
import com.isaiahgraham.leanrrr.AppServices
import com.isaiahgraham.leanrrr.billing.PartnerPacks
import com.isaiahgraham.leanrrr.ui.components.LeanrRow
import com.isaiahgraham.leanrrr.ui.theme.AppAppearance
import com.isaiahgraham.leanrrr.R
import com.isaiahgraham.leanrrr.billing.Premium
import com.isaiahgraham.leanrrr.data.Prefs
import com.isaiahgraham.leanrrr.data.rememberStringPref
import com.isaiahgraham.leanrrr.ui.theme.AppAccent
import com.isaiahgraham.leanrrr.ui.theme.AppIconTheme
import com.isaiahgraham.leanrrr.ui.theme.ColourPack
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import com.isaiahgraham.leanrrr.ui.theme.MacroColours
import com.isaiahgraham.leanrrr.ui.theme.PaperTint
import com.isaiahgraham.leanrrr.ui.theme.ThemeColour

/**
 * Launcher icons. Each theme is an activity-alias of MainActivity named `.MainActivity<Theme>` ("Default" for the standard
 * icon), so switching enables one alias and disables the rest (setAlternateIconName on iOS).
 */
object AppIcons {
    fun aliasName(theme: AppIconTheme): String = "MainActivity" + if (theme == AppIconTheme.STANDARD) "Default" else theme.raw.replaceFirstChar { it.uppercase() }

    fun preview(theme: AppIconTheme): Int = when (theme) {
        AppIconTheme.STANDARD -> R.drawable.icon_preview_default
        AppIconTheme.BERRY -> R.drawable.icon_preview_berry
        AppIconTheme.CREAM -> R.drawable.icon_preview_cream
        AppIconTheme.CRIMSON -> R.drawable.icon_preview_crimson
        AppIconTheme.FOREST -> R.drawable.icon_preview_forest
        AppIconTheme.LATTE -> R.drawable.icon_preview_latte
        AppIconTheme.MIDNIGHT -> R.drawable.icon_preview_midnight
        AppIconTheme.OCEAN -> R.drawable.icon_preview_ocean
        AppIconTheme.PLUM -> R.drawable.icon_preview_plum
        AppIconTheme.SAGE -> R.drawable.icon_preview_sage
        AppIconTheme.SLATE -> R.drawable.icon_preview_slate
        AppIconTheme.TERRACOTTA -> R.drawable.icon_preview_terracotta
        AppIconTheme.WARM -> R.drawable.icon_preview_warm
        AppIconTheme.SUNSHINE -> R.drawable.icon_preview_sunshine
        AppIconTheme.REVVED -> R.drawable.icon_preview_revved
        AppIconTheme.ANYTIME -> R.drawable.icon_preview_anytime
        AppIconTheme.SANCTUARY -> R.drawable.icon_preview_sanctuary
    }

    /** Switches the launcher icon. The new alias is enabled before the others are turned off, so the app never leaves the launcher. */
    fun select(context: Context, theme: AppIconTheme) {
        Prefs.set(AppIconTheme.STORAGE_KEY, theme.raw)
        val pm = context.packageManager
        fun component(t: AppIconTheme) = ComponentName(context.packageName, "${context.packageName}.${aliasName(t)}")
        val chosen = component(theme)
        val ok = runCatching {
            pm.setComponentEnabledSetting(chosen, PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
        }.isSuccess
        if (!ok) return
        AppIconTheme.entries.filter { it != theme }.forEach { other ->
            runCatching { pm.setComponentEnabledSetting(component(other), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP) }
        }
    }

    /** Puts the standard icon back when Even Leanrrr (or the icon's partner pack) has ended; the colours fall back by themselves. */
    fun resetIfLocked(context: Context) {
        val current = AppIconTheme.fromRaw(Prefs.string(AppIconTheme.STORAGE_KEY))
        // A partner icon needs only its pack; the rest need Even Leanrrr.
        if (current != AppIconTheme.STANDARD && !Premium.allows(current.partnerPack)) select(context, AppIconTheme.STANDARD)
    }
}

/** A short note when a custom colour is shown a shade darker or lighter than picked, so text stays readable. */
internal fun lightWarning(raw: String): String? =
    if (ThemeColour.isAdjusted(raw)) "Leanrrr shows it a shade darker or lighter where needed so text stays easy to read." else null

/** One accent swatch: a filled circle with a tick when chosen and a lock when locked, ringed when chosen. */
@Composable
internal fun AccentSwatch(colour: Color, chosen: Boolean, locked: Boolean, label: String, onClick: () -> Unit) {
    Box(
        Modifier.size(46.dp).semantics { contentDescription = label; selected = chosen }.clip(CircleShape).clickable(onClick = onClick)
            .border(2.dp, if (chosen) colour else Color.Transparent, CircleShape).padding(5.dp).clip(CircleShape).background(colour),
        contentAlignment = Alignment.Center,
    ) {
        if (chosen) Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(20.dp))
        else if (locked) Icon(Icons.Filled.Lock, null, tint = Color.White, modifier = Modifier.size(13.dp))
    }
}

/** A grid of swatches, six to a row like the iOS LazyVGrid. */
@Composable
internal fun SwatchGrid(columns: Int = 6, count: Int, cell: @Composable (Int) -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        (0 until count).chunked(columns).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                row.forEach { i -> Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { cell(i) } }
                repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/**
 * A background tint as a tiny screen: the light shade with the app's dot grid and two cards, and the dark shade as a band on
 * the right with its own cards. `compact` draws only the two shades, for the colour pack rows.
 */
@Composable
internal fun PaperSwatch(tint: PaperTint, modifier: Modifier, compact: Boolean = false) {
    val c = Leanr.colours
    val radius = if (compact) 3.dp else 10.dp
    Canvas(modifier.clip(RoundedCornerShape(radius)).border(0.5.dp, c.separator, RoundedCornerShape(radius))) {
        val split = Math.round(size.width * if (compact) 0.62f else 0.64f).toFloat()
        drawRect(tint.color(false), size = Size(split, size.height))
        drawRect(tint.color(true), topLeft = Offset(split, 0f), size = Size(size.width - split, size.height))
        if (compact) return@Canvas
        val step = 6.dp.toPx(); val dot = 0.55.dp.toPx()
        fun dots(x0: Float, x1: Float, ink: Color) {
            var x = x0 + step / 2
            while (x < x1) { var y = step / 2; while (y < size.height) { drawCircle(ink, dot, Offset(x, y)); y += step }; x += step }
        }
        dots(0f, split, Color(0.40f, 0.31f, 0.20f, 0.22f))
        dots(split, size.width, Color.White.copy(alpha = 0.14f))
        fun cards(x0: Float, width: Float, card: Color, line: Color, second: Boolean) {
            val inset = (if (width > 40.dp.toPx()) 7.dp else 5.dp).toPx()
            val w = width - inset * 2
            val top = Math.round(size.height * 0.16f).toFloat(); val h = Math.round(size.height * 0.3f).toFloat()
            drawRoundRect(card, Offset(x0 + inset, top), Size(w, h), CornerRadius(3.5.dp.toPx()))
            drawRoundRect(line, Offset(x0 + inset + 4.dp.toPx(), top + h / 2 - 1.25.dp.toPx()), Size(w * 0.5f, 2.5.dp.toPx()), CornerRadius(1.25.dp.toPx()))
            if (second) drawRoundRect(card, Offset(x0 + inset, top + h + 4.dp.toPx()), Size(Math.round(w * 0.62f).toFloat(), Math.round(size.height * 0.18f).toFloat()),
                CornerRadius(3.dp.toPx()))
        }
        cards(0f, split, Color.White, Color.Black.copy(alpha = 0.12f), true)
        cards(split, size.width - split, Color(0xFF1C1C1E), Color.White.copy(alpha = 0.16f), false)
    }
}

/** A tile with a corner lock badge and a ring when chosen: used for backgrounds and app icons. */
@Composable
internal fun ChoiceTile(name: String, chosen: Boolean, locked: Boolean, width: Dp, height: Dp, radius: Dp, label: String, onClick: () -> Unit,
                        content: @Composable (Modifier) -> Unit) {
    val c = Leanr.colours
    Column(Modifier.semantics { contentDescription = label; selected = chosen }.clickable(onClick = onClick).padding(4.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.size(width, height).border(3.dp, if (chosen) c.accent else Color.Transparent, RoundedCornerShape(radius + 2.dp)).padding(3.dp)) {
            content(Modifier.size(width - 6.dp, height - 6.dp))
            if (locked) Box(Modifier.align(Alignment.BottomEnd).padding(4.dp).size(22.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.6f)),
                contentAlignment = Alignment.Center) { Icon(Icons.Filled.Lock, null, tint = Color.White, modifier = Modifier.size(11.dp)) }
        }
        Text(name, style = LeanrType.caption.copy(fontWeight = FontWeight.Medium), color = c.text)
    }
}

/** One pack in Settings: its icon, name, a line about it, and swatches for the app colour, the three macros and the background. */
@Composable
internal fun ColourPackRow(pack: ColourPack, selected: Boolean, locked: Boolean, divider: Boolean, note: String? = null,
                           lockReason: String = "needs Even Leanrrr", onClick: () -> Unit) {
    val c = Leanr.colours
    Column {
        Row(Modifier.fillMaxWidth().semantics { contentDescription = if (locked) "${pack.name} colour pack, $lockReason" else "${pack.name} colour pack"; this.selected = selected }
            .clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Image(painterResource(AppIcons.preview(pack.icon)), null, contentScale = ContentScale.Crop,
                modifier = Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)).border(0.5.dp, c.separator, RoundedCornerShape(10.dp)))
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(pack.name, style = LeanrType.body.copy(fontWeight = FontWeight.Medium), color = c.text)
                Text(pack.detail, style = LeanrType.caption, color = c.secondaryText, maxLines = 2)
                // A line under the detail, such as how to get a partner pack.
                if (note != null) Text(note, style = LeanrType.caption.copy(fontWeight = FontWeight.Medium), color = c.accent)
                Row(Modifier.padding(top = 3.dp), horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                    // The app colour is a short bar, the macros are dots, so the two kinds read apart.
                    Box(Modifier.size(22.dp, 10.dp).clip(CircleShape).background(pack.accent.color(c.dark)))
                    listOf(pack.protein, pack.carbs, pack.fat).forEach { Box(Modifier.size(10.dp).clip(CircleShape).background(it.color(c.dark))) }
                    Spacer(Modifier.width(3.dp))
                    PaperSwatch(pack.paper, Modifier.size(18.dp, 12.dp), compact = true)
                }
            }
            Spacer(Modifier.width(8.dp))
            if (selected) Icon(Icons.Filled.Check, null, tint = c.accent)
            else if (locked) Icon(Icons.Filled.Lock, null, tint = c.secondaryText, modifier = Modifier.size(14.dp))
        }
        if (divider) androidx.compose.material3.HorizontalDivider(Modifier.padding(start = 72.dp), color = c.separator, thickness = 0.5.dp)
    }
}

/**
 * Any colour, stored as "#RRGGBB" next to the preset swatches (the system ColorPicker on iOS; hue, saturation and brightness
 * sliders and a hex field here). Locked rows open Even Leanrrr when `onLocked` is given; otherwise they sit greyed out.
 */
@Composable
internal fun CustomColourRow(title: String, raw: String, onChange: (String) -> Unit, fallback: AppAccent, onLocked: (() -> Unit)?, divider: Boolean = false) {
    val c = Leanr.colours
    val isCustom = ThemeColour.isCustom(raw)
    var picking by remember { mutableStateOf(false) }
    if (!Premium.isUnlocked) {
        if (onLocked != null) LinkRow(title, Icons.Filled.Lock, divider = divider, chevron = false, onClick = onLocked)
        else LinkRow(title, Icons.Filled.Colorize, divider = divider, chevron = false, titleColour = c.tertiaryText, onClick = {})
        return
    }
    LinkRow(title, if (isCustom) Icons.Filled.CheckCircle else Icons.Filled.Colorize, divider = divider, chevron = false,
        subtitle = if (isCustom) (if (ThemeColour.isAdjusted(raw)) "$raw · adjusted to stay readable" else raw) else null,
        onClick = { picking = true })
    if (picking) {
        // The picked value itself, not the readable shade, so nudging it starts from what was chosen.
        val start = ThemeColour.rgb(raw)?.color() ?: fallback.color(false)
        ColourPickerDialog(title, start, onDismiss = { picking = false }, onPick = { onChange(ThemeColour.hex(it)); picking = false })
    }
}

@Composable
private fun ColourPickerDialog(title: String, start: Color, onDismiss: () -> Unit, onPick: (Color) -> Unit) {
    val c = Leanr.colours
    val hsv = remember { FloatArray(3).also { android.graphics.Color.colorToHSV(android.graphics.Color.rgb((start.red * 255).toInt(), (start.green * 255).toInt(), (start.blue * 255).toInt()), it) } }
    var hue by remember { mutableFloatStateOf(hsv[0]) }
    var saturation by remember { mutableFloatStateOf(hsv[1]) }
    var brightness by remember { mutableFloatStateOf(hsv[2]) }
    val colour = Color(android.graphics.Color.HSVToColor(floatArrayOf(hue, saturation, brightness)))
    var hexText by remember(colour) { mutableStateOf(ThemeColour.hex(colour)) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title, style = LeanrType.headline) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(Modifier.fillMaxWidth().height(56.dp).clip(RoundedCornerShape(12.dp)).background(colour))
                Text("Hue", style = LeanrType.caption, color = c.secondaryText)
                Slider(hue, { hue = it }, valueRange = 0f..360f, colors = SliderDefaults.colors(thumbColor = colour, activeTrackColor = colour))
                Text("Saturation", style = LeanrType.caption, color = c.secondaryText)
                Slider(saturation, { saturation = it }, colors = SliderDefaults.colors(thumbColor = colour, activeTrackColor = colour))
                Text("Brightness", style = LeanrType.caption, color = c.secondaryText)
                Slider(brightness, { brightness = it }, colors = SliderDefaults.colors(thumbColor = colour, activeTrackColor = colour))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Hex", style = LeanrType.body, color = c.text, modifier = Modifier.weight(1f))
                    BasicTextField(hexText, { text ->
                        hexText = text.uppercase()
                        ThemeColour.rgb(hexText)?.let { rgb ->
                            val out = FloatArray(3)
                            android.graphics.Color.colorToHSV(android.graphics.Color.rgb((rgb.r * 255).toInt(), (rgb.g * 255).toInt(), (rgb.b * 255).toInt()), out)
                            hue = out[0]; saturation = out[1]; brightness = out[2]
                        }
                    }, singleLine = true, textStyle = LeanrType.body.copy(color = c.text, fontFamily = FontFamily.Monospace), cursorBrush = SolidColor(c.accent),
                        modifier = Modifier.width(96.dp))
                }
            }
        },
        confirmButton = { TextButton(onClick = { onPick(colour) }) { Text("Use colour") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

/** The protein, carbs and fat colours, as sections of the Appearance page (MacroColourSections in SettingsView.swift). */
internal fun LazyListScope.macroColourSections() {
    item(key = "macroColours") {
        var protein by rememberStringPref(MacroColours.PROTEIN_KEY, "blue")
        var carbs by rememberStringPref(MacroColours.CARBS_KEY, "orange")
        var fat by rememberStringPref(MacroColours.FAT_KEY, "red")
        val unlocked = Premium.isUnlocked
        Column {
            if (!unlocked) SettingsSection { PremiumPromptRow("Separate macro colours come with Even Leanrrr.") }
            MacroSwatches("Protein", "p", protein, { protein = it }, unlocked)
            MacroSwatches("Carbs", "c", carbs, { carbs = it }, unlocked)
            MacroSwatches("Fat", "f", fat, { fat = it }, unlocked)
            SettingsSection(footerText = "Choose separate colours for your macros in Leanrrr and its widgets.") {
                ButtonRow("Reset to default colours", divider = false, enabled = unlocked) { protein = "blue"; carbs = "orange"; fat = "red" }
            }
        }
    }
}

/** Sets the app icon, app colour, macro colours and background to a pack's. The icon only changes when it differs. */
internal fun applyColourPack(context: Context, pack: ColourPack) {
    Prefs.set(AppAccent.STORAGE_KEY, pack.accent.raw)
    Prefs.set(MacroColours.PROTEIN_KEY, pack.protein.raw)
    Prefs.set(MacroColours.CARBS_KEY, pack.carbs.raw)
    Prefs.set(MacroColours.FAT_KEY, pack.fat.raw)
    Prefs.set(PaperTint.STORAGE_KEY, pack.paper.raw)
    if (AppIconTheme.fromRaw(Prefs.string(AppIconTheme.STORAGE_KEY)) != pack.icon) AppIcons.select(context, pack.icon)
    else Prefs.set(AppIconTheme.STORAGE_KEY, pack.icon.raw)
    AppServices.store.refreshWidgets()
}

/** The pack the current colours match, if any. A background never chosen doesn't count against a pack. */
@Composable
internal fun rememberCurrentPack(): ColourPack? {
    val accentRaw by rememberStringPref(AppAccent.STORAGE_KEY, AppAccent.standard.raw)
    val iconRaw by rememberStringPref(AppIconTheme.STORAGE_KEY, AppIconTheme.STANDARD.raw)
    val proteinRaw by rememberStringPref(MacroColours.PROTEIN_KEY, "blue")
    val carbsRaw by rememberStringPref(MacroColours.CARBS_KEY, "orange")
    val fatRaw by rememberStringPref(MacroColours.FAT_KEY, "red")
    val paperRaw by rememberStringPref(PaperTint.STORAGE_KEY, PaperTint.CREAM.raw)
    return ColourPack.matching(accentRaw, proteinRaw, carbsRaw, fatRaw, iconRaw, if (Prefs.string(PaperTint.STORAGE_KEY) != null) paperRaw else null)
}

/** A locked swatch or pack: a partner pack's own screen, Even Leanrrr for everything else. */
@Composable
private fun rememberOpenLocked(openPremium: () -> Unit): Pair<(String?) -> Unit, @Composable () -> Unit> {
    val context = LocalContext.current
    var partnerSheet by remember { mutableStateOf<PartnerPacks.Partner?>(null) }
    val open: (String?) -> Unit = { pack -> PartnerPacks.partner(pack)?.let { partnerSheet = it } ?: openPremium() }
    val sheet: @Composable () -> Unit = {
        partnerSheet?.let { partner ->
            PartnerPackSheet(partner, onDismiss = { partnerSheet = null }, onUnlocked = {
                ColourPack.all.firstOrNull { it.id == partner.pack }?.let { applyColourPack(context, it) }
            })
        }
    }
    return open to sheet
}

/**
 * Every way to change how Leanrrr looks, on one page (appearancePage in SettingsView.swift): theme, a row that opens the colour
 * packs, app colour, background, app icon and the macro colours.
 */
@Composable
internal fun AppearanceScreen(onBack: () -> Unit, openPacks: () -> Unit, openPremium: () -> Unit) {
    val store = AppServices.store
    val c = Leanr.colours
    val context = LocalContext.current
    val unlocked = Premium.isUnlocked
    var appearance by rememberStringPref(AppAppearance.STORAGE_KEY, AppAppearance.SYSTEM.raw)
    var accentRaw by rememberStringPref(AppAccent.STORAGE_KEY, AppAccent.standard.raw)
    val iconRaw by rememberStringPref(AppIconTheme.STORAGE_KEY, AppIconTheme.STANDARD.raw)
    var paperRaw by rememberStringPref(PaperTint.STORAGE_KEY, PaperTint.CREAM.raw)
    val current = AppAccent.resolved(accentRaw)
    val isCustomAccent = unlocked && ThemeColour.isCustom(accentRaw)
    val currentIcon = AppIconTheme.fromRaw(iconRaw)
    val currentPaper = PaperTint.resolved(paperRaw)
    val currentPack = rememberCurrentPack()
    val (openLocked, partnerSheet) = rememberOpenLocked(openPremium)

    SettingsPage("Appearance", onBack) {
        item {
            SettingsSection {
                MenuPickerRow("Theme", AppAppearance.entries, AppAppearance.fromRaw(appearance), { it.title }, { appearance = it.raw })
                NoteRow("System follows your device’s appearance and changes automatically with it.")
            }
        }
        item {
            SettingsSection(footerText = "Sets the app icon, app colour, macro colours and background together.") {
                // A partner pack owned without Even Leanrrr is usable, so it shows by name rather than a lock.
                val name = currentPack?.takeIf { !it.isLocked }?.name ?: if (unlocked) "Your own mix" else null
                LeanrRow("Colour packs", divider = false,
                    leading = { Icon(Icons.Outlined.ColorLens, null, tint = c.accent, modifier = Modifier.size(24.dp)) },
                    trailing = {
                        if (name != null) Text(name, style = LeanrType.subheadline, color = c.secondaryText)
                        else Icon(Icons.Filled.Lock, "Locked", tint = c.secondaryText, modifier = Modifier.size(13.dp))
                        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = c.tertiaryText)
                    }, onClick = openPacks)
            }
        }
        item {
            SettingsSection("App colour", footer = {
                if (unlocked) Text("${if (isCustomAccent) "Custom" else current.title} · Changes buttons, tabs, links and progress bars." + (lightWarning(accentRaw)?.let { " $it" } ?: ""),
                    style = LeanrType.footnote, color = c.secondaryText, modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 6.dp))
                else LockedFooter("More colours come with Even Leanrrr.")
            }) {
                val accents = AppAccent.entries.filter { Premium.shows(it.partnerPack) }
                SwatchGrid(count = accents.size) { i ->
                    val accent = accents[i]
                    val locked = accent != AppAccent.standard && !Premium.allows(accent.partnerPack)
                    // A locked colour opens Even Leanrrr (or its partner pack) instead of doing nothing.
                    AccentSwatch(accent.color(c.dark), chosen = !isCustomAccent && accent == current, locked = locked,
                        label = if (locked) "${accent.title}, ${lockReason(accent.partnerPack)}" else accent.title) {
                        if (locked) openLocked(accent.partnerPack) else { accentRaw = accent.raw; store.refreshWidgets() }
                    }
                }
                CustomColourRow("Custom colour", accentRaw, { accentRaw = it; store.refreshWidgets() }, AppAccent.standard, onLocked = openPremium)
            }
        }
        item {
            SettingsSection("Background", footer = {
                if (unlocked) Text("${currentPaper.title} · A faint tint behind every screen, in light and dark mode.", style = LeanrType.footnote,
                    color = c.secondaryText, modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 6.dp))
                else LockedFooter("Tinted backgrounds come with Even Leanrrr.")
            }) {
                val tints = PaperTint.entries.filter { Premium.shows(it.partnerPack) }
                SwatchGrid(columns = 3, count = tints.size) { i ->
                    val tint = tints[i]
                    val locked = tint != PaperTint.CREAM && !Premium.allows(tint.partnerPack)
                    ChoiceTile(tint.title, tint == currentPaper, locked, 80.dp, 58.dp, 10.dp,
                        if (locked) "${tint.title} background, ${lockReason(tint.partnerPack)}" else "${tint.title} background",
                        onClick = { if (locked) openLocked(tint.partnerPack) else paperRaw = tint.raw }) { m -> PaperSwatch(tint, m) }
                }
            }
        }
        item {
            SettingsSection("App icon", footerText = if (unlocked) currentIcon.title else "${currentIcon.title} · More icon packs come with Even Leanrrr.") {
                val icons = AppIconTheme.entries.filter { Premium.shows(it.partnerPack) }
                SwatchGrid(columns = 3, count = icons.size) { i ->
                    val icon = icons[i]
                    val locked = icon != AppIconTheme.STANDARD && !Premium.allows(icon.partnerPack)
                    ChoiceTile(icon.title, icon == currentIcon, locked, 72.dp, 72.dp, 15.dp,
                        if (locked) "${icon.title} app icon, ${lockReason(icon.partnerPack)}" else "${icon.title} app icon",
                        onClick = { if (locked) openLocked(icon.partnerPack) else AppIcons.select(context, icon) }) { m ->
                        Image(painterResource(AppIcons.preview(icon)), null, contentScale = ContentScale.Crop, modifier = m.clip(RoundedCornerShape(15.dp)))
                    }
                }
            }
        }
        macroColourSections()
    }
    partnerSheet()
}

/** Every colour pack, opened from its row on the Appearance page so the list doesn't fill the page. */
@Composable
internal fun ColourPacksScreen(onBack: () -> Unit, openPremium: () -> Unit) {
    val c = Leanr.colours
    val context = LocalContext.current
    val unlocked = Premium.isUnlocked
    val currentPack = rememberCurrentPack()
    val (openLocked, partnerSheet) = rememberOpenLocked(openPremium)
    SettingsPage("Colour packs", onBack) {
        item {
            SettingsSection(footer = {
                if (unlocked) Text("${currentPack?.name ?: "Your own mix"} · Sets the app icon, app colour, macro colours and background together. You can still change any of them in Settings.",
                    style = LeanrType.footnote, color = c.secondaryText, modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 6.dp))
                else LockedFooter("Colour packs come with Even Leanrrr.")
            }) {
                // Partner packs stay out of sight until their code is redeemed (or the pack is bought): Redeem a code, at the bottom of Settings, is the way in.
                val packs = ColourPack.all.filter { it.isShown }
                packs.forEachIndexed { i, pack ->
                    val locked = pack.isLocked
                    // A pack still saved from before (a partner pack, or Even Leanrrr that has ended) isn't what's drawn, so no tick.
                    val chosen = !locked && pack == currentPack
                    ColourPackRow(pack, selected = chosen, locked = locked, divider = i < packs.lastIndex,
                        note = if (locked) pack.partner?.let { "Free with ${it.aCode}" } else null, lockReason = lockReason(pack.partner?.pack)) {
                        if (locked) openLocked(pack.partner?.pack) else applyColourPack(context, pack)
                    }
                }
            }
        }
    }
    partnerSheet()
}

/** Real colour swatches, like App colour. */
@Composable
private fun MacroSwatches(title: String, key: String, selection: String, onSelect: (String) -> Unit, enabled: Boolean) {
    val c = Leanr.colours
    val current = MacroColours.colour(key, mapOf(key to selection), c.dark)
    val name = AppAccent.fromRaw(selection)?.title ?: if (ThemeColour.isCustom(selection)) "Custom" else ""
    val fallback = when (key) { "p" -> AppAccent.BLUE; "c" -> AppAccent.ORANGE; else -> AppAccent.RED }
    SettingsSection(headerContent = {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title.uppercase(), style = LeanrType.footnote, color = c.secondaryText, modifier = Modifier.weight(1f))
            Box(Modifier.size(10.dp).clip(CircleShape).background(current))
            Spacer(Modifier.width(6.dp))
            Text(name, style = LeanrType.footnote, color = c.secondaryText)
        }
    }) {
        // Partner pack colours only show once the pack is owned.
        val colours = AppAccent.entries.filter { colour -> colour.partnerPack?.let { Premium.owns(it) } ?: true }
        SwatchGrid(count = colours.size) { i ->
            val colour = colours[i]
            AccentSwatch(colour.color(c.dark), chosen = colour.raw == selection, locked = false, label = "$title, ${colour.title}") { if (enabled) onSelect(colour.raw) }
        }
        CustomColourRow("Custom ${title.lowercase()} colour", selection, onSelect, fallback, onLocked = null)
    }
}
