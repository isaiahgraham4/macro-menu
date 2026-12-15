package com.isaiahgraham.leanrrr.feature.settings

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Payments
import androidx.compose.runtime.Composable
import com.isaiahgraham.leanrrr.AppServices
import com.isaiahgraham.leanrrr.billing.Premium
import com.isaiahgraham.leanrrr.data.CalorieBank
import com.isaiahgraham.leanrrr.data.number
import com.isaiahgraham.leanrrr.data.setCalorieBank
import com.isaiahgraham.leanrrr.data.setCalorieBankLimit

/**
 * The calorie bank's own Settings section, under Smart extras (SettingsView.swift). Turning it on is part of Even Leanrrr;
 * someone whose Even Leanrrr has ended can still turn it off.
 */
@Composable
internal fun CalorieBankSection() {
    val store = AppServices.store
    val bank = store.data.calorieBank
    val on = bank != null
    val locked = !Premium.isUnlocked && !on
    SettingsSection(footerText = "Saves what you leave under your calorie target each day, up to 500 Cal a day, so you can add it to one day's target later in the week, like a Friday meal out. Going over takes from it, and it starts again every Monday. Days logged under 60% of your target don't count, since that's usually a meal that wasn't logged.") {
        SwitchRow("Calorie bank", on, { store.setCalorieBank(it) }, icon = Icons.Outlined.Payments, divider = bank != null || locked, enabled = !locked)
        if (bank != null) {
            MenuPickerRow("Weekly limit", CalorieBank.LIMITS, bank.limit, { "${it.number} Cal" }, { store.setCalorieBankLimit(it) }, divider = false)
        }
        if (locked) PremiumPromptRow("The calorie bank comes with Even Leanrrr.")
    }
}
