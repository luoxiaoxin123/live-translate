package com.livetranslate.app.live

import java.net.URI

/**
 * URL derivation helpers shared between the Live Translate WebSocket client,
 * the `GET /v1beta/voices` catalog client, and the `gemini-4-live` preview client.
 */
object GeminiEndpoint {
    const val DEFAULT_VOICES_URL = "https://generativelanguage.googleapis.com/v1beta/voices"

    fun buildWebSocketUrl(endpoint: String, apiKey: String): String {
        val base = cleanEndpoint(endpoint)
        if (base.contains("key=")) {
            return base.replace(Regex("""([?&]key=)[^&]*"""), "$1$apiKey")
        }
        val separator = if (base.contains("?")) "&" else "?"
        return "$base${separator}key=$apiKey"
    }

    fun redactUrl(url: String): String =
        url.replace(Regex("""([?&]key=)[^&]+"""), "$1***")

    /**
     * Derives the REST `/v1beta/voices` URL from a configured Live WebSocket
     * endpoint so custom reverse proxies with host/path prefixes keep working.
     */
    fun buildVoicesListUrl(wsEndpoint: String): String {
        val cleaned = cleanEndpoint(wsEndpoint).substringBefore('?').substringBefore('#')
        if (cleaned.isBlank()) return DEFAULT_VOICES_URL

        val httpUrl = when {
            cleaned.startsWith("wss://", ignoreCase = true) -> "https://" + cleaned.substring(6)
            cleaned.startsWith("ws://", ignoreCase = true) -> "http://" + cleaned.substring(5)
            cleaned.startsWith("https://", ignoreCase = true) ||
                cleaned.startsWith("http://", ignoreCase = true) -> cleaned
            else -> return DEFAULT_VOICES_URL
        }

        val uri = runCatching { URI(httpUrl) }.getOrNull() ?: return DEFAULT_VOICES_URL
        val scheme = uri.scheme ?: return DEFAULT_VOICES_URL
        val authority = uri.rawAuthority?.takeIf { it.isNotBlank() } ?: return DEFAULT_VOICES_URL
        val rawPath = uri.rawPath.orEmpty()

        val wsIdx = rawPath.indexOf("/ws/")
        val prefix = when {
            wsIdx >= 0 -> rawPath.substring(0, wsIdx)
            rawPath.endsWith("/ws") -> rawPath.dropLast(3)
            rawPath.contains("/v1beta") -> rawPath.substringBefore("/v1beta")
            else -> ""
        }.trimEnd('/')

        return "$scheme://$authority$prefix/v1beta/voices"
    }

    fun cacheScopeKey(wsEndpoint: String): String =
        buildVoicesListUrl(wsEndpoint).lowercase()

    private fun cleanEndpoint(endpoint: String): String =
        endpoint.trim().trim('"', '\'')
}
