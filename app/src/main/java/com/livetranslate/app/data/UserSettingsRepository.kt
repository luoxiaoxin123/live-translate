package com.livetranslate.app.data

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.floatPreferencesKey
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

private val Context.dataStore: DataStore<Preferences> by preferencesDataStore(name = "user_settings")

class UserSettingsRepository(private val context: Context) {
    private object Keys {
        val endpoint = stringPreferencesKey("endpoint")
        val modelId = stringPreferencesKey("model_id")
        val modelMigratedToG4 = booleanPreferencesKey("model_migrated_to_g4")
        val targetLanguage = stringPreferencesKey("target_language")
        val systemInstruction = stringPreferencesKey("system_instruction")
        val promptPresets = stringPreferencesKey("prompt_presets")
        val voiceName = stringPreferencesKey("voice_name")
        val fontSizeSp = floatPreferencesKey("font_size_sp")
        val backgroundAlpha = floatPreferencesKey("background_alpha")
        val bilingual = booleanPreferencesKey("bilingual")
        val playTranslatedAudio = booleanPreferencesKey("play_translated_audio")
        val translatedVolume = floatPreferencesKey("translated_volume")
        val overlayX = intPreferencesKey("overlay_x")
        val overlayY = intPreferencesKey("overlay_y")
        val overlayWidthDp = intPreferencesKey("overlay_width_dp")
        val overlayHeightDp = intPreferencesKey("overlay_height_dp")
        val audioSourceMode = stringPreferencesKey("audio_source_mode")
    }

    val settings: Flow<UserSettings> = context.dataStore.data.map { prefs ->
        prefs.toSettings()
    }

    /**
     * One-time migration from `gemini-3.5-live-translate-preview` to
     * `gemini-4-live-translate`. Leaves custom model IDs untouched and marks
     * the migration done so manual edits afterwards stay intact.
     */
    suspend fun migrateIfNeeded() {
        context.dataStore.edit { prefs ->
            if (prefs[Keys.modelMigratedToG4] == true) return@edit
            val stored = prefs[Keys.modelId]
            val resolved = UserSettings.resolveModelId(stored, migratedToG4 = false)
            if (stored != null && stored.trim() != resolved) {
                prefs[Keys.modelId] = resolved
            }
            prefs[Keys.modelMigratedToG4] = true
        }
    }

    suspend fun update(transform: (UserSettings) -> UserSettings) {
        context.dataStore.edit { prefs ->
            val next = transform(prefs.toSettings())
            prefs[Keys.endpoint] = next.endpoint
            prefs[Keys.modelId] = next.modelId
            prefs[Keys.modelMigratedToG4] = true
            prefs[Keys.targetLanguage] = next.targetLanguageCode
            prefs[Keys.systemInstruction] = UserSettings.normalizeSystemInstruction(next.systemInstruction)
            prefs[Keys.promptPresets] = PromptPreset.encodeList(next.promptPresets)
            prefs[Keys.voiceName] = next.voiceName.trim()
            prefs[Keys.fontSizeSp] = next.fontSizeSp
            prefs[Keys.backgroundAlpha] = next.backgroundAlpha
            prefs[Keys.bilingual] = next.bilingual
            prefs[Keys.playTranslatedAudio] = next.playTranslatedAudio
            prefs[Keys.translatedVolume] = next.translatedVolume
            prefs[Keys.overlayX] = next.overlayX
            prefs[Keys.overlayY] = next.overlayY
            prefs[Keys.overlayWidthDp] = next.overlayWidthDp
            prefs[Keys.overlayHeightDp] = next.overlayHeightDp
            prefs[Keys.audioSourceMode] = next.audioSourceMode.name
        }
    }

    suspend fun resetSubtitleAppearance() {
        update {
            it.copy(
                fontSizeSp = UserSettings.Defaults.FONT_SIZE_SP,
                backgroundAlpha = UserSettings.Defaults.BACKGROUND_ALPHA,
                bilingual = UserSettings.Defaults.BILINGUAL,
            )
        }
    }

    private fun Preferences.toSettings(): UserSettings = UserSettings(
        endpoint = this[Keys.endpoint] ?: UserSettings.Defaults.ENDPOINT,
        modelId = UserSettings.resolveModelId(
            stored = this[Keys.modelId],
            migratedToG4 = this[Keys.modelMigratedToG4] ?: false,
        ),
        targetLanguageCode = SupportedLanguages.canonicalOrDefault(
            this[Keys.targetLanguage] ?: UserSettings.Defaults.TARGET_LANGUAGE,
        ),
        systemInstruction = UserSettings.normalizeSystemInstruction(
            this[Keys.systemInstruction] ?: UserSettings.Defaults.SYSTEM_INSTRUCTION,
        ),
        promptPresets = PromptPreset.decodeList(this[Keys.promptPresets]),
        voiceName = (this[Keys.voiceName] ?: UserSettings.Defaults.VOICE_NAME).trim(),
        fontSizeSp = this[Keys.fontSizeSp] ?: UserSettings.Defaults.FONT_SIZE_SP,
        backgroundAlpha = this[Keys.backgroundAlpha] ?: UserSettings.Defaults.BACKGROUND_ALPHA,
        bilingual = this[Keys.bilingual] ?: UserSettings.Defaults.BILINGUAL,
        playTranslatedAudio = this[Keys.playTranslatedAudio]
            ?: UserSettings.Defaults.PLAY_TRANSLATED_AUDIO,
        translatedVolume = this[Keys.translatedVolume] ?: UserSettings.Defaults.TRANSLATED_VOLUME,
        overlayX = this[Keys.overlayX] ?: UserSettings.Defaults.OVERLAY_X,
        overlayY = this[Keys.overlayY] ?: UserSettings.Defaults.OVERLAY_Y,
        overlayWidthDp = this[Keys.overlayWidthDp] ?: UserSettings.Defaults.OVERLAY_WIDTH_DP,
        overlayHeightDp = this[Keys.overlayHeightDp] ?: UserSettings.Defaults.OVERLAY_HEIGHT_DP,
        audioSourceMode = AudioSourceMode.fromStorage(this[Keys.audioSourceMode]),
    )
}
