package com.livetranslate.app.live

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Build
import android.util.Base64
import android.util.Log
import com.livetranslate.app.data.UserSettings
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

sealed class VoicePreviewState {
    data object Idle : VoicePreviewState()
    data class Loading(val voiceId: String) : VoicePreviewState()
    data class Playing(val voiceId: String) : VoicePreviewState()
    data class Error(val voiceId: String, val message: String) : VoicePreviewState()
}

data class VoiceSamplePrompt(
    val languageKey: String,
    val userPrompt: String,
)

/**
 * Short preview sentences spoken in the user's current target language so
 * voices are auditioned under realistic translation playback conditions.
 */
object VoicePreviewSamples {
    private val literalSentences: Map<String, String> = mapOf(
        "zh-hans" to "你好，这是实时翻译的预设音色试听效果。",
        "zh-hant" to "你好，這是即時翻譯的預設音色試聽效果。",
        "en" to "Hello, this is a preview of the translated voice.",
        "ja" to "こんにちは、こちらはリアルタイム翻訳の音声プレビューです。",
        "ko" to "안녕하세요, 실시간 번역 음성 미리듣기입니다.",
        "es" to "Hola, esta es una muestra de la voz de traducción en vivo.",
        "fr" to "Bonjour, voici un aperçu de la voix de traduction en direct.",
        "de" to "Hallo, dies ist eine Vorschau der Übersetzungsstimme.",
        "ru" to "Привет, это образец голоса для живого перевода.",
        "pt-br" to "Olá, esta é uma prévia da voz de tradução ao vivo.",
        "pt-pt" to "Olá, esta é uma pré-visualização da voz de tradução em direto.",
        "it" to "Ciao, questa è un'anteprima della voce di traduzione dal vivo.",
        "ar" to "مرحبًا، هذه معاينة لصوت الترجمة الفورية.",
        "hi" to "नमस्ते, यह लाइव अनुवाद की आवाज़ का पूर्वावलोकन है।",
        "th" to "สวัสดี นี่คือตัวอย่างเสียงสำหรับการแปลแบบเรียลไทม์",
        "vi" to "Xin chào, đây là bản nghe thử giọng dịch trực tiếp.",
        "id" to "Halo, ini adalah pratinjau suara terjemahan langsung.",
        "tr" to "Merhaba, bu canlı çeviri sesinin bir önizlemesidir.",
        "pl" to "Cześć, to jest próbka głosu tłumaczenia na żywo.",
        "nl" to "Hallo, dit is een voorbeeld van de vertaalstem.",
        "uk" to "Привіт, це приклад голосу для живого перекладу.",
    )

    fun forTargetLanguage(targetLanguageCode: String): VoiceSamplePrompt {
        val normalized = targetLanguageCode.trim().replace('_', '-').lowercase().ifEmpty { "en" }
        val exact = literalSentences[normalized]
            ?: literalSentences[normalized.substringBefore('-')]
        if (exact != null) {
            val key = if (normalized in literalSentences) normalized else normalized.substringBefore('-')
            return VoiceSamplePrompt(
                languageKey = key,
                userPrompt = "Read this exact sentence aloud once, naturally and clearly, with nothing before or after it: $exact",
            )
        }
        return VoiceSamplePrompt(
            languageKey = normalized,
            userPrompt = "Say one short, natural greeting (about 8 words) in BCP-47 language '$normalized' introducing yourself as a live translation voice preview. Say only that sentence.",
        )
    }
}

/** Minimal 16-bit LE mono PCM WAV codec for self-describing local preview cache files. */
object PcmWavCodec {
    private const val HEADER_SIZE = 44

    data class DecodedPcm(
        val sampleRate: Int,
        val pcm: ByteArray,
    )

    fun encode(pcm: ByteArray, sampleRate: Int): ByteArray {
        val dataSize = pcm.size
        val byteRate = sampleRate * 2
        val out = ByteArray(HEADER_SIZE + dataSize)
        val buf = ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN)
        buf.put('R'.code.toByte()).put('I'.code.toByte()).put('F'.code.toByte()).put('F'.code.toByte())
        buf.putInt(36 + dataSize)
        buf.put('W'.code.toByte()).put('A'.code.toByte()).put('V'.code.toByte()).put('E'.code.toByte())
        buf.put('f'.code.toByte()).put('m'.code.toByte()).put('t'.code.toByte()).put(' '.code.toByte())
        buf.putInt(16) // PCM fmt chunk size
        buf.putShort(1) // PCM format
        buf.putShort(1) // mono
        buf.putInt(sampleRate)
        buf.putInt(byteRate)
        buf.putShort(2) // block align
        buf.putShort(16) // bits per sample
        buf.put('d'.code.toByte()).put('a'.code.toByte()).put('t'.code.toByte()).put('a'.code.toByte())
        buf.putInt(dataSize)
        System.arraycopy(pcm, 0, out, HEADER_SIZE, dataSize)
        return out
    }

    fun decode(wav: ByteArray): DecodedPcm? {
        if (wav.size <= HEADER_SIZE) return null
        if (wav[0] != 'R'.code.toByte() || wav[1] != 'I'.code.toByte() ||
            wav[2] != 'F'.code.toByte() || wav[3] != 'F'.code.toByte() ||
            wav[8] != 'W'.code.toByte() || wav[9] != 'A'.code.toByte() ||
            wav[10] != 'V'.code.toByte() || wav[11] != 'E'.code.toByte()
        ) {
            return null
        }
        val buf = ByteBuffer.wrap(wav, 0, HEADER_SIZE).order(ByteOrder.LITTLE_ENDIAN)
        val format = buf.getShort(20).toInt()
        val channels = buf.getShort(22).toInt()
        val sampleRate = buf.getInt(24)
        val bitsPerSample = buf.getShort(34).toInt()
        if (format != 1 || channels != 1 || bitsPerSample != 16 || sampleRate !in 8_000..48_000) {
            return null
        }
        val declaredSize = buf.getInt(40).coerceIn(0, wav.size - HEADER_SIZE)
        if (declaredSize <= 0) return null
        return DecodedPcm(
            sampleRate = sampleRate,
            pcm = wav.copyOfRange(HEADER_SIZE, HEADER_SIZE + declaredSize),
        )
    }
}

/**
 * On-demand voice audition player ("Plan A") backed by `gemini-4-live` WebSocket
 * with local `.wav` disk caching.
 *
 * `gemini-4-live-translate` only accepts audio input, whereas `gemini-4-live`
 * accepts text prompts, shares the exact same 2,000+ preset voice catalog and
 * WebSocket endpoint, and runs free on the Gemini API Free Tier.
 */
class VoicePreviewPlayer(
    private val cacheDir: File,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val okHttp = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(0, TimeUnit.MILLISECONDS)
        .writeTimeout(15, TimeUnit.SECONDS)
        .build()

    private val _state = MutableStateFlow<VoicePreviewState>(VoicePreviewState.Idle)
    val state: StateFlow<VoicePreviewState> = _state.asStateFlow()

    private val activeTrack = AtomicReference<AudioTrack?>(null)
    private val activeSocket = AtomicReference<WebSocket?>(null)

    @Volatile
    private var activeJob: Job? = null

    fun isCached(voiceId: String, targetLanguageCode: String): Boolean {
        val sample = VoicePreviewSamples.forTargetLanguage(targetLanguageCode)
        val file = cacheFileFor(voiceId.trim(), sample.languageKey)
        return file.exists() && file.length() > 44
    }

    fun togglePreview(
        voiceId: String,
        targetLanguageCode: String,
        wsEndpoint: String,
        apiKeys: List<String>,
        volume: Float,
        emptyKeyMessage: String = "API key is empty",
        unsupportedVoiceMessage: String = "Custom voices (voice_ / voicekey_) are not supported by Live Translate",
        onKeyFailed: (String) -> Unit = {},
        onCached: () -> Unit = {},
    ) {
        val cleanedId = voiceId.trim()
        if (cleanedId.isEmpty()) return
        val current = _state.value
        if ((current is VoicePreviewState.Loading && current.voiceId.equals(cleanedId, true)) ||
            (current is VoicePreviewState.Playing && current.voiceId.equals(cleanedId, true))
        ) {
            stop()
            return
        }

        if (UserSettings.isUnsupportedCustomVoiceId(cleanedId)) {
            stop()
            _state.value = VoicePreviewState.Error(cleanedId, unsupportedVoiceMessage)
            return
        }

        stop()
        val effectiveVolume = if (volume <= 0.05f) 0.8f else volume.coerceIn(0.1f, 1.0f)
        val sample = VoicePreviewSamples.forTargetLanguage(targetLanguageCode)
        val cachedFile = cacheFileFor(cleanedId, sample.languageKey)

        activeJob = scope.launch {
            try {
                // Fast path: play locally cached WAV with zero network or token cost.
                if (cachedFile.exists()) {
                    val decoded = runCatching { PcmWavCodec.decode(cachedFile.readBytes()) }.getOrNull()
                    if (decoded != null) {
                        cachedFile.setLastModified(System.currentTimeMillis())
                        _state.value = VoicePreviewState.Playing(cleanedId)
                        playBufferedPcm(decoded.pcm, decoded.sampleRate, effectiveVolume)
                        if (isActive) _state.value = VoicePreviewState.Idle
                        return@launch
                    } else {
                        cachedFile.delete()
                    }
                }

                val keys = apiKeys.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
                if (keys.isEmpty()) {
                    _state.value = VoicePreviewState.Error(cleanedId, emptyKeyMessage)
                    return@launch
                }

                _state.value = VoicePreviewState.Loading(cleanedId)
                var lastError = "Preview failed"
                for (key in keys) {
                    val outcome = streamAndCachePreview(
                        voiceId = cleanedId,
                        sample = sample,
                        wsEndpoint = wsEndpoint,
                        apiKey = key,
                        volume = effectiveVolume,
                        cacheFile = cachedFile,
                    )
                    when (outcome) {
                        is StreamOutcome.Success -> {
                            onCached()
                            if (isActive) _state.value = VoicePreviewState.Idle
                            return@launch
                        }
                        is StreamOutcome.Failure -> {
                            lastError = outcome.message
                            if (LiveTranslateClient.isKeyError(outcome.message)) {
                                onKeyFailed(key)
                                continue
                            }
                            break
                        }
                    }
                }
                if (isActive) {
                    _state.value = VoicePreviewState.Error(cleanedId, lastError)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (t: Throwable) {
                Log.w(TAG, "voice preview failed for $cleanedId", t)
                if (isActive) {
                    _state.value = VoicePreviewState.Error(
                        cleanedId,
                        t.message ?: t.javaClass.simpleName,
                    )
                }
            } finally {
                closeSocket()
                releaseTrack()
            }
        }
    }

    fun clearError() {
        if (_state.value is VoicePreviewState.Error) {
            _state.value = VoicePreviewState.Idle
        }
    }

    fun stop() {
        activeJob?.cancel()
        activeJob = null
        closeSocket()
        releaseTrack()
        _state.value = VoicePreviewState.Idle
    }

    fun release() {
        stop()
        scope.cancel()
        runCatching { okHttp.dispatcher.executorService.shutdown() }
    }

    private sealed class StreamOutcome {
        data object Success : StreamOutcome()
        data class Failure(val message: String) : StreamOutcome()
    }

    private data class IncomingAudio(val pcm: ByteArray, val sampleRate: Int)

    private suspend fun streamAndCachePreview(
        voiceId: String,
        sample: VoiceSamplePrompt,
        wsEndpoint: String,
        apiKey: String,
        volume: Float,
        cacheFile: File,
    ): StreamOutcome {
        val url = GeminiEndpoint.buildWebSocketUrl(wsEndpoint, apiKey)
        val audioChannel = Channel<IncomingAudio>(capacity = Channel.UNLIMITED)
        val terminal = CompletableDeferred<String?>() // null = normal completion
        val closedByUs = AtomicBoolean(false)
        val recorded = ByteArrayOutputStream(DEFAULT_SAMPLE_RATE * 2 * 4)
        var recordedRate = DEFAULT_SAMPLE_RATE

        val request = Request.Builder().url(url).build()
        val ws = okHttp.newWebSocket(
            request,
            object : WebSocketListener() {
                override fun onOpen(webSocket: WebSocket, response: Response) {
                    val sent = webSocket.send(buildSetupMessage(voiceId))
                    if (!sent) {
                        terminal.complete("Failed to send setup")
                    }
                }

                override fun onMessage(webSocket: WebSocket, text: String) {
                    handlePreviewFrame(webSocket, text, sample, audioChannel, terminal)
                }

                override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                    handlePreviewFrame(webSocket, bytes.utf8(), sample, audioChannel, terminal)
                }

                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                    if (closedByUs.get()) return
                    val body = runCatching { response?.body?.string() }.getOrNull()
                    val code = response?.code
                    val msg = buildString {
                        append(t.message ?: t.javaClass.simpleName)
                        if (code != null) append(" (HTTP $code)")
                        if (!body.isNullOrBlank()) append(" · $body")
                    }
                    terminal.complete(msg)
                }

                override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                    if (!closedByUs.get() && !terminal.isCompleted) {
                        val detail = reason.ifBlank { "code $code" }
                        terminal.complete(detail)
                    }
                    webSocket.close(code, reason)
                }

                override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                    if (!closedByUs.get() && !terminal.isCompleted) {
                        val detail = reason.ifBlank { "code $code" }
                        terminal.complete(detail)
                    }
                }
            },
        )
        activeSocket.set(ws)

        var track: AudioTrack? = null
        var startedPlaying = false
        var totalFramesWritten = 0L

        return try {
            val completedInTime = withTimeoutOrNull(PREVIEW_TIMEOUT_MS) {
                // Close channel as soon as the WebSocket finishes so the loop drains cleanly.
                val waiter = launch {
                    terminal.await()
                    audioChannel.close()
                }
                try {
                    for (chunk in audioChannel) {
                        if (!isActive) throw CancellationException()
                        if (recorded.size() >= MAX_PREVIEW_PCM_BYTES) {
                            closedByUs.set(true)
                            terminal.complete(null)
                            break
                        }
                        val remainingCap = MAX_PREVIEW_PCM_BYTES - recorded.size()
                        val bytes = if (chunk.pcm.size > remainingCap) {
                            chunk.pcm.copyOf(remainingCap and 1.inv())
                        } else {
                            chunk.pcm
                        }
                        if (bytes.isEmpty()) continue
                        recordedRate = chunk.sampleRate
                        recorded.write(bytes)

                        if (track?.sampleRate != chunk.sampleRate) {
                            releaseTrack()
                            track = createTrack(chunk.sampleRate, volume)
                            totalFramesWritten = 0L
                        }
                        if (!startedPlaying) {
                            startedPlaying = true
                            _state.value = VoicePreviewState.Playing(voiceId)
                        }
                        track?.let { t ->
                            writeAll(t, bytes)
                            totalFramesWritten += bytes.size / 2
                        }
                    }
                } finally {
                    waiter.cancel()
                }
                true
            } != null

            closedByUs.set(true)
            closeSocket()

            val err = if (terminal.isCompleted) terminal.await() else null
            val pcmBytes = recorded.toByteArray()
            if (!completedInTime && pcmBytes.isEmpty()) {
                return StreamOutcome.Failure("Timed out after ${PREVIEW_TIMEOUT_MS / 1000}s")
            }
            if (pcmBytes.isEmpty()) {
                return StreamOutcome.Failure(err ?: "No audio returned for voice \"$voiceId\"")
            }

            // Cache only complete, error-free previews so partial clips aren't pinned.
            if (completedInTime && err == null) {
                writeWavToCache(cacheFile, pcmBytes, recordedRate)
            }

            track?.let { t ->
                drainTrack(t, totalFramesWritten, recordedRate)
            }
            if (err != null && !startedPlaying) {
                StreamOutcome.Failure(err)
            } else {
                StreamOutcome.Success
            }
        } catch (e: CancellationException) {
            closedByUs.set(true)
            throw e
        } catch (t: Throwable) {
            closedByUs.set(true)
            val pcmBytes = recorded.toByteArray()
            if (startedPlaying && pcmBytes.isNotEmpty()) {
                StreamOutcome.Success
            } else {
                StreamOutcome.Failure(t.message ?: "Preview failed")
            }
        } finally {
            closedByUs.set(true)
            closeSocket()
            releaseTrack()
        }
    }

    private fun handlePreviewFrame(
        ws: WebSocket,
        text: String,
        sample: VoiceSamplePrompt,
        audioChannel: Channel<IncomingAudio>,
        terminal: CompletableDeferred<String?>,
    ) {
        if (text.isBlank()) return
        try {
            val root = json.parseToJsonElement(text) as? JsonObject ?: return
            if ("setupComplete" in root || "setup_complete" in root) {
                val sent = ws.send(buildPromptMessage(sample))
                if (!sent) terminal.complete("Failed to send preview prompt")
                return
            }
            val errObj = root["error"] as? JsonObject
            if (errObj != null) {
                val status = (errObj["status"] as? JsonPrimitive)?.contentOrNull.orEmpty()
                val msg = (errObj["message"] as? JsonPrimitive)?.contentOrNull.orEmpty()
                terminal.complete(listOf(status, msg).filter { it.isNotBlank() }.joinToString(": ").ifBlank { errObj.toString() })
                return
            }

            val serverContent = (root["serverContent"] ?: root["server_content"]) as? JsonObject
                ?: return
            val modelTurn = (serverContent["modelTurn"] ?: serverContent["model_turn"]) as? JsonObject
            val parts = modelTurn?.get("parts") as? JsonArray
            if (parts != null) {
                for (el in parts) {
                    val part = el as? JsonObject ?: continue
                    val inline = (part["inlineData"] ?: part["inline_data"]) as? JsonObject ?: continue
                    val b64 = (inline["data"] as? JsonPrimitive)?.contentOrNull.orEmpty()
                    if (b64.isBlank()) continue
                    val mime = ((inline["mimeType"] ?: inline["mime_type"]) as? JsonPrimitive)?.contentOrNull
                    val rate = parseSampleRate(mime) ?: DEFAULT_SAMPLE_RATE
                    val pcm = Base64.decode(b64, Base64.DEFAULT)
                    if (pcm.isNotEmpty()) {
                        audioChannel.trySend(IncomingAudio(pcm, rate))
                    }
                }
            }

            val turnComplete = ((serverContent["turnComplete"] ?: serverContent["turn_complete"]) as? JsonPrimitive)
                ?.booleanOrNull == true
            val genComplete = ((serverContent["generationComplete"] ?: serverContent["generation_complete"]) as? JsonPrimitive)
                ?.booleanOrNull == true
            if (turnComplete || genComplete) {
                terminal.complete(null)
            }
        } catch (e: Exception) {
            Log.w(TAG, "preview frame parse error: ${e.message}")
        }
    }

    private suspend fun playBufferedPcm(pcm: ByteArray, sampleRate: Int, volume: Float) {
        val track = createTrack(sampleRate, volume) ?: throw IllegalStateException("AudioTrack init failed")
        val chunkBytes = 4096
        var offset = 0
        while (offset < pcm.size) {
            currentCoroutineContext().ensureActive()
            val len = minOf(chunkBytes, pcm.size - offset)
            val slice = pcm.copyOfRange(offset, offset + len)
            writeAll(track, slice)
            offset += len
        }
        drainTrack(track, (pcm.size / 2).toLong(), sampleRate)
    }

    private fun createTrack(sampleRate: Int, volume: Float): AudioTrack? {
        val minBuf = AudioTrack.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuf <= 0) return null
        val bufferSize = (minBuf * 3).coerceAtLeast(sampleRate / 2)
        val attrs = AudioAttributes.Builder()
            // Match TranslatedAudioPlayer so preview audio cannot loop into an active capture session.
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    setAllowedCapturePolicy(AudioAttributes.ALLOW_CAPTURE_BY_NONE)
                }
            }
            .build()
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(sampleRate)
            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
            .build()
        val track = AudioTrack.Builder()
            .setAudioAttributes(attrs)
            .setAudioFormat(format)
            .setBufferSizeInBytes(bufferSize)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        if (track.state != AudioTrack.STATE_INITIALIZED) {
            runCatching { track.release() }
            return null
        }
        track.setVolume(volume.coerceIn(0f, 1f))
        track.play()
        activeTrack.set(track)
        return track
    }

    private fun writeAll(track: AudioTrack, data: ByteArray) {
        var offset = 0
        while (offset < data.size) {
            if (Thread.currentThread().isInterrupted || activeTrack.get() !== track) {
                throw CancellationException()
            }
            val written = runCatching {
                track.write(data, offset, data.size - offset, AudioTrack.WRITE_BLOCKING)
            }.getOrDefault(-1)
            if (written <= 0) break
            offset += written
        }
    }

    private suspend fun drainTrack(track: AudioTrack, totalFrames: Long, sampleRate: Int) {
        if (totalFrames <= 0 || sampleRate <= 0) return
        runCatching { track.stop() }
        val maxWaitMs = ((totalFrames * 1000L) / sampleRate).coerceAtLeast(200L) + 400L
        val deadline = System.currentTimeMillis() + maxWaitMs
        while (System.currentTimeMillis() < deadline) {
            val played = runCatching { track.playbackHeadPosition.toLong() and 0xFFFFFFFFL }
                .getOrDefault(totalFrames)
            if (played >= totalFrames) break
            delay(40)
        }
    }

    private fun closeSocket() {
        val ws = activeSocket.getAndSet(null) ?: return
        runCatching { ws.close(1000, "preview done") }
        runCatching { ws.cancel() }
    }

    private fun releaseTrack() {
        val t = activeTrack.getAndSet(null) ?: return
        runCatching {
            t.pause()
            t.flush()
            t.release()
        }
    }

    private fun cacheFileFor(voiceId: String, languageKey: String): File {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("$CACHE_VERSION|${voiceId.lowercase()}|${languageKey.lowercase()}".toByteArray())
            .joinToString("") { "%02x".format(it) }
            .take(24)
        return File(cacheDir, "vp_$digest.wav")
    }

    private fun writeWavToCache(file: File, pcm: ByteArray, sampleRate: Int) {
        runCatching {
            cacheDir.mkdirs()
            val wav = PcmWavCodec.encode(pcm, sampleRate)
            val tmp = File(cacheDir, "${file.name}.tmp")
            tmp.writeBytes(wav)
            if (!tmp.renameTo(file)) {
                file.writeBytes(wav)
                tmp.delete()
            }
            pruneCache()
        }
    }

    private fun pruneCache() {
        val files = cacheDir.listFiles { f -> f.isFile && f.name.endsWith(".wav") } ?: return
        if (files.size <= MAX_CACHE_FILES && files.sumOf { it.length() } <= MAX_CACHE_BYTES) return
        val sorted = files.sortedBy { it.lastModified() }
        var count = sorted.size
        var totalBytes = sorted.sumOf { it.length() }
        for (f in sorted) {
            if (count <= MAX_CACHE_FILES && totalBytes <= MAX_CACHE_BYTES) break
            val len = f.length()
            if (f.delete()) {
                count--
                totalBytes -= len
            }
        }
    }

    private fun parseSampleRate(mimeType: String?): Int? {
        if (mimeType.isNullOrBlank()) return null
        val match = Regex("rate=(\\d+)").find(mimeType) ?: return null
        return match.groupValues[1].toIntOrNull()?.takeIf { it in 8_000..48_000 }
    }

    companion object {
        private const val TAG = "VoicePreviewPlayer"
        const val PREVIEW_MODEL_ID = "gemini-4-live"
        private const val DEFAULT_SAMPLE_RATE = 24_000
        private const val MAX_PREVIEW_PCM_BYTES = DEFAULT_SAMPLE_RATE * 2 * 12 // ~12 s safety cap
        private const val PREVIEW_TIMEOUT_MS = 25_000L
        private const val CACHE_VERSION = "v1"
        private const val MAX_CACHE_FILES = 36
        private const val MAX_CACHE_BYTES = 8L * 1024L * 1024L

        private val json = Json { ignoreUnknownKeys = true }

        fun buildSetupMessage(voiceName: String): String = buildJsonObject {
            putJsonObject("setup") {
                put("model", "models/$PREVIEW_MODEL_ID")
                putJsonObject("generationConfig") {
                    putJsonArray("responseModalities") { add("AUDIO") }
                    putJsonObject("speechConfig") {
                        putJsonObject("voiceConfig") {
                            putJsonObject("prebuiltVoiceConfig") {
                                put("voiceName", voiceName.trim())
                            }
                        }
                    }
                }
                putJsonObject("systemInstruction") {
                    putJsonArray("parts") {
                        add(
                            buildJsonObject {
                                put(
                                    "text",
                                    "You are a voice preview narrator. Read the requested short sentence aloud once, naturally and clearly, with no extra commentary or preface.",
                                )
                            },
                        )
                    }
                }
            }
        }.toString()

        fun buildPromptMessage(sample: VoiceSamplePrompt): String = buildJsonObject {
            putJsonObject("clientContent") {
                putJsonArray("turns") {
                    add(
                        buildJsonObject {
                            put("role", "user")
                            putJsonArray("parts") {
                                add(buildJsonObject { put("text", sample.userPrompt) })
                            }
                        },
                    )
                }
                put("turnComplete", true)
            }
        }.toString()
    }
}
