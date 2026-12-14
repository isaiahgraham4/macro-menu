package com.isaiahgraham.leanrrr.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.isaiahgraham.leanrrr.data.Nutrition
import com.isaiahgraham.leanrrr.data.ProteinScore
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType

// A port of ProteinScoreView.swift: the score under a food's or meal's macros, the small tag for rows, and how it works.

/**
 * The protein score under a food's or meal's macros: the number, a 10-step meter and a button to how it works. Nothing when there's too little energy to score.
 * With a [dayTarget] (a whole day's totals) it scores progress to that protein target instead of protein for the calories.
 */
@Composable
fun ProteinScoreView(total: Nutrition, modifier: Modifier = Modifier, dayTarget: Double? = null) {
    val score = (if (dayTarget == null) ProteinScore.score(total) else ProteinScore.dayScore(total.p, dayTarget)) ?: return
    val c = Leanr.colours
    val colour = c.protein
    var explaining by remember { mutableStateOf(false) }
    val text = ProteinScore.text(score)
    val label = ProteinScore.label(score)
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).clearAndSetSemantics { contentDescription = "Protein score $text out of 10, $label" },
                verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Protein score", style = LeanrType.caption, color = c.secondaryText)
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("$text/10", style = LeanrType.headline.copy(fontWeight = FontWeight.Bold), color = colour)
                    Text(label, style = LeanrType.subheadline, color = c.secondaryText)
                }
            }
            Spacer(Modifier.width(8.dp))
            ProteinScoreMeter(score, colour, Modifier.width(110.dp).height(8.dp))
            IconButton(onClick = { explaining = true }, modifier = Modifier.size(40.dp)) {
                Icon(Icons.Outlined.Info, "How the protein score works", tint = c.secondaryText)
            }
        }
        Text(dayTarget?.let(ProteinScore::dayNote) ?: ProteinScore.DISCLAIMER, style = LeanrType.caption2, color = c.secondaryText)
    }
    if (explaining) ProteinScoreInfoSheet(onDismiss = { explaining = false }, day = dayTarget != null)
}

/** Ten steps, filled up to the score. */
@Composable
fun ProteinScoreMeter(score: Double, colour: Color, modifier: Modifier = Modifier) {
    val empty = Leanr.colours.secondaryText.copy(alpha = 0.2f)
    Row(modifier.clip(CircleShape).semantics { }, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        repeat(10) { step ->
            val fill = (score - step).coerceIn(0.0, 1.0).toFloat()
            Box(Modifier.weight(1f).fillMaxHeight().background(empty)) {
                if (fill > 0f) Box(Modifier.fillMaxWidth(fill).fillMaxHeight().background(colour))
            }
        }
    }
}

/** "Protein 7.5/10", small, for food rows and match lists. Nothing when there's too little energy to score. */
@Composable
fun ProteinScoreTag(protein: Double, calories: Double, modifier: Modifier = Modifier) {
    val score = ProteinScore.score(protein, calories) ?: return
    val colour = Leanr.colours.protein
    val text = ProteinScore.text(score)
    Text("Protein $text/10", style = LeanrType.caption.copy(fontWeight = FontWeight.SemiBold), color = colour, maxLines = 1,
        modifier = modifier.clip(CircleShape).background(colour.copy(alpha = 0.12f)).padding(horizontal = 6.dp, vertical = 2.dp)
            .clearAndSetSemantics { contentDescription = "Protein score $text out of 10" })
}

/** How the protein score is worked out, and what it leaves out (ProteinScoreInfo). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProteinScoreInfoSheet(onDismiss: () -> Unit, day: Boolean = false) {
    val c = Leanr.colours
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = false), containerColor = c.paper) {
        Column(Modifier.fillMaxWidth().navigationBarsPadding().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
            Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Protein score", style = LeanrType.title, color = c.text, modifier = Modifier.weight(1f).padding(start = 4.dp))
                TextButton(onClick = onDismiss) { Text("Done", color = c.accent) }
            }
            // Opened from a day's breakdown, so the day's own rule comes first.
            if (day) LeanrSection("For the day") {
                InfoText("A day's score shows how much of your protein target you've had. Reaching your target scores 10, and half of it scores 5.")
                InfoText("Foods and meals are scored differently, on protein for their calories, as explained below.", divider = false)
            }
            LeanrSection("How it works") {
                InfoText("The protein score rates how much protein you get for the calories, out of 10.")
                InfoText("1 g of protein for every 10 Cal scores 10. A food with 100 Cal and 10 g of protein is a 10. Half that protein, 5 g for 100 Cal, is a 5.", divider = false)
            }
            LeanrSection("What it leaves out") {
                InfoText("A high score doesn't make a food healthy, and a low one doesn't make it bad. The score looks at protein and calories only.")
                InfoText("Fibre, sugar, salt, saturated fat, vitamins and minerals, and how processed a food is still matter for your health. Check the full nutrition too.", divider = false)
            }
            LeanrSection("Scores", footer = "Foods under 5 Cal, like water or black coffee, aren't scored. Scores stop at 10.") {
                val rows = listOf("8 to 10" to "Excellent", "6 to 8" to "Great", "4 to 6" to "Good", "2 to 4" to "Fair", "Under 2" to "Low")
                rows.forEachIndexed { i, (range, word) ->
                    LeanrRow(range, divider = i < rows.lastIndex, trailing = { Text(word, style = LeanrType.body, color = c.secondaryText) })
                }
            }
            ProteinScoreSources()
        }
    }
}

/** Where the score's bars come from, for the explainer and Sources (ProteinScoreSources). A whole section. */
@Composable
fun ProteinScoreSources() {
    val c = Leanr.colours
    val uri = LocalUriHandler.current
    LeanrSection("Where the numbers come from") {
        InfoText("Protein has about 4 Cal per gram, so a 10 means 40% of the calories come from protein.")
        InfoText("Under EU food law, a food can only be called high protein when at least 20% of its energy comes from protein. That's a 5 here. A source of protein needs 12%, a 3.")
        InfoText("Australian guidelines suggest getting 15 to 25% of a day's energy from protein, about a 3.8 to 6.3 on this scale.")
        InfoText("The 10 itself is Leanrrr's own rule of thumb, set at twice the EU's high protein mark.", secondary = true)
        ProteinScore.sources.forEachIndexed { i, source ->
            LeanrRow(source.title, divider = i < ProteinScore.sources.lastIndex, titleColour = c.accent,
                leading = { Icon(Icons.Outlined.Description, null, tint = c.accent, modifier = Modifier.widthIn(max = 24.dp)) },
                onClick = { uri.openUri(source.url) })
        }
    }
}

/** The short "Protein score" section for Sources: the rule in a sentence and the two links (SourcesView's section). */
@Composable
fun ProteinScoreSourcesSection() {
    val c = Leanr.colours
    val uri = LocalUriHandler.current
    LeanrSection("Protein score") {
        InfoText("1 g of protein for every 10 Cal scores 10. It looks at protein and calories only and isn't a health rating.")
        ProteinScore.sources.forEachIndexed { i, source ->
            LeanrRow(source.title, divider = i < ProteinScore.sources.lastIndex, titleColour = c.accent, onClick = { uri.openUri(source.url) })
        }
    }
}

@Composable
private fun ColumnScope.InfoText(text: String, divider: Boolean = true, secondary: Boolean = false) {
    val c = Leanr.colours
    Text(text, style = LeanrType.subheadline, color = if (secondary) c.secondaryText else c.text,
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 11.dp))
    if (divider) androidx.compose.material3.HorizontalDivider(Modifier.padding(start = 16.dp), color = c.separator, thickness = 0.5.dp)
}
