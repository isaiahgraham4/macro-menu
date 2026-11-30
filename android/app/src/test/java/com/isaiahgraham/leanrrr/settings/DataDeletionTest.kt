package com.isaiahgraham.leanrrr.settings

import com.isaiahgraham.leanrrr.feature.settings.DataDeletion
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class DataDeletionTest {
    @Test fun deleteAllRemovesProgressPhotosAndKeepsOnlyStoreAndMenus() {
        val files = kotlin.io.path.createTempDirectory("leanr-delete").toFile()
        try {
            File(files, "MacroMenu/ProgressPhotos").mkdirs()
            File(files, "MacroMenu/ProgressPhotos/a.jpg").writeText("photo")
            File(files, "MacroMenu/ProgressPhotos/index.json").writeText("[]")
            File(files, "MacroMenu/app-state.json").writeText("{}")
            File(files, "Updates").mkdirs(); File(files, "Updates/menu-AU.json").writeText("{}")
            File(files, "share.png").writeText("x")
            DataDeletion.clearFiles(files)
            assertFalse(File(files, "MacroMenu/ProgressPhotos").exists())
            assertFalse(File(files, "share.png").exists())
            assertTrue(File(files, "MacroMenu/app-state.json").exists())
            assertTrue(File(files, "Updates/menu-AU.json").exists())
        } finally { files.deleteRecursively() }
    }
}
