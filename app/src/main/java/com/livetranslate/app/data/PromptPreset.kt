package com.livetranslate.app.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.util.UUID

/**
 * A user-saved reusable translation prompt / glossary preset for quick
 * one-tap switching between scenarios (e.g., tech talk, gaming, meeting).
 */
@Serializable
data class PromptPreset(
    val id: String,
    val name: String,
    val text: String,
) {
    companion object {
        const val MAX_PRESETS = 20
        const val MAX_NAME_CHARS = 40

        private val json = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true
        }

        fun normalizeName(raw: String): String =
            raw.trim().replace(Regex("\\s+"), " ").take(MAX_NAME_CHARS)

        fun encodeList(presets: List<PromptPreset>): String =
            json.encodeToString(presets.take(MAX_PRESETS))

        fun decodeList(raw: String?): List<PromptPreset> {
            if (raw.isNullOrBlank()) return emptyList()
            return runCatching {
                val parsed = json.decodeFromString<List<PromptPreset>>(raw)
                val seenIds = HashSet<String>(parsed.size)
                buildList {
                    for (item in parsed) {
                        if (size >= MAX_PRESETS) break
                        val id = item.id.trim()
                        val name = normalizeName(item.name)
                        val text = UserSettings.normalizeSystemInstruction(item.text)
                        if (id.isNotEmpty() && name.isNotEmpty() && text.isNotEmpty() && seenIds.add(id)) {
                            add(PromptPreset(id = id, name = name, text = text))
                        }
                    }
                }
            }.getOrDefault(emptyList())
        }

        /** Returns the saved preset whose normalized prompt matches [currentInstruction], if any. */
        fun findMatching(presets: List<PromptPreset>, currentInstruction: String): PromptPreset? {
            val normalized = UserSettings.normalizeSystemInstruction(currentInstruction)
            if (normalized.isEmpty()) return null
            return presets.firstOrNull {
                UserSettings.normalizeSystemInstruction(it.text) == normalized
            }
        }

        fun hasName(presets: List<PromptPreset>, name: String): Boolean {
            val norm = normalizeName(name)
            if (norm.isEmpty()) return false
            return presets.any { it.name.equals(norm, ignoreCase = true) }
        }

        /**
         * Saves or updates a preset (matched case-insensitively by [name]).
         * Returns `null` when [name]/[text] is blank or adding a new preset would
         * exceed [MAX_PRESETS].
         */
        fun upsert(
            presets: List<PromptPreset>,
            name: String,
            text: String,
            newId: () -> String = { UUID.randomUUID().toString() },
        ): List<PromptPreset>? {
            val normName = normalizeName(name)
            val normText = UserSettings.normalizeSystemInstruction(text)
            if (normName.isEmpty() || normText.isEmpty()) return null

            val existingIdx = presets.indexOfFirst { it.name.equals(normName, ignoreCase = true) }
            if (existingIdx >= 0) {
                return presets.toMutableList().apply {
                    val old = this[existingIdx]
                    this[existingIdx] = old.copy(name = normName, text = normText)
                }
            }
            if (presets.size >= MAX_PRESETS) return null
            return presets + PromptPreset(id = newId(), name = normName, text = normText)
        }

        fun remove(presets: List<PromptPreset>, id: String): List<PromptPreset> =
            presets.filterNot { it.id == id }
    }
}
