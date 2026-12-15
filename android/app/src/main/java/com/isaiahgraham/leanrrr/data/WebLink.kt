package com.isaiahgraham.leanrrr.data

import java.net.URI

/**
 * Links that come from data (a chain's source in a menu file or a downloaded update, a recipe's page) open only as web pages:
 * an `https` (or plain `http`, for a chain whose site has no working https, such as Menchie's in Canada) address with a
 * host. Anything else, such as `tel:`, `intent:` or `leanr:`, is never handed to Android, so a menu file can't start
 * another app or a deep link in this one.
 */
object WebLink {
    /** The address to open, or null when it isn't a web page. */
    fun safe(url: String?): String? {
        val text = url?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val uri = runCatching { URI(text) }.getOrNull() ?: return null
        if (uri.scheme?.lowercase() !in setOf("https", "http") || uri.host.isNullOrEmpty() || uri.rawUserInfo != null) return null
        return text
    }
}
