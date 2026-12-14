package com.isaiahgraham.leanrrr.scan

import com.isaiahgraham.leanrrr.feature.scan.BarcodeLookup
import com.isaiahgraham.leanrrr.feature.scan.LabelParser
import com.isaiahgraham.leanrrr.feature.scan.USDABarcodes
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** US barcode scanning (iOS 37651c9): UPC-E, USDA Branded Foods rows and US Nutrition Facts, from ios/Tests/BarcodeChecks.swift. */
class UsBarcodeTest {
    private fun validated(code: String, upcE: Boolean = false) = runCatching { BarcodeLookup.validatedCode(code, upcE) }.getOrNull()

    @Test fun upcEExpandsToUpcA() {
        // UPC-E (small US packs) expands to the UPC-A that product databases store: a Coke can and a textbook example.
        assertEquals("049000006346", BarcodeLookup.expandedUPCE("04963406"))
        assertEquals("042100005264", BarcodeLookup.expandedUPCE("04252614"))
        assertEquals("049000006346", BarcodeLookup.expandedUPCE("496340"))
        assertNull(BarcodeLookup.expandedUPCE("04963407"))
        assertNull(BarcodeLookup.expandedUPCE("24963406"))
        assertEquals("049000006346", validated("04963406"))
        assertEquals("049000006346", validated("496340", upcE = true))
        // A valid EAN-8 stays as it is.
        assertEquals("96385074", validated("96385074"))
    }

    @Test fun usNutritionFacts() {
        // A US Nutrition Facts panel: no per-100 column, calories rather than kilojoules, "Total Sugars", %DV on most rows.
        val usLabel = "Nutrition Facts\n8 servings per container\nServing size 2/3 cup (55g)\nAmount per serving\nCalories\n230\n% Daily Value*\n" +
            "Total Fat 8g 10%\nSaturated Fat 1g 5%\nTrans Fat 0g\nCholesterol 0mg 0%\nSodium 160mg 7%\nTotal Carbohydrate 37g 13%\n" +
            "Dietary Fiber 4g 14%\nTotal Sugars 12g\nIncludes 10g Added Sugars 20%\nProtein 3g"
        val layout = LabelParser.layout(usLabel)
        assertEquals(55.0, layout.amount); assertEquals("g", layout.unit); assertNull(layout.per100Column)
        val us = LabelParser.servingSuggestions(usLabel, 0)
        assertEquals(230.0, us["cal"]); assertEquals(8.0, us["f"]); assertEquals(1.0, us["sat"]); assertEquals(160.0, us["sodium"])
        assertEquals(37.0, us["c"]); assertEquals(4.0, us["fibre"]); assertEquals(12.0, us["sugar"]); assertEquals(3.0, us["p"])
        val old = LabelParser.suggestions("Calories 250\nCalories from Fat 110\nSat. Fat 3g 15%\nTotal Carb. 31g 10%\nProtein 5g", 0)
        assertEquals(250.0, old["cal"]); assertEquals(3.0, old["sat"]); assertEquals(31.0, old["c"]); assertEquals(5.0, old["p"])
    }

    @Test fun usdaRows() {
        // USDA Branded Foods rows from Supabase (null when the barcode isn't there).
        val usda = USDABarcodes.parse("""{"code":"49000006346","name":"Coca-Cola Can, 12 fl oz","brand":"Coca-Cola","serve":"1 Can (355 mL)","amount":355,"unit":"mL","cal":138,"p":0,"c":39,"f":0,"sugar":39,"sodium":46,"date":"2025-09-18","source":"usda"}""", "049000006346")
        assertTrue(usda.isUSDA); assertFalse(usda.per100); assertEquals("mL", usda.unit); assertEquals("Coca-Cola Can, 12 fl oz", usda.food.name)
        assertEquals(138.0, usda.food.cal, 0.0); assertEquals(39.0, usda.food.c); assertEquals(46.0, usda.food.nut?.get("sodium"))
        assertEquals("049000006346", usda.food.barcode)
        assertEquals(355.0, usda.food.servingWeight?.first); assertTrue(usda.sourceLabel.contains("USDA"))
        val chips = USDABarcodes.parse("""{"name":"Classic Potato Chips","brand":"Lay's","serve":"15 chips","amount":28,"unit":"g","cal":160,"p":2,"c":15,"f":10}""", "028400090858")
        assertEquals("Classic Potato Chips · Lay's", chips.food.name); assertEquals("15 chips (28 g)", chips.food.serve)
        assertEquals(28.0, chips.food.servingWeight?.first)
        assertNull(runCatching { USDABarcodes.parse("null", "1") }.getOrNull())
        assertNull(runCatching { USDABarcodes.parse("""{"name":"No protein","serve":"1 bar","cal":200}""", "1") }.getOrNull())
    }
}
