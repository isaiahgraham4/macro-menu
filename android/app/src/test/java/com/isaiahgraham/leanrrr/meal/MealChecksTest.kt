package com.isaiahgraham.leanrrr.meal

import com.isaiahgraham.leanrrr.data.Food
import com.isaiahgraham.leanrrr.feature.meal.ContentFilter
import com.isaiahgraham.leanrrr.feature.meal.PhotoFinish
import com.isaiahgraham.leanrrr.feature.meal.PhotoLayout
import com.isaiahgraham.leanrrr.feature.meal.ShareDesign
import com.isaiahgraham.leanrrr.feature.meal.SharingRules
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// Checks from ios/Tests/AppChecks.swift for the Meal package: sharing safeguards and the photo story layout.
class MealChecksTest {
    private val bar = Food(name = "Protein bar choc chip", cat = "snack", kj = 160 * 4.184, cal = 160.0, p = 10.0, c = 17.0, f = 5.5, serve = "1 bar (40 g)")

    @Test fun sharedFoodsCantPromoteHarm() {
        assertNull(SharingRules.problem(bar))
        // Shared foods can't promote eating disorders, self-harm or risky weight-loss products; real foods with near names pass.
        for (bad in listOf("Ana safe snack", "pro ana bar", "Thinspo shake", "Purge friendly soup", "Laxative tea", "DNP capsule", "Diet pills",
            "Self harm", "an4 cookie", "Starvation soup", "Clen stack", "Mia tips bar", "pro-mia shake")) {
            assertTrue(bad, SharingRules.problem(bar.copy(name = bad))?.contains("eating disorders") == true)
        }
        for (fine in listOf("Anna's Thins ginger", "Banana bread", "Mild salsa", "Diet Coke", "Purple carrot", "Analogue cafe muffin", "Cleanse juice",
            "Cutting meal prep", "Kumquat jam", "Pizza Mia", "Pasta alla Mia", "Tacos de Ana", "Half an apple")) {
            assertNull(fine, SharingRules.problem(bar.copy(name = fine)))
        }
        // Private food names aren't checked for these words, only shared ones.
        assertTrue(ContentFilter.isAcceptable("Ana safe snack"))
        // Spelled-out or broken-up words are read as one; a spelled-out nickname counts as disguised.
        for (bad in listOf("p r o a n a bar", "t h i n s p o shake", "s t a r v e soup", "a n a tips", "th in sp o shake", "a n a", "m i a",
            "pro a n a", "k m s")) {
            assertTrue(bad, ContentFilter.promotesHarm(bad))
        }
        // Invisible characters, full-width letters and Cyrillic or Greek lookalikes don't hide a word.
        for (bad in listOf("thin\u200Dspo shake", "pro\uFEFFana bar", "ｔｈｉｎｓｐｏ", "\u0430na tips", "pr\u043E\u0430n\u0430",
            "th\u0456n\u0455p\u03BF", "\u0455t\u0430rv\u0435 soup", "\u03B1n\u03B1 safe", "Th\u0130nspo")) {
            assertTrue(bad, ContentFilter.promotesHarm(bad))
        }
        assertFalse(ContentFilter.isAcceptable("f\u200Bu\u200Bc\u200Bk"))
        assertFalse(ContentFilter.isAcceptable("sh\u0456t"))
        for (fine in listOf("Banana", "Diana's chicken", "Santa Ana tacos", "Kemia plate", "Half an apple", "Tacos de Ana", "Pizza Mia",
            "Pad see ew", "Ma po tofu", "Pack of 2 x 50 g", "Crème brûlée")) {
            assertFalse(fine, ContentFilter.promotesHarm(fine))
            assertTrue(fine, ContentFilter.isAcceptable(fine))
        }
    }

    @Test fun photoLayoutStaysOnTheStory() {
        val solid = PhotoLayout.standard(ShareDesign.NIGHT)
        assertEquals(180f, solid.cardWidth)
        // Sits just above the reply bar.
        assertEquals(PhotoLayout.STORY_HEIGHT - PhotoLayout.COVERED_BOTTOM, solid.cardTop + solid.cardHeight, 0.01f)
        val clear = PhotoLayout.standard(ShareDesign.CLEAR)
        assertEquals(PhotoLayout.STORY_WIDTH, clear.cardWidth)

        // A card dragged off the edge comes back whole; sizes and zoom stay in range.
        val wild = solid.copy(cardX = -500f, cardY = 5000f, cardWidth = 1000f, zoom = 9f, shade = 2f).clamped(1200f, 1600f, ShareDesign.NIGHT)
        assertEquals(PhotoLayout.STORY_WIDTH * 0.9f, wild.cardWidth, 0.01f)
        assertEquals(wild.cardWidth / 2, wild.cardX, 0.01f)
        assertEquals(PhotoLayout.STORY_HEIGHT - wild.cardHeight / 2, wild.cardY, 0.01f)
        assertEquals(4f, wild.zoom)
        assertEquals(0.7f, wild.shade)

        // The photo always covers the story: at zoom 1 a 3:4 photo can only move sideways, by its spare width.
        val panned = solid.copy(panX = 999f, panY = 999f).clamped(1200f, 1600f, ShareDesign.NIGHT)
        assertEquals(0f, panned.panY, 0.01f)
        assertEquals((1200f * (640f / 1600f) - 360f) / 2, panned.panX, 0.01f)
    }

    @Test fun photoFinishLeavesThePhotoAloneUntilChanged() {
        assertNull(PhotoFinish().matrix())
        assertTrue(PhotoFinish().isOriginal)
        for (look in PhotoFinish.Look.entries.drop(1)) assertNotNull(PhotoFinish(look).matrix())
        // Mono: every channel the same mix.
        val mono = PhotoFinish(PhotoFinish.Look.MONO).matrix()!!
        assertEquals(mono[0], mono[5], 0.0001f); assertEquals(mono[1], mono[11], 0.0001f)
        // Brighter scales every channel up.
        val bright = PhotoFinish(brightness = 1f).matrix()!!
        assertTrue(bright[0] > 1f && bright[6] > 1f && bright[12] > 1f)
    }
}
