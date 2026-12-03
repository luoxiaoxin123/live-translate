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
        val targetLanguage = stringPreferencesKey("target_language")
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
        val translationProvider = stringPreferencesKey("translation_provider")
        val doubaoSourceLanguage = stringPreferencesKey("doubao_source_language")
        val doubaoTargetLanguage = stringPreferencesKey("doubao_target_language")
        val doubaoVoice = stringPreferencesKey("doubao_voice")
        val doubaoAppId = stringPreferencesKey("doubao_app_id")
        val qwenWorkspaceId = stringPreferencesKey("qwen_workspace_id")
        val qwenTargetLanguage = stringPreferencesKey("qwen_target_language")
        val qwenAudioModel = stringPreferencesKey("qwen_audio_model")
    }

    val settings: Flow<UserSettings> = context.dataStore.data.map { prefs ->
        prefs.toSettings()
    }

    suspend fun update(transform: (UserSettings) -> UserSettings) {
        context.dataStore.edit { prefs ->
            val next = transform(prefs.toSettings())
            prefs[Keys.endpoint] = next.endpoint
            prefs[Keys.modelId] = next.modelId
            prefs[Keys.targetLanguage] = next.targetLanguageCode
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
            prefs[Keys.translationProvider] = next.translationProvider.name
            prefs[Keys.doubaoSourceLanguage] = next.doubaoSourceLanguage
            prefs[Keys.doubaoTargetLanguage] = next.doubaoTargetLanguage
            prefs[Keys.doubaoVoice] = next.doubaoVoice
            prefs[Keys.doubaoAppId] = next.doubaoAppId
            prefs[Keys.qwenWorkspaceId] = next.qwenWorkspaceId
            prefs[Keys.qwenTargetLanguage] = next.qwenTargetLanguage
            prefs[Keys.qwenAudioModel] = next.qwenAudioModel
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
        modelId = this[Keys.modelId] ?: UserSettings.Defaults.MODEL_ID,
        targetLanguageCode = SupportedLanguages.canonicalOrDefault(
            this[Keys.targetLanguage] ?: UserSettings.Defaults.TARGET_LANGUAGE,
        ),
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
        translationProvider = TranslationProvider.fromStorage(this[Keys.translationProvider]),
        doubaoSourceLanguage = this[Keys.doubaoSourceLanguage]
            ?: UserSettings.Defaults.DOUBAO_SOURCE_LANGUAGE,
        doubaoTargetLanguage = this[Keys.doubaoTargetLanguage]
            ?: UserSettings.Defaults.DOUBAO_TARGET_LANGUAGE,
        doubaoVoice = this[Keys.doubaoVoice] ?: UserSettings.Defaults.DOUBAO_VOICE,
        doubaoAppId = this[Keys.doubaoAppId] ?: UserSettings.Defaults.DOUBAO_APP_ID,
        qwenWorkspaceId = this[Keys.qwenWorkspaceId] ?: UserSettings.Defaults.QWEN_WORKSPACE_ID,
        qwenTargetLanguage = this[Keys.qwenTargetLanguage]
            ?: UserSettings.Defaults.QWEN_TARGET_LANGUAGE,
        qwenAudioModel = this[Keys.qwenAudioModel]
            ?: UserSettings.Defaults.QWEN_AUDIO_MODEL_FLASH,
    )
}
