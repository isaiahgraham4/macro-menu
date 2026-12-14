package com.isaiahgraham.leanrrr.feature.settings

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ColorLens
import androidx.compose.material.icons.outlined.ConfirmationNumber
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.isaiahgraham.leanrrr.billing.PartnerPacks
import com.isaiahgraham.leanrrr.billing.Premium
import com.isaiahgraham.leanrrr.billing.Purchases
import com.isaiahgraham.leanrrr.ui.components.LeanrScreen
import com.isaiahgraham.leanrrr.ui.theme.ColourPack
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType

/**
 * A partner colour pack that isn't unlocked yet (PartnerPackView.swift): the gym's code gets it free, or it can be bought on
 * its own. No Even Leanrrr needed. Both go through Google Play (a promo code for the pack, or the pack's own one-time
 * product), so nothing here is an unlock code of Leanrrr's own. Closes itself, and calls `onUnlocked`, once the pack is owned.
 */
@Composable
internal fun PartnerPackSheet(partner: PartnerPacks.Partner, onDismiss: () -> Unit, onUnlocked: () -> Unit = {}) {
    FullScreenSheet(onDismiss) { PartnerPackScreen(partner, onDismiss, onUnlocked) }
}

@Composable
private fun PartnerPackScreen(partner: PartnerPacks.Partner, onDismiss: () -> Unit, onUnlocked: () -> Unit) {
    val c = Leanr.colours
    val context = LocalContext.current
    val activity = LocalActivity.current
    val pack = ColourPack.all.firstOrNull { it.id == partner.pack }
    val owned = Premium.owns(partner.pack)
    LaunchedEffect(Unit) { Purchases.problem = null; Purchases.loadProducts() }
    LaunchedEffect(owned) { if (owned) { onUnlocked(); onDismiss() } }

    LeanrScreen(pack?.name ?: partner.gym, showSettings = false,
        actions = { TextButton(onClick = onDismiss) { Text("Done", style = LeanrType.headline, color = c.accent) } }) {
        if (pack != null) item {
            SettingsSection(footerText = "Made with ${partner.gym}. Members get it free with the code from their gym. You don't need Even Leanrrr to use it.") {
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp)
                    .clearAndSetSemantics { contentDescription = "${pack.name} colour pack. ${pack.detail}" },
                    verticalAlignment = Alignment.CenterVertically) {
                    Image(painterResource(AppIcons.preview(pack.icon)), null, contentScale = ContentScale.Crop,
                        modifier = Modifier.size(64.dp).clip(RoundedCornerShape(14.dp)))
                    Spacer(Modifier.width(14.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text("${pack.name} colour pack", style = LeanrType.headline, color = c.text)
                        Text(pack.detail, style = LeanrType.subheadline, color = c.secondaryText)
                    }
                }
            }
        }
        item {
            // Play promo codes are entered in Google Play; Apple's offer code sheet does this on iOS. Play doesn't tell the app
            // which offer a subscription used, so only the pack's own code unlocks it here (on iOS the gym's Lifetime code does too).
            SettingsSection(footerText = "Scan the QR code at your gym, or enter its code in Google Play. Leanrrr unlocks the pack when you come back.") {
                LinkRow("Redeem ${partner.aCode}", Icons.Outlined.ConfirmationNumber, divider = false, chevron = false) { Purchases.redeemCode(context) }
            }
        }
        item {
            val details = Purchases.products[partner.productID]
            val price = details?.oneTimePurchaseOfferDetailsList?.firstOrNull()?.formattedPrice ?: details?.oneTimePurchaseOfferDetails?.formattedPrice
            SettingsSection(footerText = Purchases.problem?.takeIf { details == null } ?: "Not a member? You can buy the pack on its own.") {
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Outlined.ColorLens, null, tint = c.accent, modifier = Modifier.size(28.dp))
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(details?.name?.takeIf { it.isNotBlank() } ?: "${pack?.name ?: partner.gym} colour pack", style = LeanrType.headline, color = c.text)
                        pack?.let { Text(it.detail, style = LeanrType.caption, color = c.secondaryText, maxLines = 2) }
                    }
                    Spacer(Modifier.width(8.dp))
                    when {
                        details != null -> Button(onClick = { if (activity != null) Purchases.buy(activity, partner.productID) }, enabled = activity != null,
                            colors = ButtonDefaults.buttonColors(containerColor = c.accent.copy(alpha = 0.16f), contentColor = c.accent)) {
                            Text(price ?: "Buy", style = LeanrType.subheadline.copy(fontWeight = FontWeight.SemiBold))
                        }
                        Purchases.loadingProducts -> CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp, color = c.accent)
                        else -> Text("Not available", style = LeanrType.subheadline, color = c.secondaryText)
                    }
                }
            }
        }
    }
}
