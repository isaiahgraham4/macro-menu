package com.isaiahgraham.leanrrr.data

import com.isaiahgraham.leanrrr.billing.PartnerPacks
import com.isaiahgraham.leanrrr.feature.today.FoodPhrase
import com.isaiahgraham.leanrrr.ui.theme.AppAccent
import com.isaiahgraham.leanrrr.ui.theme.ColourPack
import com.isaiahgraham.leanrrr.ui.theme.PaperTint
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Checks for the shared foundation ported from iOS after 6164868 (ProteinScore, regions, PortionSetup, partner packs, pieces). */
class FoundationTest {
    @Test fun proteinScore() {
        assertEquals(10.0, ProteinScore.score(10.0, 100.0)!!, 0.0)
        assertEquals(5.0, ProteinScore.score(5.0, 100.0)!!, 0.0)
        assertEquals(10.0, ProteinScore.score(30.0, 100.0)!!, 0.0)
        assertEquals(3.3, ProteinScore.score(10.0, 300.0)!!, 0.0)
        assertNull(ProteinScore.score(1.0, 4.0))
        assertEquals("Excellent", ProteinScore.label(8.0))
        assertEquals("Great", ProteinScore.label(7.9))
        assertEquals("Low", ProteinScore.label(1.9))
        assertEquals("7.5", ProteinScore.text(7.5))
        assertEquals("10", ProteinScore.text(10.0))
        // A day is scored on progress to the protein target, not protein for the calories.
        assertEquals(9.3, ProteinScore.dayScore(139.7, 150.0)!!, 0.0)
        assertEquals(5.0, ProteinScore.dayScore(75.0, 150.0)!!, 0.0)
        assertEquals(10.0, ProteinScore.dayScore(200.0, 150.0)!!, 0.0)
        assertNull(ProteinScore.dayScore(50.0, null))
        assertNull(ProteinScore.dayScore(50.0, 0.0))
    }

    @Test fun supermarketDatasets() {
        assertEquals("supermarket", FoodDataset.Supermarket(MenuRegion.AUSTRALIA).id)
        assertEquals("supermarket-NZ", FoodDataset.Supermarket(MenuRegion.NEW_ZEALAND).id)
        assertEquals("SupermarketFoods.json", MenuRegion.AUSTRALIA.supermarketFile)
        assertEquals("SupermarketFoods-GB.json", MenuRegion.UNITED_KINGDOM.supermarketFile)
        assertNull(MenuRegion.SINGAPORE.supermarketFile)
        assertEquals(listOf(MenuRegion.EGYPT), MenuRegion.entries.filter { !it.hasDeliveryApps })
        assertTrue(Food(chain = "uk-tesco", name = "Meal deal", kj = 1000.0, cal = 239.0, p = 10.0).isSupermarket)
        assertFalse(Food(chain = "uk-tesco", name = "Meal deal", kj = 1000.0, cal = 239.0, p = 10.0).isRestaurant)
        assertTrue(Food(chain = "kfc", name = "Zinger", kj = 1000.0, cal = 239.0, p = 10.0).isRestaurant)
    }

    @Test fun portionSetupRoundTripsAndOldPortionsStillDecode() {
        val old = """{"id":"A","food":{"id":"x","chain":"mine","name":"Toast","cat":"main","kj":400,"cal":96,"p":3,"serve":"1 slice"},"quantity":2}"""
        assertNull(LeanrJson.decodeFromString<Portion>(old).setup)
        val portion = Portion(food = Food(name = "Big Mac", kj = 2000.0, cal = 478.0, p = 26.0),
            setup = PortionSetup(baseID = "mcd:big-mac", changes = mapOf("s:no-sauce" to 1.0)))
        val json = LeanrJson.encodeToString(Portion.serializer(), portion)
        assertTrue(json.contains("\"baseID\":\"mcd:big-mac\"") && json.contains("\"byWeight\":false") && !json.contains("\"own\""))
        assertEquals(portion, LeanrJson.decodeFromString<Portion>(json))
    }

    @Test fun partnerPacks() {
        assertEquals("sunshine", PartnerPacks.pack("pack_sunshine", null))
        assertEquals("revved", PartnerPacks.pack("premium_lifetime", "revo-fitness-50"))
        assertNull(PartnerPacks.pack("premium_lifetime", null))
        assertNull(PartnerPacks.pack("pack_sunshine", null, revoked = true))
        assertEquals("sanctuary", AppAccent.LAKES.partnerPack)
        assertEquals("anytime", AppAccent.ANYTIME.partnerPack)
        assertNull(AppAccent.BLUE.partnerPack)
        assertEquals("revved", PaperTint.LINEN.partnerPack)
        assertEquals(4, ColourPack.all.count { it.partner != null })
    }

    @Test fun piecesInNames() {
        assertEquals(10.0, FoodPhrase.pieces("10 Wicked Wings")!!, 0.0)
        assertEquals(6.0, FoodPhrase.pieces("Chicken McNuggets (6 pc)")!!, 0.0)
        assertEquals(3.0, FoodPhrase.pieces("3 Pieces of Chicken")!!, 0.0)
        assertNull(FoodPhrase.pieces("3 Layer Queso Nachos"))
        assertNull(FoodPhrase.pieces("3 Meats (mini slice)"))
        assertNull(FoodPhrase.pieces("1889 Margherita"))
        val wings = Food(chain = "kfc", name = "10 Wicked Wings", kj = 3000.0, cal = 717.0, p = 50.0)
        val (servings, sure) = FoodPhrase(name = "wicked wings", amount = 3.0).servings(wings)
        assertEquals(0.3, servings, 0.0)
        assertFalse(sure)
        assertNull(FoodPhrase(name = "wicked wings", amount = 1.0).pieceCount)
    }
}
