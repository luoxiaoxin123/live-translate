package com.livetranslate.app.ui.settings

import android.app.Application
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.livetranslate.app.R
import com.livetranslate.app.data.ApiKeyStore
import com.livetranslate.app.data.SupportedLanguages
import com.livetranslate.app.data.UserSettings
import com.livetranslate.app.data.UserSettingsRepository
import com.livetranslate.app.live.LiveTranslateClient
import com.livetranslate.app.live.PrebuiltVoice
import com.livetranslate.app.live.VoiceCatalogClient
import com.livetranslate.app.live.VoicePreviewPlayer
import com.livetranslate.app.live.VoicePreviewState
import com.livetranslate.app.util.AppStrings
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.io.File

data class VoiceCatalogUiState(
    val voices: List<PrebuiltVoice> = VoiceCatalogClient.FEATURED_VOICES,
    val loading: Boolean = false,
    val fromRemote: Boolean = false,
    val fromCache: Boolean = false,
    val error: String? = null,
)

class SettingsViewModel(
    app: Application,
    private val settingsRepository: UserSettingsRepository,
    private val apiKeyStore: ApiKeyStore,
) : AndroidViewModel(app) {
    val settings: StateFlow<UserSettings> = settingsRepository.settings
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), UserSettings())

    private val initialKeys = apiKeyStore.getApiKeys().ifEmpty { listOf("") }
    private val _apiKeyFields = MutableStateFlow(
        initialKeys.map { TextFieldValue(it, TextRange(it.length)) },
    )
    val apiKeyFields: StateFlow<List<TextFieldValue>> = _apiKeyFields.asStateFlow()

    private val _testResult = MutableStateFlow<String?>(null)
    val testResult: StateFlow<String?> = _testResult.asStateFlow()

    private val _testing = MutableStateFlow(false)
    val testing: StateFlow<Boolean> = _testing.asStateFlow()

    private val voiceCacheFile = File(app.cacheDir, "voices_prebuilt_cache.json")
    private val voicePreviewPlayer = VoicePreviewPlayer(File(app.cacheDir, "voice_previews"))

    private val _voiceCatalog = MutableStateFlow(VoiceCatalogUiState())
    val voiceCatalog: StateFlow<VoiceCatalogUiState> = _voiceCatalog.asStateFlow()

    val voicePreviewState: StateFlow<VoicePreviewState> = voicePreviewPlayer.state

    private val _previewCacheRevision = MutableStateFlow(0)
    val previewCacheRevision: StateFlow<Int> = _previewCacheRevision.asStateFlow()

    private var lastLoadedEndpoint: String? = null

    fun updateApiKeyField(index: Int, value: TextFieldValue) {
        val list = _apiKeyFields.value.toMutableList()
        if (index in list.indices) {
            list[index] = value
            _apiKeyFields.value = list
        }
    }

    fun addApiKeyField() {
        val list = _apiKeyFields.value
        if (list.size >= ApiKeyStore.MAX_KEYS) return
        _apiKeyFields.value = list + TextFieldValue("")
    }

    fun removeApiKeyField(index: Int) {
        val list = _apiKeyFields.value.toMutableList()
        if (list.size <= 1) return
        if (index in 1 until list.size) {
            list.removeAt(index)
            _apiKeyFields.value = list
        }
    }

    fun saveApiKeys() {
        val keys = _apiKeyFields.value.map { it.text.trim() }.filter { it.isNotEmpty() }
        apiKeyStore.setApiKeys(keys)
        val next = keys.ifEmpty { listOf("") }.map { TextFieldValue(it, TextRange(it.length)) }
        _apiKeyFields.value = next
        _testResult.value = "✅"
    }

    fun update(transform: (UserSettings) -> UserSettings) {
        viewModelScope.launch { settingsRepository.update(transform) }
    }

    fun resetSubtitleAppearance() {
        viewModelScope.launch { settingsRepository.resetSubtitleAppearance() }
    }

    fun selectVoice(voiceName: String) {
        val cleaned = voiceName.trim()
        if (cleaned.isNotEmpty() && UserSettings.isUnsupportedCustomVoiceId(cleaned)) {
            return
        }
        update { it.copy(voiceName = cleaned) }
    }

    fun loadVoiceCatalog(forceRefresh: Boolean = false) {
        val current = _voiceCatalog.value
        val endpoint = settings.value.endpoint.trim().ifBlank { UserSettings.Defaults.ENDPOINT }
        if (current.loading) return
        if (!forceRefresh && current.fromRemote && lastLoadedEndpoint == endpoint) return

        val keys = resolveApiKeysForRequests()
        if (keys.isEmpty()) {
            _voiceCatalog.update {
                it.copy(
                    loading = false,
                    error = if (forceRefresh) AppStrings.get(R.string.voice_need_api_key) else null,
                )
            }
            return
        }

        viewModelScope.launch {
            _voiceCatalog.update { it.copy(loading = true, error = null) }
            val result = VoiceCatalogClient.loadPrebuiltVoices(
                wsEndpoint = endpoint,
                apiKeys = keys,
                cacheFile = voiceCacheFile,
                forceRefresh = forceRefresh,
                onKeyFailed = { failed -> apiKeyStore.failoverFrom(failed) },
            )
            result.fold(
                onSuccess = { loaded ->
                    lastLoadedEndpoint = endpoint
                    _voiceCatalog.value = VoiceCatalogUiState(
                        voices = loaded.voices,
                        loading = false,
                        fromRemote = loaded.fromRemote,
                        fromCache = loaded.fromCache,
                        error = null,
                    )
                },
                onFailure = { err ->
                    _voiceCatalog.update {
                        it.copy(
                            loading = false,
                            error = err.message ?: AppStrings.get(R.string.voice_catalog_error_generic),
                        )
                    }
                },
            )
        }
    }

    fun toggleVoicePreview(voiceId: String) {
        val s = settings.value
        val endpoint = s.endpoint.trim().ifBlank { UserSettings.Defaults.ENDPOINT }
        val targetLang = SupportedLanguages.canonicalOrDefault(s.targetLanguageCode)
        val keys = resolveApiKeysForRequests()
        voicePreviewPlayer.togglePreview(
            voiceId = voiceId,
            targetLanguageCode = targetLang,
            wsEndpoint = endpoint,
            apiKeys = keys,
            volume = s.translatedVolume,
            emptyKeyMessage = AppStrings.get(R.string.voice_need_api_key),
            unsupportedVoiceMessage = AppStrings.get(R.string.voice_custom_id_unsupported),
            onKeyFailed = { failed -> apiKeyStore.failoverFrom(failed) },
            onCached = { _previewCacheRevision.update { it + 1 } },
        )
    }

    fun stopVoicePreview() {
        voicePreviewPlayer.stop()
    }

    fun clearVoicePreviewError() {
        voicePreviewPlayer.clearError()
    }

    fun isVoicePreviewCached(voiceId: String, targetLanguageCode: String): Boolean {
        val targetLang = SupportedLanguages.canonicalOrDefault(targetLanguageCode)
        return voicePreviewPlayer.isCached(voiceId, targetLang)
    }

    private fun resolveApiKeysForRequests(): List<String> {
        val saved = apiKeyStore.getApiKeys()
        val drafts = _apiKeyFields.value.map { it.text.trim() }.filter { it.isNotEmpty() }
        if (drafts.isEmpty()) return orderedSavedKeys(saved)
        if (drafts != saved) return drafts.distinct()
        return orderedSavedKeys(saved)
    }

    private fun orderedSavedKeys(saved: List<String>): List<String> {
        if (saved.isEmpty()) return emptyList()
        val active = apiKeyStore.activeKey()
        val startIdx = saved.indexOf(active).takeIf { it >= 0 } ?: 0
        return apiKeyStore.keysFrom(startIdx)
    }

    override fun onCleared() {
        voicePreviewPlayer.release()
        super.onCleared()
    }

    fun testConnection() {
        viewModelScope.launch {
            _testing.value = true
            _testResult.value = AppStrings.get(R.string.settings_test_running)
            val s = settings.value
            // Persist drafts first
            val keys = _apiKeyFields.value.map { it.text.trim() }.filter { it.isNotEmpty() }
            if (keys.isEmpty()) {
                _testResult.value = AppStrings.get(R.string.settings_test_key_empty_fail)
                _testing.value = false
                return@launch
            }
            apiKeyStore.setApiKeys(keys)

            val endpoint = s.endpoint.trim().ifBlank { UserSettings.Defaults.ENDPOINT }
            val modelId = s.modelId.trim().ifBlank { UserSettings.Defaults.MODEL_ID }
            val targetLang = SupportedLanguages.canonicalOrDefault(s.targetLanguageCode)

            val lines = mutableListOf<String>()
            var okCount = 0
            for ((i, key) in keys.withIndex()) {
                val n = i + 1
                _testResult.value = AppStrings.get(R.string.settings_test_running_key, n, keys.size)
                if (key.length < 16) {
                    lines += AppStrings.get(R.string.settings_test_key_too_short, n)
                    continue
                }
                val client = LiveTranslateClient()
                val result = client.testConnection(
                    LiveTranslateClient.SessionConfig(
                        endpoint = endpoint,
                        apiKey = key,
                        modelId = modelId,
                        targetLanguageCode = targetLang,
                        systemInstruction = s.systemInstruction,
                        voiceName = s.voiceName.takeUnless(UserSettings::isUnsupportedCustomVoiceId).orEmpty(),
                    ),
                )
                client.destroy()
                if (result.isSuccess) {
                    okCount++
                    lines += AppStrings.get(R.string.settings_test_key_ok, n, result.getOrNull().orEmpty())
                } else {
                    lines += AppStrings.get(
                        R.string.settings_test_key_fail,
                        n,
                        result.exceptionOrNull()?.message.orEmpty(),
                    )
                }
            }

            _testResult.value = buildString {
                append(lines.joinToString("\n"))
                append('\n')
                when {
                    okCount == keys.size -> append(AppStrings.get(R.string.settings_test_all_ok, keys.size))
                    okCount > 0 -> append(AppStrings.get(R.string.settings_test_some_ok, okCount, keys.size))
                    else -> append(AppStrings.get(R.string.settings_test_hint))
                }
            }
            _testing.value = false
        }
    }
}

class SettingsViewModelFactory(
    private val app: Application,
    private val settingsRepository: UserSettingsRepository,
    private val apiKeyStore: ApiKeyStore,
) : ViewModelProvider.Factory {
    @Suppress("UNCHECKED_CAST")
    override fun <T : ViewModel> create(modelClass: Class<T>): T {
        return SettingsViewModel(app, settingsRepository, apiKeyStore) as T
    }
}
