package com.isaiahgraham.leanrrr.settings

import com.isaiahgraham.leanrrr.billing.PartnerPacks
import com.isaiahgraham.leanrrr.billing.PremiumAccess
import com.isaiahgraham.leanrrr.feature.settings.LegalText
import com.isaiahgraham.leanrrr.feature.settings.Suggestions
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class SettingsChecksTest {
    /** The iOS policies, which the build copies into the Android assets. Unit tests run from android/app. */
    private fun policy(name: String): String = File("../../ios/MacroMenu/Legal/$name").readText()
    private val documents = listOf("PrivacyPolicy.md", "Terms.md", "ConsumerHealthData.md")

    @Test fun legalTextNamesNoAppleService() {
        val apple = Regex("""Apple|iCloud|iPhone|iPad|\bSiri\b|RevenueCat|\biOS\b|App Store|Texas|Visual Intelligence|CloudKit""")
        for (name in documents) {
            val text = LegalText.android(policy(name))
            val found = text.lines().filter { apple.containsMatchIn(it) }
            assertTrue("$name still says: ${found.joinToString("\n")}", found.isEmpty())
        }
    }

    @Test fun everyRewrittenSentenceStillExistsInTheIosText() {
        val all = documents.joinToString("\n") { policy(it) }
        val missing = LegalText.knownSentences.filter { it !in all }
        assertTrue("iOS changed these sentences: $missing", missing.isEmpty())
        val headings = Regex("""^## (.+)$""", RegexOption.MULTILINE).findAll(all).map { it.groupValues[1].trim() }.toSet()
        assertTrue((LegalText.replacedSections - headings).isEmpty())
    }

    @Test fun legalTextKeepsTheRest() {
        val privacy = LegalText.android(policy("PrivacyPolicy.md"))
        assertTrue(privacy.contains("## Health Connect"))
        assertTrue(privacy.contains("## Suggestions"))
        assertTrue(privacy.contains("## Google account backup"))
        assertFalse(privacy.contains("## Apple Watch"))
        assertFalse(privacy.contains("## Age range"))
        val terms = LegalText.android(policy("Terms.md"))
        assertTrue(terms.contains("You need to be at least 13 to use Leanrrr. If you're under 18"))
        assertTrue(terms.contains("A$5 a week"))
    }

    @Test fun partnerPacksComeFromTheirOwnProduct() {
        assertEquals("sunshine", PartnerPacks.pack("pack_sunshine", offer = null))
        assertEquals("sanctuary", PartnerPacks.pack("pack_sanctuary", offer = null))
        assertNull(PartnerPacks.pack("pack_sunshine", offer = null, revoked = true))
        assertNull(PartnerPacks.pack(PremiumAccess.LIFETIME, offer = null))
        assertEquals("revved", PartnerPacks.pack(PremiumAccess.LIFETIME, offer = "revo-50"))
        assertEquals("an Anytime Fitness code", PartnerPacks.partner("anytime")?.aCode)
        assertEquals("a Sunshine Fitness code", PartnerPacks.partner("sunshine")?.aCode)
    }

    @Test fun suggestionBodyMatchesTheRpc() {
        val body = Json.parseToJsonElement(Suggestions.body(Suggestions.Kind.FIX, "  Zinger looks low on protein \n", "1.7", "AU")).jsonObject
        assertEquals(setOf("kind", "body", "app_version", "country"), body.keys)
        assertEquals("fix", body["kind"]!!.jsonPrimitive.content)
        assertEquals("Zinger looks low on protein", body["body"]!!.jsonPrimitive.content)
        assertEquals(Suggestions.LIMIT, Json.parseToJsonElement(Suggestions.body(Suggestions.Kind.OTHER, "x".repeat(1500), "1", "AU"))
            .jsonObject["body"]!!.jsonPrimitive.content.length)
    }
}
