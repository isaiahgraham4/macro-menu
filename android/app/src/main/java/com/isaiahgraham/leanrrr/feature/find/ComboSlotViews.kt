package com.isaiahgraham.leanrrr.feature.find

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.isaiahgraham.leanrrr.data.ComboSlot
import com.isaiahgraham.leanrrr.data.Modifier as FoodModifier
import com.isaiahgraham.leanrrr.data.choiceName
import com.isaiahgraham.leanrrr.data.number
import com.isaiahgraham.leanrrr.ui.components.LeanrScreen
import com.isaiahgraham.leanrrr.ui.components.LeanrSection
import com.isaiahgraham.leanrrr.ui.components.SearchField
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import kotlin.math.abs

// A port of ios/MacroMenu/ComboSlotViews.swift.

/** "+120 Cal · +4 g protein", or "Same calories" for a swap that changes next to nothing. */
internal fun swapDifference(mod: FoodModifier?): String? {
    if (mod == null) return null
    val cal = (mod.kj / 4.184).rounded()
    fun signed(value: Double) = (if (value > 0) "+" else if (value < 0) "−" else "") + abs(value).number
    if (abs(mod.p) >= 1) return "${signed(cal)} Cal · ${signed(mod.p.rounded())} g protein"
    if (cal == 0.0) return "Same calories"
    return "${signed(cal)} Cal"
}

/** The swap chosen for a slot, if any. */
internal fun ComboSlot.picked(changes: Map<String, Double>): FoodModifier? = choices.firstOrNull { (changes[it.key] ?: 0.0) > 0 }

/** One swap per slot: picking one clears the others; null goes back to what comes in the meal. */
internal fun ComboSlot.choosing(mod: FoodModifier?, changes: Map<String, Double>): Map<String, Double> {
    val next = changes.toMutableMap()
    for (other in choices) next[other.key] = 0.0
    if (mod != null) next[mod.key] = 1.0
    return next
}

/** The food screen's rows for a meal: one per slot, showing what's in it now and opening the list of swaps. */
@Composable
internal fun ComboSlotRows(slots: List<ComboSlot>, changes: Map<String, Double>, onOpen: (ComboSlot) -> Unit) {
    val c = Leanr.colours
    slots.forEachIndexed { i, slot ->
        val picked = slot.picked(changes)
        Column {
            Row(Modifier.fillMaxWidth().clickable(onClickLabel = "Choose what comes in the meal") { onOpen(slot) }.padding(start = 16.dp, end = 8.dp, top = 10.dp, bottom = 10.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Text(slot.title, style = LeanrType.body, color = c.text)
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(picked?.choiceName ?: slot.included, style = LeanrType.body, color = if (picked == null) c.secondaryText else c.accent, textAlign = TextAlign.End)
                    swapDifference(picked)?.let { Text(it, style = LeanrType.caption, color = c.secondaryText, textAlign = TextAlign.End) }
                }
                Spacer(Modifier.width(4.dp))
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = c.tertiaryText)
            }
            if (i < slots.lastIndex) HorizontalDivider(Modifier.padding(start = 16.dp), color = c.separator, thickness = 0.5.dp)
        }
    }
}

/** Every choice for one slot: what comes in the meal first, then the swaps with how each changes it. */
@Composable
internal fun ComboSlotPicker(slot: ComboSlot, changes: Map<String, Double>, onChange: (Map<String, Double>) -> Unit, onBack: () -> Unit) {
    var query by remember { mutableStateOf("") }
    val picked = slot.picked(changes)
    val words = query.trim()
    val shown = if (words.isEmpty()) slot.choices else slot.choices.filter { it.choiceName.contains(words, ignoreCase = true) }
    fun choose(mod: FoodModifier?) { onChange(slot.choosing(mod, changes)); onBack() }
    BackHandler(onBack = onBack)

    LeanrScreen(slot.title, onBack = onBack, showSettings = false) {
        // A search field only for long lists, such as a drink list of twenty-odd choices.
        if (slot.choices.size > 10) item { SearchField(query, { query = it }, "Search", Modifier.padding(bottom = 16.dp)) }
        if (query.isEmpty()) item {
            LeanrSection("Comes with the meal") { SlotChoiceRow(slot.included, null, picked == null, divider = false) { choose(null) } }
        }
        item {
            LeanrSection("Swap for") {
                shown.forEachIndexed { i, mod ->
                    SlotChoiceRow(mod.choiceName, swapDifference(mod), picked?.key == mod.key, divider = i < shown.lastIndex) { choose(mod) }
                }
            }
        }
    }
}

@Composable
private fun SlotChoiceRow(name: String, detail: String?, chosen: Boolean, divider: Boolean, onClick: () -> Unit) {
    val c = Leanr.colours
    Column {
        Row(Modifier.fillMaxWidth().semantics { selected = chosen }.clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(name, style = LeanrType.body, color = c.text)
                if (detail != null) Text(detail, style = LeanrType.caption, color = c.secondaryText)
            }
            if (chosen) Icon(Icons.Filled.Check, null, tint = c.accent)
        }
        if (divider) HorizontalDivider(Modifier.padding(start = 16.dp), color = c.separator, thickness = 0.5.dp)
    }
}
