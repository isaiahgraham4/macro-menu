package com.isaiahgraham.leanrrr.feature.settings

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import com.isaiahgraham.leanrrr.AppServices
import com.isaiahgraham.leanrrr.BuildConfig
import com.isaiahgraham.leanrrr.data.MenuUpdates
import com.isaiahgraham.leanrrr.ui.components.LeanrRow
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

/**
 * Settings → Suggestions (SuggestionsView.swift): a restaurant to add, a feature, a menu fix. Sent to Leanrrr's Supabase
 * project through `rpc/suggest` (migration 005), which only adds rows; nothing can be read back with the publishable key.
 * Only what the person typed, the kind, the app version and the menu country go up: no account, device id or email.
 */
object Suggestions {
    enum class Kind(val raw: String, val title: String, val prompt: String) {
        RESTAURANT("restaurant", "A restaurant to add", "Which restaurant, and where? For example: Raising Cane's, Texas"),
        FEATURE("feature", "A feature idea", "What would you like Leanrrr to do?"),
        FIX("fix", "A menu or food fix", "Which food, and what looks wrong?"),
        OTHER("other", "Something else", "What's on your mind?"),
    }

    const val LIMIT = 1000

    /** The request body, kept apart so it can be checked on its own. */
    fun body(kind: Kind, text: String, version: String, country: String): String = buildJsonObject {
        put("kind", kind.raw)
        put("body", text.trim().take(LIMIT))
        put("app_version", version)
        put("country", country)
    }.toString()

    /** Posts one suggestion. Throws when the server can't be reached or doesn't take it. */
    suspend fun send(kind: Kind, text: String) = withContext(Dispatchers.IO) {
        val connection = URL("${MenuUpdates.SERVER}rpc/suggest").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 15_000
            connection.readTimeout = 15_000
            connection.doOutput = true
            connection.useCaches = false
            connection.setRequestProperty("apikey", MenuUpdates.PUBLISHABLE_KEY)
            connection.setRequestProperty("Content-Type", "application/json")
            val payload = body(kind, text, BuildConfig.VERSION_NAME, AppServices.store.region.raw)
            connection.outputStream.use { it.write(payload.toByteArray()) }
            if (connection.responseCode != 200) throw IOException("Suggestion not accepted (${connection.responseCode})")
            connection.inputStream.use { it.readBytes() }
        } finally {
            connection.disconnect()
        }
    }
}

@Composable
internal fun SuggestionsScreen(onBack: () -> Unit) {
    val c = Leanr.colours
    val context = LocalContext.current
    val focus = LocalFocusManager.current
    val scope = rememberCoroutineScope()
    var kind by remember { mutableStateOf(Suggestions.Kind.RESTAURANT) }
    var text by remember { mutableStateOf("") }
    var sending by remember { mutableStateOf(false) }
    var sent by remember { mutableIntStateOf(0) }
    var failed by remember { mutableStateOf(false) }
    val trimmed = text.trim()

    SettingsPage("Suggestions", onBack) {
        item {
            SettingsSection("Your suggestion", footerText = if (text.length > Suggestions.LIMIT - 100) "${Suggestions.LIMIT - text.length} characters left" else null) {
                MenuPickerRow("About", Suggestions.Kind.entries, kind, { it.title }, { kind = it })
                Box(Modifier.fillMaxWidth().heightIn(min = 110.dp).padding(horizontal = 16.dp, vertical = 12.dp)) {
                    if (text.isEmpty()) Text(kind.prompt, style = LeanrType.body, color = c.tertiaryText)
                    BasicTextField(text, { text = it.take(Suggestions.LIMIT) }, textStyle = LeanrType.body.copy(color = c.text), cursorBrush = SolidColor(c.accent),
                        minLines = 4, maxLines = 10, keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                        modifier = Modifier.fillMaxWidth())
                }
            }
        }
        item {
            SettingsSection(footerText = "Sent anonymously with your app version and which country's menus you use. Nothing else about you goes with it, so I can't reply here.") {
                val enabled = trimmed.length >= 3 && !sending
                LeanrRow("Send suggestion", divider = false, titleColour = if (enabled) c.accent else c.tertiaryText,
                    leading = { Icon(Icons.AutoMirrored.Outlined.Send, null, tint = if (enabled) c.accent else c.tertiaryText, modifier = Modifier.size(24.dp)) },
                    trailing = { if (sending) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp, color = c.accent) },
                    onClick = if (enabled) ({
                        sending = true
                        scope.launch {
                            val ok = runCatching { Suggestions.send(kind, trimmed) }.isSuccess
                            sending = false
                            if (ok) { text = ""; focus.clearFocus(); sent += 1 } else failed = true
                        }
                    }) else null)
            }
        }
        if (sent > 0) item {
            SettingsSection {
                LeanrRow(if (sent == 1) "Thanks, your suggestion was sent." else "Thanks, your $sent suggestions were sent.", divider = false, titleColour = Color(0xFF248A3D),
                    leading = { Icon(Icons.Outlined.CheckCircle, null, tint = Color(0xFF248A3D), modifier = Modifier.size(24.dp)) })
            }
        }
        AppInfo.contactEmail?.let { email ->
            item {
                SettingsSection(footerText = "Want a reply? Email me instead.") {
                    ValueRow("Email me", email, divider = false) { openUrl(context, "mailto:$email") }
                }
            }
        }
    }
    if (failed) MessageAlert("Couldn't send that", "Check your internet connection and try again. Your suggestion is still here.") { failed = false }
}
