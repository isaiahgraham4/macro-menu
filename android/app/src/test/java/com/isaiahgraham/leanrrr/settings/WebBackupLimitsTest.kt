package com.isaiahgraham.leanrrr.settings

import com.isaiahgraham.leanrrr.data.AppData
import com.isaiahgraham.leanrrr.data.AppStore
import com.isaiahgraham.leanrrr.data.Food
import com.isaiahgraham.leanrrr.data.LeanrJson
import com.isaiahgraham.leanrrr.data.MenuCatalog
import com.isaiahgraham.leanrrr.feature.settings.WebBackup
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Macro Menu web backups: deeply nested recipes and meals that name a large recipe many times are refused before anything is saved. */
class WebBackupLimitsTest {
    private fun recipe(levels: Int): String =
        if (levels == 0) """{"name":"r","cal":1,"p":1}""" else """{"name":"r","cal":1,"p":1,"ingredients":[${recipe(levels - 1)}]}"""

    private fun web(foods: String, meals: String = "[]") = """{"app":"macro-menu","v":1,"foods":[$foods],"meals":$meals}"""

    private fun refused(text: String) {
        try { WebBackup.decode(text, MenuCatalog()); fail("Expected the backup to be refused") } catch (_: Exception) {}
    }

    @Test fun nestingIsLimited() {
        val ok = WebBackup.decode(web(recipe(Food.MAX_RECIPE_DEPTH)), MenuCatalog())
        val saved = LeanrJson.encodeToString(AppData.serializer(), AppStore.merged(AppData(), ok))
        assertTrue(LeanrJson.decodeFromString(AppData.serializer(), saved).isValid)
        refused(web(recipe(Food.MAX_RECIPE_DEPTH + 1)))
        refused(web(recipe(150)))
    }

    @Test fun mealExpansionIsLimited() {
        val ingredients = List(400) { """{"name":"i","cal":1,"p":1}""" }.joinToString(",")
        val big = """{"id":"r","name":"r","cal":1,"p":1,"ingredients":[$ingredients]}"""
        // A few copies are fine.
        val few = WebBackup.decode(web(big, """[{"name":"m","items":[${List(3) { """{"id":"r"}""" }.joinToString(",")}]}]"""), MenuCatalog())
        assertEquals(3, few.meals.single().items.size)
        // 300 copies of a 401-food recipe is over the limit, as is one meal past the item limit.
        refused(web(big, """[{"name":"m","items":[${List(300) { """{"id":"r"}""" }.joinToString(",")}]}]"""))
        val small = """{"id":"s","name":"s","cal":1,"p":1}"""
        refused(web(small, """[{"name":"m","items":[${List(WebBackup.MAX_MEAL_ITEMS + 1) { """{"id":"s"}""" }.joinToString(",")}]}]"""))
    }
}
