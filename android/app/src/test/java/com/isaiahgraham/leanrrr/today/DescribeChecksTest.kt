package com.isaiahgraham.leanrrr.today

import com.isaiahgraham.leanrrr.data.Food
import com.isaiahgraham.leanrrr.feature.today.FoodMatchRow
import com.isaiahgraham.leanrrr.feature.today.FoodMatching
import com.isaiahgraham.leanrrr.feature.today.FoodPhrase
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The Describe your meal piece-count checks from ios/Tests/AppChecks.swift (commit 338dae1). */
class DescribeChecksTest {
    private fun wings(n: String) = Food(chain = "kfc", name = "$n Wicked Wings", kj = 1.0, cal = 1.0, p = 0.0)
    private val boxes = listOf(wings("10"), wings("6"), wings("3"), Food(chain = "kfc", name = "Go Bucket 2 Wicked Wings", kj = 1.0, cal = 1.0, p = 0.0))
    private val kfcNames = mapOf("kfc" to "KFC")

    @Test fun piecesInNames() {
        assertEquals(10.0, FoodPhrase.pieces("10 Wicked Wings"))
        assertEquals(6.0, FoodPhrase.pieces("Chicken McNuggets (6 pc)"))
        assertEquals(3.0, FoodPhrase.pieces("3 Pieces of Chicken"))
        assertEquals(9.0, FoodPhrase.pieces("BK Chicken Nuggets (9 pack)"))
        assertNull(FoodPhrase.pieces("3 Layer Queso Nachos"))
        assertNull(FoodPhrase.pieces("1889 Margherita (Large)"))
        assertNull(FoodPhrase.pieces("Go Bucket 2 Wicked Wings"))
        assertNull(FoodPhrase.pieces("Big Mac"))
        // A size, flavour or plate, not pieces.
        assertNull(FoodPhrase.pieces("12 oz. Ribeye"))
        assertNull(FoodPhrase.pieces("3 Berry Smoothie"))
        assertNull(FoodPhrase.pieces("2 eggs, potatoes"))
        assertEquals(10.0, FoodPhrase.pieces("10 Count Garlic Parmesan Chicken Wings"))
    }

    @Test fun countPicksTheItemSoldAsThatMany() {
        val three = FoodPhrase.meal("3 wicked wings from KFC")[0]
        assertEquals("3 Wicked Wings", three.pieceMatch(boxes, kfcNames)?.name)
        assertEquals(Pair(1.0, true), three.servings(wings("3")))
        assertEquals(Pair(0.3, false), three.servings(wings("10")))
        val twelve = FoodPhrase.meal("12 wicked wings from KFC")[0]
        assertEquals("6 Wicked Wings", twelve.pieceMatch(boxes, kfcNames)?.name)
        assertEquals(Pair(2.0, true), twelve.servings(wings("6")))
        assertNull(FoodPhrase.meal("wicked wings from KFC")[0].pieceMatch(boxes, kfcNames))
        assertEquals(Pair(2.0, true), FoodPhrase.meal("2 serves of wicked wings")[0].servings(wings("10")))
        assertEquals(2.0, FoodPhrase.meal("2 big macs")[0].servings(Food(chain = "mcd", name = "Big Mac", kj = 1.0, cal = 1.0, p = 0.0)).first, 0.0)
    }

    @Test fun rowTicksThePieceMatchFirst() {
        val row = FoodMatchRow.make(FoodPhrase.meal("3 wicked wings from KFC")[0], "3 wicked wings", FoodMatching.index(boxes, kfcNames), kfcNames)
        assertEquals("3 Wicked Wings", row.matches.first().name)
        assertEquals("3 Wicked Wings", row.food?.name)
        assertEquals(1.0, row.quantity, 0.0)
    }
}
