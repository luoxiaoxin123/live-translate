package com.livetranslate.app.live

import com.livetranslate.app.data.UserSettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.util.concurrent.TimeUnit

@Serializable
data class PrebuiltVoice(
    val id: String,
    val displayName: String,
    val languageCode: String = "",
    val regionCode: String = "",
    val accent: String = "",
    val gender: String = "",
    val pitch: String = "",
    val persona: String = "",
    val context: String = "",
    val description: String = "",
    val featured: Boolean = false,
) {
    /** Compact metadata summary shown below the voice title in the picker. */
    fun subtitleParts(): List<String> = buildList {
        if (languageCode.isNotBlank()) add(languageCode)
        if (accent.isNotBlank()) add(accent)
        if (gender.isNotBlank()) add(gender.replaceFirstChar { it.uppercaseChar() })
        if (pitch.isNotBlank()) add(pitch.replaceFirstChar { it.uppercaseChar() })
        if (persona.isNotBlank()) add(persona)
        if (context.isNotBlank()) add(context)
    }
}

enum class VoiceScopeFilter {
    ALL,
    TARGET_LANGUAGE,
    FEATURED,
}

enum class VoiceGenderFilter(val apiValue: String?) {
    ANY(null),
    FEMALE("female"),
    MALE("male"),
    NEUTRAL("neutral"),
}

data class VoiceCatalogResult(
    val voices: List<PrebuiltVoice>,
    val fromRemote: Boolean,
    val fromCache: Boolean,
)

/**
 * Fetches and caches `prebuilt` preset voices from `GET /v1beta/voices?type=prebuilt`.
 *
 * `gemini-4-live-translate` strictly rejects custom voices created with the Voices API
 * (`voice_...`, `voicekey_...`), so filtering to `prebuilt` is enforced both in the
 * query string and defensively on the parsed response.
 */
object VoiceCatalogClient {
    private const val PAGE_SIZE = 1000
    private const val MAX_PAGES = 10
    private const val CACHE_TTL_MS = 24L * 60L * 60L * 1000L

    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = false
    }

    private val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(25, TimeUnit.SECONDS)
            .build()
    }

    @Serializable
    private data class DiskCache(
        val scopeKey: String,
        val fetchedAtMs: Long,
        val voices: List<PrebuiltVoice>,
    )

    data class VoicesPage(
        val voices: List<PrebuiltVoice>,
        val nextPageToken: String?,
    )

    /** 30 official Gemini studio prebuilt voices — always available offline. */
    val FEATURED_VOICES: List<PrebuiltVoice> = listOf(
        studio("Zephyr", "Bright"),
        studio("Puck", "Upbeat"),
        studio("Charon", "Informative"),
        studio("Kore", "Firm"),
        studio("Fenrir", "Excitable"),
        studio("Leda", "Youthful"),
        studio("Orus", "Firm"),
        studio("Aoede", "Breezy"),
        studio("Callirrhoe", "Easy-going"),
        studio("Autonoe", "Bright"),
        studio("Enceladus", "Breathy"),
        studio("Iapetus", "Clear"),
        studio("Umbriel", "Easy-going"),
        studio("Algieba", "Smooth"),
        studio("Despina", "Smooth"),
        studio("Erinome", "Clear"),
        studio("Algenib", "Gravelly"),
        studio("Rasalgethi", "Informative"),
        studio("Laomedeia", "Upbeat"),
        studio("Achernar", "Soft"),
        studio("Alnilam", "Firm"),
        studio("Schedar", "Even"),
        studio("Gacrux", "Mature"),
        studio("Pulcherrima", "Forward"),
        studio("Achird", "Friendly"),
        studio("Zubenelgenubi", "Casual"),
        studio("Vindemiatrix", "Gentle"),
        studio("Sadachbia", "Lively"),
        studio("Sadaltager", "Knowledgeable"),
        studio("Sulafat", "Warm"),
    )

    private val featuredById: Map<String, PrebuiltVoice> =
        FEATURED_VOICES.associateBy { it.id.lowercase() }

    private fun studio(name: String, style: String): PrebuiltVoice = PrebuiltVoice(
        id = name,
        displayName = name,
        persona = style,
        featured = true,
    )

    suspend fun loadPrebuiltVoices(
        wsEndpoint: String,
        apiKeys: List<String>,
        cacheFile: File,
        forceRefresh: Boolean = false,
        onKeyFailed: (String) -> Unit = {},
    ): Result<VoiceCatalogResult> = withContext(Dispatchers.IO) {
        val scopeKey = GeminiEndpoint.cacheScopeKey(wsEndpoint)
        if (!forceRefresh) {
            readFreshCache(cacheFile, scopeKey)?.let { cached ->
                return@withContext Result.success(
                    VoiceCatalogResult(
                        voices = cached,
                        fromRemote = true,
                        fromCache = true,
                    ),
                )
            }
        }

        val cleanedKeys = apiKeys.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        if (cleanedKeys.isEmpty()) {
            return@withContext Result.failure(IllegalStateException("API key is empty"))
        }

        val baseUrl = GeminiEndpoint.buildVoicesListUrl(wsEndpoint)
        var lastError: Throwable? = null

        for (key in cleanedKeys) {
            val attempt = fetchAllPages(baseUrl, key)
            if (attempt.isSuccess) {
                val merged = mergeWithFeatured(attempt.getOrThrow())
                writeCache(cacheFile, scopeKey, merged)
                return@withContext Result.success(
                    VoiceCatalogResult(
                        voices = merged,
                        fromRemote = true,
                        fromCache = false,
                    ),
                )
            }
            val err = attempt.exceptionOrNull()!!
            lastError = err
            val msg = err.message.orEmpty()
            val shouldFailover = err is KeyFailureException || LiveTranslateClient.isKeyError(msg)
            if (shouldFailover) {
                onKeyFailed(key)
                continue
            }
            break
        }

        Result.failure(lastError ?: IllegalStateException("Failed to load voices"))
    }

    private class KeyFailureException(message: String) : Exception(message)

    private fun fetchAllPages(baseUrl: String, apiKey: String): Result<List<PrebuiltVoice>> =
        runCatching {
            val parsedBase = baseUrl.toHttpUrlOrNull()
                ?: throw IllegalArgumentException("Invalid voices URL: $baseUrl")
            val collected = ArrayList<PrebuiltVoice>(256)
            val seenTokens = HashSet<String>()
            var pageToken: String? = null

            for (page in 0 until MAX_PAGES) {
                val url = parsedBase.newBuilder()
                    .addQueryParameter("type", "prebuilt")
                    .addQueryParameter("page_size", PAGE_SIZE.toString())
                    .apply {
                        if (!pageToken.isNullOrBlank()) {
                            addQueryParameter("page_token", pageToken)
                        }
                    }
                    .build()

                val request = Request.Builder()
                    .url(url)
                    .header("x-goog-api-key", apiKey)
                    .get()
                    .build()

                client.newCall(request).execute().use { response ->
                    val body = response.body?.string().orEmpty()
                    if (!response.isSuccessful) {
                        val detail = extractErrorMessage(body).ifBlank { "HTTP ${response.code}" }
                        val formatted = "HTTP ${response.code}: $detail"
                        if (response.code in setOf(401, 403, 429) ||
                            LiveTranslateClient.isKeyError(body)
                        ) {
                            throw KeyFailureException(formatted)
                        }
                        throw IllegalStateException(formatted)
                    }
                    val parsed = parseVoicesPage(body)
                    collected += parsed.voices
                    val next = parsed.nextPageToken?.trim()?.takeIf { it.isNotEmpty() }
                    if (next == null || !seenTokens.add(next)) {
                        return@runCatching collected
                    }
                    pageToken = next
                }
            }
            collected
        }

    fun parseVoicesPage(body: String): VoicesPage {
        if (body.isBlank()) return VoicesPage(emptyList(), null)
        val root = json.parseToJsonElement(body) as? JsonObject
            ?: return VoicesPage(emptyList(), null)
        val nextToken = root.stringOf("next_page_token", "nextPageToken")
        val arr = root["voices"] as? JsonArray ?: return VoicesPage(emptyList(), nextToken)

        val out = ArrayList<PrebuiltVoice>(arr.size)
        for (el in arr) {
            val obj = el as? JsonObject ?: continue
            val type = obj.stringOf("type")?.lowercase().orEmpty()
            if (type.isNotEmpty() && type != "prebuilt") continue

            val rawId = obj.stringOf("id")
                ?: obj.stringOf("name")?.substringAfterLast('/')
                ?: continue
            val id = rawId.trim()
            if (id.isEmpty() || UserSettings.isUnsupportedCustomVoiceId(id)) continue

            val displayName = obj.stringOf("display_name", "displayName")?.trim()
                ?.takeIf { it.isNotEmpty() }
                ?: id
            val featuredMeta = featuredById[id.lowercase()]
            out += PrebuiltVoice(
                id = id,
                displayName = displayName,
                languageCode = obj.stringOf("language_code", "languageCode").orEmpty().trim(),
                regionCode = obj.stringOf("region_code", "regionCode").orEmpty().trim(),
                accent = obj.stringOf("accent").orEmpty().trim(),
                gender = obj.stringOf("gender").orEmpty().trim().lowercase(),
                pitch = obj.stringOf("pitch").orEmpty().trim().lowercase(),
                persona = obj.stringOf("persona").orEmpty().trim()
                    .ifEmpty { featuredMeta?.persona.orEmpty() },
                context = obj.stringOf("context").orEmpty().trim(),
                description = obj.stringOf("description").orEmpty().trim(),
                featured = featuredMeta != null,
            )
        }
        return VoicesPage(out, nextToken)
    }

    fun mergeWithFeatured(remote: List<PrebuiltVoice>): List<PrebuiltVoice> {
        val byKey = LinkedHashMap<String, PrebuiltVoice>(remote.size + FEATURED_VOICES.size)
        for (voice in remote) {
            val key = voice.id.lowercase()
            if (key.isEmpty() || UserSettings.isUnsupportedCustomVoiceId(voice.id)) continue
            val studio = featuredById[key]
            byKey[key] = if (studio != null) {
                voice.copy(
                    featured = true,
                    persona = voice.persona.ifBlank { studio.persona },
                )
            } else {
                voice
            }
        }
        for (studio in FEATURED_VOICES) {
            val key = studio.id.lowercase()
            if (key !in byKey) {
                byKey[key] = studio
            }
        }
        val featuredOrder = FEATURED_VOICES.withIndex().associate { it.value.id.lowercase() to it.index }
        return byKey.values.sortedWith(
            compareByDescending<PrebuiltVoice> { it.featured }
                .thenBy { featuredOrder[it.id.lowercase()] ?: Int.MAX_VALUE }
                .thenBy { it.displayName.lowercase() }
                .thenBy { it.id.lowercase() },
        )
    }

    fun filterVoices(
        voices: List<PrebuiltVoice>,
        query: String,
        scope: VoiceScopeFilter,
        gender: VoiceGenderFilter,
        targetLanguageCode: String,
    ): List<PrebuiltVoice> {
        val tokens = query.trim().lowercase().split(Regex("\\s+")).filter { it.isNotEmpty() }
        val wantedGender = gender.apiValue
        return voices.filter { voice ->
            val scopeOk = when (scope) {
                VoiceScopeFilter.ALL -> true
                VoiceScopeFilter.FEATURED -> voice.featured
                VoiceScopeFilter.TARGET_LANGUAGE ->
                    matchesTargetLanguage(voice.languageCode, targetLanguageCode)
            }
            if (!scopeOk) return@filter false

            if (wantedGender != null && voice.gender.lowercase() != wantedGender) {
                return@filter false
            }

            if (tokens.isEmpty()) return@filter true
            val haystack = buildString {
                append(voice.id).append(' ')
                append(voice.displayName).append(' ')
                append(voice.languageCode).append(' ')
                append(voice.regionCode).append(' ')
                append(voice.accent).append(' ')
                append(voice.gender).append(' ')
                append(voice.pitch).append(' ')
                append(voice.persona).append(' ')
                append(voice.context).append(' ')
                append(voice.description)
            }.lowercase()
            tokens.all { haystack.contains(it) }
        }
    }

    /**
     * Matches catalog BCP-47 tags (e.g. `en-US`, `cmn-CN`, `zh-TW`, `nb-NO`)
     * against our target language codes (e.g. `en`, `zh-Hans`, `zh-Hant`, `no`).
     */
    fun matchesTargetLanguage(voiceLanguageCode: String, targetLanguageCode: String): Boolean {
        val voice = voiceLanguageCode.trim().replace('_', '-').lowercase()
        val target = targetLanguageCode.trim().replace('_', '-').lowercase()
        if (voice.isEmpty() || target.isEmpty()) return false
        if (voice == target) return true

        val voiceParts = voice.split('-')
        val voicePrimary = voiceParts.first()

        return when (target) {
            "zh-hans" -> {
                if (voicePrimary != "zh" && voicePrimary != "cmn") return false
                voiceParts.size == 1 ||
                    voiceParts.any { it in setOf("hans", "cn", "sg") }
            }
            "zh-hant" -> {
                if (voicePrimary !in setOf("zh", "cmn", "yue")) return false
                voiceParts.any { it in setOf("hant", "tw", "hk", "mo") } || voicePrimary == "yue"
            }
            "pt-br" -> voice == "pt" || voice == "pt-br" || voice.startsWith("pt-br-")
            "pt-pt" -> voice == "pt" || voice == "pt-pt" || voice.startsWith("pt-pt-")
            "no" -> voicePrimary in setOf("no", "nb", "nn")
            "fil" -> voicePrimary in setOf("fil", "tl")
            "he" -> voicePrimary in setOf("he", "iw")
            "id" -> voicePrimary in setOf("id", "in")
            "jv" -> voicePrimary in setOf("jv", "jw")
            else -> {
                val targetPrimary = target.substringBefore('-')
                voicePrimary == targetPrimary
            }
        }
    }

    private fun readFreshCache(cacheFile: File, scopeKey: String): List<PrebuiltVoice>? {
        if (!cacheFile.exists()) return null
        return runCatching {
            val payload = json.decodeFromString<DiskCache>(cacheFile.readText())
            val age = System.currentTimeMillis() - payload.fetchedAtMs
            if (payload.scopeKey == scopeKey && age in 0..CACHE_TTL_MS && payload.voices.isNotEmpty()) {
                payload.voices.filterNot { UserSettings.isUnsupportedCustomVoiceId(it.id) }
            } else {
                null
            }
        }.getOrNull()
    }

    private fun writeCache(cacheFile: File, scopeKey: String, voices: List<PrebuiltVoice>) {
        runCatching {
            cacheFile.parentFile?.mkdirs()
            val tmp = File(cacheFile.parentFile, "${cacheFile.name}.tmp")
            val text = json.encodeToString(
                DiskCache(
                    scopeKey = scopeKey,
                    fetchedAtMs = System.currentTimeMillis(),
                    voices = voices,
                ),
            )
            tmp.writeText(text)
            if (!tmp.renameTo(cacheFile)) {
                cacheFile.writeText(text)
                tmp.delete()
            }
        }
    }

    private fun extractErrorMessage(body: String): String {
        if (body.isBlank()) return ""
        return runCatching {
            val root = json.parseToJsonElement(body) as? JsonObject ?: return@runCatching ""
            val err = root["error"] as? JsonObject ?: return@runCatching ""
            val status = err.stringOf("status").orEmpty()
            val msg = err.stringOf("message").orEmpty()
            listOf(status, msg).filter { it.isNotBlank() }.joinToString(": ")
        }.getOrDefault("")
    }

    private fun JsonObject.stringOf(vararg keys: String): String? {
        for (key in keys) {
            val primitive = this[key] as? JsonPrimitive ?: continue
            val value = primitive.contentOrNull
            if (!value.isNullOrBlank()) return value
        }
        return null
    }
}
