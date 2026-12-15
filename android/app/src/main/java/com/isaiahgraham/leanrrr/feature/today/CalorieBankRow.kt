package com.isaiahgraham.leanrrr.feature.today

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.outlined.Payments
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.isaiahgraham.leanrrr.AppServices
import com.isaiahgraham.leanrrr.billing.Premium
import com.isaiahgraham.leanrrr.data.CalorieBank
import com.isaiahgraham.leanrrr.data.dayKey
import com.isaiahgraham.leanrrr.data.number
import com.isaiahgraham.leanrrr.data.openCalorieBank
import com.isaiahgraham.leanrrr.data.parseDayKey
import com.isaiahgraham.leanrrr.data.rememberStringPref
import com.isaiahgraham.leanrrr.ui.components.LeanrSection
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale

// The calorie bank row under Today's ring (bankRow in TodayView.swift). The rules are in data/CalorieBank.kt.

/** Preferences key for the day the row was closed on; it's back the next day (`@AppStorage("calorieBank.hiddenDay")`). */
const val CALORIE_BANK_HIDDEN_KEY = "calorieBank.hiddenDay"

/**
 * The calorie bank under the ring: what's saved this week, and a button to add it to today's target or take it off again.
 * A day that saved a lot is named, since a big saving is often a meal that wasn't logged. The X hides it until tomorrow.
 * Shown only on today, with the bank on and a calorie target set.
 */
@Composable
internal fun CalorieBankRow(date: LocalDate, onCheckDay: (LocalDate) -> Unit, onPremium: () -> Unit) {
    val store = AppServices.store
    val c = Leanr.colours
    var hiddenDay by rememberStringPref(CALORIE_BANK_HIDDEN_KEY, "")
    val key = dayKey(date)
    if (!CalorieBank.isOn(store.data) || hiddenDay == key || store.goals.values["cal"] == null) return
    val open = CalorieBank.isOpen(store.data, key)
    val extra = CalorieBank.extra(store.data, store.goals, date)
    val balance = CalorieBank.balance(store.data, store.goals, date)
    val check = if (open) null else CalorieBank.dayToCheck(store.data, store.goals, date)

    LeanrSection {
        Row(Modifier.fillMaxWidth().padding(start = 16.dp, top = 12.dp, bottom = 12.dp, end = 4.dp), verticalAlignment = Alignment.Top) {
            Icon(Icons.Outlined.Payments, null, tint = c.accent, modifier = Modifier.padding(top = 2.dp).size(22.dp))
            Column(Modifier.weight(1f).padding(start = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        val (title, subtitle) = when {
                            open -> "${extra.whole.number} Cal from your bank" to "Added to today's target"
                            balance > 0 -> "${balance.whole.number} Cal banked this week" to "Save it for a bigger meal out, or use it today"
                            else -> "Calorie bank" to "Finish a day under your target to start saving"
                        }
                        Text(title, style = LeanrType.subheadline.copy(fontWeight = FontWeight.Medium), color = c.text)
                        Text(subtitle, style = LeanrType.caption, color = c.secondaryText)
                    }
                    if (open) {
                        OutlinedButton(onClick = { store.openCalorieBank(false, date) }, shape = RoundedCornerShape(10.dp),
                            modifier = Modifier.padding(start = 8.dp)) {
                            Text("Put back", style = LeanrType.subheadline.copy(fontWeight = FontWeight.Medium), color = c.accent)
                        }
                    } else if (balance > 0) {
                        Button(onClick = {
                            if (Premium.isUnlocked) {
                                if (store.openCalorieBank(true, date)) store.notice = "Added ${balance.whole.number} Cal to today"
                            } else onPremium()
                        }, shape = RoundedCornerShape(10.dp), modifier = Modifier.padding(start = 8.dp),
                            colors = ButtonDefaults.buttonColors(containerColor = c.accent, contentColor = if (c.dark) Color.Black else Color.White)) {
                            Text("Use today", style = LeanrType.subheadline.copy(fontWeight = FontWeight.Medium))
                        }
                    }
                }
                if (check != null) parseDayKey(check.day)?.let { day ->
                    val weekday = day.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.forLanguageTag("en-AU"))
                    Row(Modifier.clickable(onClickLabel = "Check $weekday") { onCheckDay(day) }.padding(vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Text("${check.saved.whole.number} Cal of it is from $weekday. Missed a meal? Check $weekday",
                            style = LeanrType.caption.copy(fontWeight = FontWeight.Medium), color = c.accent, modifier = Modifier.weight(1f, fill = false))
                        Icon(Icons.Filled.ChevronRight, null, tint = c.accent, modifier = Modifier.size(14.dp))
                    }
                }
            }
            IconButton(onClick = {
                hiddenDay = key
                store.notice = "Calorie bank hidden until tomorrow"
            }) { Icon(Icons.Filled.Close, "Hide the calorie bank until tomorrow", tint = c.secondaryText, modifier = Modifier.size(18.dp)) }
        }
    }
}
