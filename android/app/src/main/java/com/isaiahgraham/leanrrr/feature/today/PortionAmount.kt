package com.isaiahgraham.leanrrr.feature.today

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.isaiahgraham.leanrrr.data.LogEntry
import com.isaiahgraham.leanrrr.data.tenth
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.util.Locale
import kotlin.math.abs

// PortionAmountField from TodayView.swift: an amount typed in servings, or in grams or mL for a food with a serving weight.

/** The servings ↔ grams arithmetic behind [PortionAmountField], kept apart from Compose so tests can run it. */
object PortionAmount {
    /** What the field shows: servings, or the weight to a tenth when it's measured by weight and the food has one. */
    fun shown(servings: Double, weight: Pair<Double, String>?, byWeight: Boolean): Double =
        if (byWeight && weight != null) (servings * weight.first).tenth else servings

    /**
     * The servings a typed amount means, or null when it changes nothing: not a positive number, or the weight it already
     * shows (tapping into the field mustn't change the servings behind it).
     */
    fun servings(typed: Double, current: Double, weight: Pair<Double, String>?, byWeight: Boolean): Double? {
        if (!typed.isFinite() || typed <= 0) return null
        if (byWeight && weight != null) {
            if (abs((current * weight.first).tenth - typed) < 0.0001) return null
            return typed / weight.first
        }
        return typed
    }

    /**
     * Which amounts of a logged meal start in grams or mL, by portion ID: foods the way they were logged, and a recipe's
     * weighed ingredients in grams, as the recipe lists them. Only how they're shown: the log keeps servings.
     */
    fun startsByWeight(entry: LogEntry): Map<String, Boolean> {
        val weighed = mutableMapOf<String, Boolean>()
        for (item in entry.items) {
            if (item.setup?.byWeight == true && item.food.servingWeight != null) weighed[item.id] = true
            for (ingredient in item.ingredientPortions ?: emptyList()) if (ingredient.food.servingWeight != null) weighed[ingredient.id] = true
        }
        return weighed
    }

    /** "Grams" or "mL" for a serving weight's unit. */
    fun unitName(weight: Pair<Double, String>?): String = if (weight?.second == "mL") "mL" else "Grams"
}

private val upToTwo = DecimalFormat("0.##", DecimalFormatSymbols(Locale.US))
private val upToOne = DecimalFormat("0.#", DecimalFormatSymbols(Locale.US))

/**
 * An amount you can type in servings, or in grams or mL for a food with a serving weight, chosen from the menu on the left.
 * `servings` is always servings; switching only changes how it's shown, so the portion stays the same.
 */
@Composable
internal fun PortionAmountField(
    servings: Double, weight: Pair<Double, String>?, byWeight: Boolean, onByWeight: (Boolean) -> Unit,
    spokenTitle: String, divider: Boolean = true, onServings: (Double) -> Unit,
) {
    val c = Leanr.colours
    val weighed = byWeight && weight != null
    val unit = PortionAmount.unitName(weight)
    val current = if (weighed) unit else "Servings"
    var menu by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 11.dp), verticalAlignment = Alignment.CenterVertically) {
        if (weight != null) Box {
            Row(Modifier.clickable(onClickLabel = "Measure in") { menu = true }.semantics { contentDescription = "Measure in, $current" },
                verticalAlignment = Alignment.CenterVertically) {
                Text(current, style = LeanrType.body, color = c.accent)
                Spacer(Modifier.width(4.dp))
                Icon(Icons.Filled.UnfoldMore, null, tint = c.accent, modifier = Modifier.size(16.dp))
            }
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                listOf(false to "Servings", true to unit).forEach { (value, label) ->
                    DropdownMenuItem(text = { Text(label, fontWeight = if (value == weighed) FontWeight.Bold else FontWeight.Normal) },
                        onClick = { menu = false; onByWeight(value) })
                }
            }
        } else Text("Servings", style = LeanrType.body, color = c.text)
        Spacer(Modifier.weight(1f))
        // A fresh field for each unit, so switching shows the same portion in the other unit.
        key(weighed) {
            val start = PortionAmount.shown(servings, weight, byWeight)
            var text by remember { mutableStateOf(if (start == 0.0) "" else (if (weighed) upToOne else upToTwo).format(start)) }
            Box(Modifier.widthIn(min = 60.dp, max = 120.dp), contentAlignment = Alignment.CenterEnd) {
                if (text.isEmpty()) Text("0", style = LeanrType.body, color = c.tertiaryText)
                BasicTextField(
                    value = text,
                    onValueChange = { new ->
                        text = new
                        new.replace(",", ".").toDoubleOrNull()?.let { typed -> PortionAmount.servings(typed, servings, weight, byWeight)?.let(onServings) }
                    },
                    textStyle = LeanrType.body.copy(color = c.text, textAlign = TextAlign.End),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    singleLine = true, cursorBrush = SolidColor(c.accent),
                    modifier = Modifier.semantics { contentDescription = spokenTitle },
                )
            }
        }
    }
    if (divider) androidx.compose.material3.HorizontalDivider(Modifier.padding(start = 16.dp), color = c.separator, thickness = 0.5.dp)
}
