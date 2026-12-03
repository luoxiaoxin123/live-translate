package com.livetranslate.app.live

import android.util.Base64
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import org.json.JSONArray
import org.json.JSONObject
import com.livetranslate.app.R
import com.livetranslate.app.data.TranslationProvider
import com.livetranslate.app.util.AppStrings
import data.speech.ast.AstService
import data.speech.common.Rpcmeta
import data.speech.event.Events
import data.speech.understanding.AuBase
import java.util.UUID
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Gemini Live Translate WebSocket client.
 *
 * Wire format aligned with:
 * - https://ai.google.dev/gemini-api/docs/live-api/live-translate
 * - google-genai Python SDK `_LiveConnectParameters_to_mldev` converter
 *
 * Live Translation has no source-language field (unlike Live Agent). Only
 * `targetLanguageCode` and `echoTargetLanguage` are sent. Input language is
 * auto-detected; when it already matches the target, `echoTargetLanguage=true`
 * parrots the original instead of staying silent.
 *
 * Correct setup shape (AI Studio / mldev):
 * ```
 * {
 *   "setup": {
 *     "model": "models/gemini-3.5-live-translate-preview",
 *     "generationConfig": {
 *       "responseModalities": ["AUDIO"],
 *       "translationConfig": {
 *         "targetLanguageCode": "zh-Hans",
 *         "echoTargetLanguage": true
 *       }
 *     },
 *     "inputAudioTranscription": {},
 *     "outputAudioTranscription": {}
 *   }
 * }
 * ```
 */
class LiveTranslateClient {
    private val client = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(0, TimeUnit.MILLISECONDS)
        .writeTimeout(20, TimeUnit.SECONDS)
        .pingInterval(15, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    @Volatile
    private var webSocket: WebSocket? = null

    /** True while the active connection speaks the Volcengine (Doubao) AST protocol. */
    @Volatile
    private var isDoubao = false

    /** True while the active connection speaks the Alibaba Qwen realtime protocol. */
    @Volatile
    private var isQwen = false

    /** True when the active Qwen connection is the Qwen-Audio chat (prompt-driven) variant. */
    @Volatile
    private var qwenIsAudioConv = false

    /** Session id for the active Doubao connection; null for Gemini. */
    @Volatile
    private var doubaoSessionId: String? = null

    /** Accumulated source/translation text for the current Doubao subtitle line. */
    private val doubaoSourceSeen = StringBuilder()
    private val doubaoTranslationSeen = StringBuilder()

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** Gate for live audio: true only while the current connection can take it. */
    private val setupComplete = AtomicBoolean(false)
    /** The current connection reached setupComplete (stays true once it closes). */
    private val connectionWasReady = AtomicBoolean(false)
    private val intentionalClose = AtomicBoolean(false)

    /**
     * Audio captured while no connection is ready (rotation / reconnect),
     * replayed after the next setupComplete. Guarded by [pendingLock], which
     * also orders the replay ahead of live chunks.
     */
    private val pendingLock = Any()
    private val pendingAudio = PendingAudioBuffer(
        maxBytes = MAX_PENDING_AUDIO_MS * BYTES_PER_MS_16K,
        maxFrameBytes = REPLAY_FRAME_MS * BYTES_PER_MS_16K,
    )

    /**
     * Latest session-resumption handle from the server. Non-null once the
     * session is resumable; pass it as [SessionConfig.resumptionHandle] on
     * reconnect to continue the same session on a new connection.
     */
    @Volatile
    var lastResumptionHandle: String? = null
        private set

    /** Drop a handle the server rejected so the next connect starts a new session. */
    fun forgetResumptionHandle() {
        lastResumptionHandle = null
    }

    private val _connectionState = MutableStateFlow<ConnectionState>(ConnectionState.Idle)
    val connectionState: StateFlow<ConnectionState> = _connectionState.asStateFlow()

    /**
     * Text/control events (transcripts, errors, goAway). SUSPEND overflow means
     * a slow collector delays the producer instead of dropping transcript text.
     */
    private val _events = MutableSharedFlow<LiveEvent>(
        replay = 0,
        extraBufferCapacity = 256,
        onBufferOverflow = BufferOverflow.SUSPEND,
    )
    val events: SharedFlow<LiveEvent> = _events.asSharedFlow()

    /**
     * High-rate audio chunks on their own flow. Dropping these under pressure
     * only blips the translated voice; transcript text on [events] is never lost.
     */
    private val _audioChunks = MutableSharedFlow<LiveEvent.AudioChunk>(
        replay = 0,
        extraBufferCapacity = 128,
        onBufferOverflow = BufferOverflow.DROP_OLDEST,
    )
    val audioChunks: SharedFlow<LiveEvent.AudioChunk> = _audioChunks.asSharedFlow()

    data class SessionConfig(
        val endpoint: String,
        val apiKey: String,
        val modelId: String,
        val targetLanguageCode: String,
        val echoTargetLanguage: Boolean = true,
        /** Server-issued handle; non-null reconnects into the previous session. */
        val resumptionHandle: String? = null,
        val provider: TranslationProvider = TranslationProvider.GEMINI,
        val doubaoSourceLanguage: String = "en",
        val doubaoTargetLanguage: String = "zh",
        val doubaoVoice: String = "zh_female_vv_uranus_bigtts",
        val doubaoAppId: String = "",
        val doubaoResourceId: String = "volc.service_type.10053",
        val doubaoEndpoint: String = "wss://openspeech.bytedance.com/api/v4/ast/v2/translate",
        val qwenWorkspaceId: String = "",
        val qwenTargetLanguage: String = "zh",
        val qwenModelId: String = "qwen3.8-livetranslate-flash-realtime",
        val qwenAudioModel: String = "qwen-audio-3.1-realtime-flash",
    )

    sealed class ConnectionState {
        data object Idle : ConnectionState()
        data object Connecting : ConnectionState()
        data object Ready : ConnectionState()
        data class Failed(val message: String) : ConnectionState()
        data object Closed : ConnectionState()
    }

    sealed class LiveEvent {
        data class InputTranscript(val text: String, val languageCode: String? = null) : LiveEvent()
        data class OutputTranscript(val text: String, val languageCode: String? = null) : LiveEvent()
        data class AudioChunk(val pcm: ByteArray, val mimeType: String?) : LiveEvent() {
            override fun equals(other: Any?): Boolean = this === other
            override fun hashCode(): Int = pcm.contentHashCode()
        }
        data class Error(val message: String) : LiveEvent()
        data object SetupComplete : LiveEvent()
        data class Debug(val message: String) : LiveEvent()

        /** Server will terminate this connection soon; reconnect to continue. */
        data class GoAway(val timeLeftMs: Long?) : LiveEvent()
    }

    fun connect(config: SessionConfig) {
        // Best-effort graceful close of a previous Doubao session before replacing it.
        val oldWs = webSocket
        val oldSession = doubaoSessionId
        if (isDoubao && oldWs != null && oldSession != null) {
            runCatching { oldWs.send(ByteString.of(*buildDoubaoFinish(oldSession))) }
        }
        closeInternal(intentional = true, notify = false)
        intentionalClose.set(false)
        setupComplete.set(false)
        connectionWasReady.set(false)
        _connectionState.value = ConnectionState.Connecting

        val key = config.apiKey.trim()
        if (key.isBlank()) {
            fail(AppStrings.get(R.string.client_error_api_key_empty))
            return
        }
        val endpoint = if (config.provider == TranslationProvider.DOUBAO) {
            config.doubaoEndpoint
        } else {
            config.endpoint
        }
        // Qwen builds its URL from the workspace id, so an empty `endpoint` is fine.
        if (config.provider != TranslationProvider.QWEN &&
            config.provider != TranslationProvider.QWEN_AUDIO &&
            endpoint.trim().isBlank()
        ) {
            fail(AppStrings.get(R.string.client_error_endpoint_empty))
            return
        }

        if (config.provider == TranslationProvider.DOUBAO) {
            connectDoubao(config, key)
            return
        }
        if (config.provider == TranslationProvider.QWEN ||
            config.provider == TranslationProvider.QWEN_AUDIO
        ) {
            connectQwen(config, key)
            return
        }

        val url = buildUrl(config.endpoint, key)
        Log.i(TAG, "Connecting (key redacted): ${redactUrl(url)}")
        emitDebug("连接中… ${redactUrl(url)}")

        // Do NOT set Content-Type on the WS handshake — some stacks mishandle it.
        val request = Request.Builder().url(url).build()

        webSocket = client.newWebSocket(
            request,
            object : WebSocketListener() {
                /** A reconnect replaces the socket; ignore stale callbacks. */
                private fun isStale(ws: WebSocket): Boolean = ws !== this@LiveTranslateClient.webSocket

                override fun onOpen(webSocket: WebSocket, response: Response) {
                    if (isStale(webSocket)) return
                    Log.i(TAG, "WebSocket open code=${response.code}")
                    emitDebug("WebSocket 已打开，发送 setup…")
                    val setup = buildSetupMessage(config)
                    Log.i(TAG, "setup payload: $setup")
                    val ok = webSocket.send(setup)
                    if (!ok) {
                        fail(AppStrings.get(R.string.client_error_send_setup))
                    }
                }

                override fun onMessage(webSocket: WebSocket, text: String) {
                    if (isStale(webSocket)) return
                    handleMessage(text)
                }

                override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                    if (isStale(webSocket)) return
                    // Server may send binary JSON frames.
                    handleMessage(bytes.utf8())
                }

                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                    if (isStale(webSocket)) return
                    if (intentionalClose.get()) return
                    val body = runCatching { response?.body?.string() }.getOrNull()
                    val code = response?.code
                    val msg = buildString {
                        append(t.message ?: t.javaClass.simpleName)
                        if (code != null) append(" (HTTP $code)")
                        if (!body.isNullOrBlank()) append(" · $body")
                    }
                    Log.e(TAG, "WebSocket failure: $msg", t)
                    fail(msg)
                }

                override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                    if (isStale(webSocket)) return
                    Log.i(TAG, "WebSocket closing: $code $reason")
                    // Start buffering audio for the next connection.
                    setupComplete.set(false)
                    if (!intentionalClose.get() && !connectionWasReady.get()) {
                        fail(
                            AppStrings.get(
                                R.string.client_error_closed_before_setup,
                                code,
                                reason.ifBlank { "(no reason)" },
                            ),
                        )
                    }
                    webSocket.close(code, reason)
                }

                override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                    if (isStale(webSocket)) return
                    Log.i(TAG, "WebSocket closed: $code $reason")
                    if (intentionalClose.get()) {
                        _connectionState.value = ConnectionState.Idle
                        return
                    }
                    if (!connectionWasReady.get() && _connectionState.value !is ConnectionState.Failed) {
                        fail(
                            AppStrings.get(
                                R.string.client_error_closed,
                                code,
                                reason.ifBlank { "(no reason)" },
                            ),
                        )
                    } else if (_connectionState.value !is ConnectionState.Failed) {
                        _connectionState.value = ConnectionState.Closed
                    }
                }
            },
        )
    }

    /**
     * Volcengine (Doubao) AST v2 connection: binary Protobuf over WebSocket.
     * Endpoint/headers per the public sample; audio in (raw wav/16k/16bit/mono)
     * and audio out (pcm/16k, matching the app's PCM16 player) are 80ms/2.5KB
     * frames driven by the same [sendPcm16le] entry point.
     */
    private fun connectDoubao(config: SessionConfig, key: String) {
        isDoubao = true
        doubaoSourceSeen.setLength(0)
        doubaoTranslationSeen.setLength(0)
        val sessionId = UUID.randomUUID().toString()
        doubaoSessionId = sessionId

        emitDebug("连接中… ${config.doubaoEndpoint}")

        val requestBuilder = Request.Builder().url(config.doubaoEndpoint.trim())
        val appId = config.doubaoAppId.trim()
        if (appId.isNotBlank()) {
            // Legacy console: App ID + access key.
            requestBuilder.addHeader("X-Api-App-Id", appId)
            requestBuilder.addHeader("X-Api-Access-Key", key)
        } else {
            // New console: API key.
            requestBuilder.addHeader("X-Api-Key", key)
        }
        requestBuilder.addHeader("X-Api-Resource-Id", config.doubaoResourceId)
        requestBuilder.addHeader("X-Api-Connect-Id", UUID.randomUUID().toString())
        // No Content-Type on the WS handshake.
        val request = requestBuilder.build()

        webSocket = client.newWebSocket(
            request,
            object : WebSocketListener() {
                private fun isStale(ws: WebSocket): Boolean = ws !== this@LiveTranslateClient.webSocket

                override fun onOpen(webSocket: WebSocket, response: Response) {
                    if (isStale(webSocket)) return
                    Log.i(TAG, "Doubao WebSocket open code=${response.code}")
                    emitDebug("豆包 WebSocket 已打开，发送 StartSession…")
                    val bytes = buildDoubaoStartSession(config, sessionId)
                    val ok = webSocket.send(ByteString.of(*bytes))
                    if (!ok) {
                        fail(AppStrings.get(R.string.client_error_send_setup))
                    }
                }

                override fun onMessage(webSocket: WebSocket, text: String) {
                    if (isStale(webSocket)) return
                    emitDebug("豆包非二进制帧: ${text.take(200)}")
                }

                override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                    if (isStale(webSocket)) return
                    handleDoubaoMessage(bytes)
                }

                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                    if (isStale(webSocket)) return
                    if (intentionalClose.get()) return
                    val body = runCatching { response?.body?.string() }.getOrNull()
                    val code = response?.code
                    val msg = buildString {
                        append(t.message ?: t.javaClass.simpleName)
                        if (code != null) append(" (HTTP $code)")
                        if (!body.isNullOrBlank()) append(" · $body")
                    }
                    Log.e(TAG, "Doubao WebSocket failure: $msg", t)
                    fail(msg)
                }

                override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                    if (isStale(webSocket)) return
                    Log.i(TAG, "Doubao WebSocket closing: $code $reason")
                    setupComplete.set(false)
                    if (!intentionalClose.get() && !connectionWasReady.get()) {
                        fail(
                            AppStrings.get(
                                R.string.client_error_closed_before_setup,
                                code,
                                reason.ifBlank { "(no reason)" },
                            ),
                        )
                    }
                    webSocket.close(code, reason)
                }

                override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                    if (isStale(webSocket)) return
                    Log.i(TAG, "Doubao WebSocket closed: $code $reason")
                    if (intentionalClose.get()) {
                        _connectionState.value = ConnectionState.Idle
                        return
                    }
                    if (!connectionWasReady.get() && _connectionState.value !is ConnectionState.Failed) {
                        fail(
                            AppStrings.get(
                                R.string.client_error_closed,
                                code,
                                reason.ifBlank { "(no reason)" },
                            ),
                        )
                    } else if (_connectionState.value !is ConnectionState.Failed) {
                        _connectionState.value = ConnectionState.Closed
                    }
                }
            },
        )
    }

    private fun buildDoubaoStartSession(config: SessionConfig, sessionId: String): ByteArray {
        val sourceAudio = AuBase.Audio.newBuilder()
            .setFormat("wav")
            .setCodec("raw")
            .setRate(16_000)
            .setBits(16)
            .setChannel(1)
            .build()
        val targetAudio = AuBase.Audio.newBuilder()
            .setFormat("pcm")
            .setRate(16_000)
            .build()
        val reqParams = AstService.ReqParams.newBuilder()
            .setMode("s2s")
            .setSourceLanguage(config.doubaoSourceLanguage.trim().ifBlank { "en" })
            .setTargetLanguage(config.doubaoTargetLanguage.trim().ifBlank { "zh" })
            .apply {
                if (config.doubaoVoice.isNotBlank()) setSpeakerId(config.doubaoVoice)
            }
            .build()
        return AstService.TranslateRequest.newBuilder()
            .setRequestMeta(Rpcmeta.RequestMeta.newBuilder().setSessionID(sessionId))
            .setEvent(Events.Type.StartSession)
            .setSourceAudio(sourceAudio)
            .setTargetAudio(targetAudio)
            .setRequest(reqParams)
            .build()
            .toByteArray()
    }

    private fun buildDoubaoFinish(sessionId: String): ByteArray =
        AstService.TranslateRequest.newBuilder()
            .setRequestMeta(Rpcmeta.RequestMeta.newBuilder().setSessionID(sessionId))
            .setEvent(Events.Type.FinishSession)
            .build()
            .toByteArray()

    /**
     * Emit only the new part of a subtitle line. Handles both server semantics:
     * incremental chunks (`text` extends what we already saw) and full
     * re-sends (`text` == accumulated, or a rewrite → emit the whole new text).
     */
    private fun emitDoubaoDelta(text: String, isSource: Boolean) {
        if (text.isEmpty()) return
        val seen = if (isSource) doubaoSourceSeen else doubaoTranslationSeen
        val delta = when {
            text == seen.toString() -> ""
            text.startsWith(seen.toString()) -> text.substring(seen.length)
            else -> text
        }
        if (delta.isEmpty()) return
        seen.append(delta)
        emitEvent(
            if (isSource) LiveEvent.InputTranscript(delta) else LiveEvent.OutputTranscript(delta),
        )
    }

    private fun handleDoubaoMessage(bytes: ByteString) {
        try {
            val resp = AstService.TranslateResponse.parseFrom(bytes.toByteArray())
            val event = resp.eventValue
            Log.d(TAG, "← doubao event=$event")
            when (event) {
                Events.Type.SessionStarted_VALUE -> {
                    completeSetup()
                    _connectionState.value = ConnectionState.Ready
                    if (!_events.tryEmit(LiveEvent.SetupComplete)) {
                        scope.launch { _events.emit(LiveEvent.SetupComplete) }
                    }
                }
                Events.Type.SourceSubtitleStart_VALUE -> {
                    doubaoSourceSeen.setLength(0)
                }
                Events.Type.SourceSubtitleResponse_VALUE -> {
                    emitDoubaoDelta(resp.text, true)
                }
                Events.Type.SourceSubtitleEnd_VALUE -> {
                    emitDoubaoDelta(resp.text, true)
                }
                Events.Type.TranslationSubtitleStart_VALUE -> {
                    doubaoTranslationSeen.setLength(0)
                }
                Events.Type.TranslationSubtitleResponse_VALUE -> {
                    emitDoubaoDelta(resp.text, false)
                }
                Events.Type.TranslationSubtitleEnd_VALUE -> {
                    emitDoubaoDelta(resp.text, false)
                }
                Events.Type.TTSResponse_VALUE -> {
                    val data = resp.data
                    if (data.size() > 0) {
                        emitEvent(LiveEvent.AudioChunk(data.toByteArray(), "audio/pcm;rate=16000"))
                    }
                }
                Events.Type.TTSSentenceEnd_VALUE -> {
                    val data = resp.data
                    if (data.size() > 0) {
                        emitEvent(LiveEvent.AudioChunk(data.toByteArray(), "audio/pcm;rate=16000"))
                    }
                }
                Events.Type.SessionFailed_VALUE -> {
                    val meta = resp.responseMeta
                    fail("豆包: [${meta.statusCode}] ${meta.message}".trim())
                }
                Events.Type.SessionFinished_VALUE -> {
                    if (_connectionState.value !is ConnectionState.Failed) {
                        _connectionState.value = ConnectionState.Closed
                    }
                }
                Events.Type.SessionCanceled_VALUE -> {
                    if (_connectionState.value !is ConnectionState.Failed) {
                        _connectionState.value = ConnectionState.Closed
                    }
                }
                Events.Type.UsageResponse_VALUE -> {
                    emitDebug("豆包用量: ${resp.responseMeta}")
                }
                else -> emitDebug("豆包事件 $event")
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to parse Doubao message: ${e.message}")
            emitDebug("解析豆包消息失败: ${e.message}")
        }
    }

    /**
     * Alibaba Bailian "通义同传" realtime connection (text JSON frames over WS).
     * URL is derived from the workspace id; auth is `Authorization: Bearer <key>`.
     * Audio in: 16k PCM16 mono as base64 append frames. Audio out: 24k PCM.
     */
    private fun connectQwen(config: SessionConfig, key: String) {
        isQwen = true
        val isAudioConv = config.provider == TranslationProvider.QWEN_AUDIO
        qwenIsAudioConv = isAudioConv
        val workspaceId = config.qwenWorkspaceId.trim()
        if (workspaceId.isBlank()) {
            fail("请填写通义 WorkspaceId")
            return
        }
        val model = if (isAudioConv) {
            config.qwenAudioModel.trim().ifBlank { "qwen-audio-3.1-realtime-flash" }
        } else {
            config.qwenModelId.trim().ifBlank { "qwen3.8-livetranslate-flash-realtime" }
        }
        val url = "wss://$workspaceId.cn-beijing.maas.aliyuncs.com/api-ws/v1/realtime?model=$model"
        Log.i(TAG, "Connecting Qwen (key redacted): $url")
        emitDebug("连接中… $url")

        val request = Request.Builder()
            .url(url)
            .addHeader("Authorization", "Bearer $key")
            .build()

        webSocket = client.newWebSocket(
            request,
            object : WebSocketListener() {
                private fun isStale(ws: WebSocket): Boolean = ws !== this@LiveTranslateClient.webSocket

                override fun onOpen(webSocket: WebSocket, response: Response) {
                    if (isStale(webSocket)) return
                    Log.i(TAG, "Qwen WebSocket open code=${response.code}")
                    emitDebug("通义 WebSocket 已打开，发送 session.update…")
                    val target = config.qwenTargetLanguage.trim().ifBlank { "zh" }
                    val session = if (isAudioConv) {
                        // Qwen-Audio chat variant: no translation field, force translation by prompt.
                        val targetName = qwenTargetName(target)
                        JSONObject()
                            .put("modalities", JSONArray().put("text").put("audio"))
                            .put(
                                "instructions",
                                "你是一个实时同声传译员。把用户说的内容翻译成$targetName，" +
                                    "只输出译文，不要回答、不要解释、不要闲聊。",
                            )
                            .put("voice", "longanqian_v3.1")
                            .put("turn_detection", JSONObject().put("type", "server_vad"))
                            .put("output_audio", JSONObject().put("language", target))
                    } else {
                        JSONObject()
                            .put("output_modalities", JSONArray().put("text").put("audio"))
                            .put("translation", JSONObject().put("language", target))
                    }
                    val update = JSONObject()
                        .put("type", "session.update")
                        .put("session", session)
                        .toString()
                    if (!webSocket.send(update)) {
                        fail(AppStrings.get(R.string.client_error_send_setup))
                    }
                }

                override fun onMessage(webSocket: WebSocket, text: String) {
                    if (isStale(webSocket)) return
                    handleQwenMessage(text)
                }

                override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                    if (isStale(webSocket)) return
                    handleQwenMessage(bytes.utf8())
                }

                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                    if (isStale(webSocket)) return
                    if (intentionalClose.get()) return
                    val body = runCatching { response?.body?.string() }.getOrNull()
                    val code = response?.code
                    val msg = buildString {
                        append(t.message ?: t.javaClass.simpleName)
                        if (code != null) append(" (HTTP $code)")
                        if (!body.isNullOrBlank()) append(" · $body")
                    }
                    Log.e(TAG, "Qwen WebSocket failure: $msg", t)
                    fail(msg)
                }

                override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                    if (isStale(webSocket)) return
                    Log.i(TAG, "Qwen WebSocket closing: $code $reason")
                    setupComplete.set(false)
                    if (!intentionalClose.get() && !connectionWasReady.get()) {
                        fail(
                            AppStrings.get(
                                R.string.client_error_closed_before_setup,
                                code,
                                reason.ifBlank { "(no reason)" },
                            ),
                        )
                    }
                    webSocket.close(code, reason)
                }

                override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                    if (isStale(webSocket)) return
                    Log.i(TAG, "Qwen WebSocket closed: $code $reason")
                    if (intentionalClose.get()) {
                        _connectionState.value = ConnectionState.Idle
                        return
                    }
                    if (!connectionWasReady.get() && _connectionState.value !is ConnectionState.Failed) {
                        fail(
                            AppStrings.get(
                                R.string.client_error_closed,
                                code,
                                reason.ifBlank { "(no reason)" },
                            ),
                        )
                    } else if (_connectionState.value !is ConnectionState.Failed) {
                        _connectionState.value = ConnectionState.Closed
                    }
                }
            },
        )
    }

    private fun qwenTargetName(code: String): String = when (code) {
        "zh" -> "中文"
        "en" -> "英语"
        "ja" -> "日语"
        "ko" -> "韩语"
        "de" -> "德语"
        "fr" -> "法语"
        "es" -> "西班牙语"
        "pt" -> "葡萄牙语"
        "ru" -> "俄语"
        "ar" -> "阿拉伯语"
        else -> code
    }

    private fun handleQwenMessage(text: String) {
        if (text.isBlank()) return
        Log.d(TAG, "← qwen ${text.take(500)}")
        try {
            val root = JSONObject(text)
            when (root.optString("type")) {
                "session.updated" -> {
                    completeSetup()
                    _connectionState.value = ConnectionState.Ready
                    if (!_events.tryEmit(LiveEvent.SetupComplete)) {
                        scope.launch { _events.emit(LiveEvent.SetupComplete) }
                    }
                }
                "session.created" -> emitDebug("通义会话已创建")
                "conversation.item.input_audio_transcription.delta" -> {
                    val d = root.optString("delta")
                    if (d.isNotBlank()) emitEvent(LiveEvent.InputTranscript(d))
                }
                "response.audio_transcript.delta" -> {
                    val d = root.optString("delta")
                    if (d.isNotBlank()) emitEvent(LiveEvent.OutputTranscript(d))
                }
                "response.text.delta" -> {
                    val d = root.optString("delta")
                    if (d.isNotBlank()) emitEvent(LiveEvent.OutputTranscript(d))
                }
                "response.audio.delta" -> {
                    val d = root.optString("delta")
                    if (d.isNotBlank()) {
                        val bytes = Base64.decode(d, Base64.DEFAULT)
                        if (bytes.isNotEmpty()) {
                            emitEvent(LiveEvent.AudioChunk(bytes, "audio/pcm;rate=24000"))
                        }
                    }
                }
                "session.finished" -> {
                    if (_connectionState.value !is ConnectionState.Failed) {
                        _connectionState.value = ConnectionState.Closed
                    }
                }
                "error" -> {
                    val err = root.optJSONObject("error")
                    val message = err?.optString("message")?.takeIf { it.isNotBlank() }
                        ?: root.optString("message").takeIf { it.isNotBlank() }
                        ?: root.toString()
                    fail(message)
                }
                else -> emitDebug("通义事件: ${root.optString("type")}")
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to parse Qwen message: ${e.message}")
            emitDebug("解析通义消息失败: ${e.message}")
        }
    }

    /**
     * Settings "连接测试".
     *
     * Important: do NOT wait only on SharedFlow events — setupComplete can arrive
     * before a collector is registered (replay=0) and get lost, showing a false
     * "stuck in Connecting". Poll [connectionState] which is always up to date.
     */
    suspend fun testConnection(config: SessionConfig, timeoutMs: Long = 25_000): Result<String> {
        connect(config)
        return try {
            val deadline = System.currentTimeMillis() + timeoutMs
            while (System.currentTimeMillis() < deadline) {
                when (val state = _connectionState.value) {
                    is ConnectionState.Ready ->
                        return Result.success(AppStrings.get(R.string.test_ok_setup))
                    is ConnectionState.Failed ->
                        return Result.failure(Exception(state.message))
                    is ConnectionState.Closed ->
                        return Result.failure(Exception(AppStrings.get(R.string.test_closed_no_setup)))
                    else -> delay(40)
                }
            }
            val state = _connectionState.value
            val detail = when (state) {
                is ConnectionState.Failed -> state.message
                is ConnectionState.Connecting ->
                    AppStrings.get(R.string.test_connecting_hint)
                is ConnectionState.Ready -> AppStrings.get(R.string.test_ok)
                else -> AppStrings.get(R.string.test_timeout, timeoutMs, state)
            }
            if (state is ConnectionState.Ready) {
                Result.success(detail)
            } else {
                Result.failure(Exception(detail))
            }
        } finally {
            close()
        }
    }

    /**
     * Streams one PCM chunk. While no connection is ready (between connect and
     * setupComplete, or after a drop) the chunk is buffered instead and
     * replayed once the next connection completes setup.
     */
    fun sendPcm16le(chunk: ByteArray, sampleRate: Int = 16_000) {
        if (chunk.isEmpty()) return
        synchronized(pendingLock) {
            val ws = webSocket
            if (ws == null || !setupComplete.get()) {
                pendingAudio.add(chunk)
                return
            }
            sendAudio(ws, chunk, sampleRate)
        }
    }

    private fun sendAudio(ws: WebSocket, chunk: ByteArray, sampleRate: Int) {
        if (isDoubao) {
            sendDoubaoAudio(ws, chunk)
            return
        }
        if (isQwen) {
            sendQwenAudio(ws, chunk)
            return
        }
        val b64 = Base64.encodeToString(chunk, Base64.NO_WRAP)
        val msg = JSONObject()
            .put(
                "realtimeInput",
                JSONObject().put(
                    "audio",
                    JSONObject()
                        .put("data", b64)
                        .put("mimeType", "audio/pcm;rate=$sampleRate"),
                ),
            )
            .toString()
        val ok = ws.send(msg)
        if (!ok) {
            Log.w(TAG, "sendPcm dropped (socket closed or send queue full)")
        }
    }

    private fun sendDoubaoAudio(ws: WebSocket, chunk: ByteArray) {
        val sessionId = doubaoSessionId ?: return
        val msg = AstService.TranslateRequest.newBuilder()
            .setRequestMeta(Rpcmeta.RequestMeta.newBuilder().setSessionID(sessionId))
            .setEvent(Events.Type.TaskRequest)
            .setSourceAudio(AuBase.Audio.newBuilder().setBinaryData(com.google.protobuf.ByteString.copyFrom(chunk)))
            .build()
        val ok = ws.send(ByteString.of(*msg.toByteArray()))
        if (!ok) {
            Log.w(TAG, "Doubao sendPcm dropped (socket closed or send queue full)")
        }
    }

    private fun sendQwenAudio(ws: WebSocket, chunk: ByteArray) {
        val b64 = Base64.encodeToString(chunk, Base64.NO_WRAP)
        val msg = JSONObject()
            .put("type", "input_audio_buffer.append")
            .put("audio", b64)
            .toString()
        val ok = ws.send(msg)
        if (!ok) {
            Log.w(TAG, "Qwen sendPcm dropped (socket closed or send queue full)")
        }
    }

    fun close() {
        val ws = webSocket
        val sessionId = doubaoSessionId
        if (isDoubao && ws != null && sessionId != null) {
            runCatching { ws.send(ByteString.of(*buildDoubaoFinish(sessionId))) }
        }
        if (isQwen && ws != null && !qwenIsAudioConv) {
            runCatching { ws.send("""{"type":"session.finish"}""") }
        }
        closeInternal(intentional = true, notify = true)
        synchronized(pendingLock) { pendingAudio.clear() }
    }

    fun destroy() {
        close()
        scope.cancel()
        // Do not shutdown shared client dispatcher aggressively if reused; create per-instance is fine.
        runCatching {
            client.dispatcher.executorService.shutdown()
        }
    }

    private fun closeInternal(intentional: Boolean, notify: Boolean) {
        intentionalClose.set(intentional)
        setupComplete.set(false)
        isDoubao = false
        isQwen = false
        qwenIsAudioConv = false
        doubaoSessionId = null
        val ws = webSocket
        webSocket = null
        if (ws != null) {
            runCatching { ws.close(1000, "client close") }
            runCatching { ws.cancel() }
        }
        if (notify && _connectionState.value !is ConnectionState.Failed) {
            _connectionState.value = ConnectionState.Idle
        }
    }

    private fun fail(message: String) {
        setupComplete.set(false)
        _connectionState.value = ConnectionState.Failed(message)
        emitEvent(LiveEvent.Error(message))
    }

    private fun emitDebug(message: String) {
        emitEvent(LiveEvent.Debug(message))
    }

    private fun emitEvent(event: LiveEvent) {
        if (event is LiveEvent.AudioChunk) {
            if (!_audioChunks.tryEmit(event)) {
                scope.launch { _audioChunks.emit(event) }
            }
            return
        }
        // With SUSPEND overflow a failed tryEmit means the buffer is full —
        // suspend in the IO scope until there's room; never drop text events.
        if (!_events.tryEmit(event)) {
            scope.launch { _events.emit(event) }
        }
    }

    private fun handleMessage(text: String) {
        if (text.isBlank()) return
        Log.d(TAG, "← ${text.take(500)}")
        try {
            val root = JSONObject(text)

            // setupComplete may be empty object: { "setupComplete": {} }
            if (root.has("setupComplete") || root.has("setup_complete")) {
                completeSetup()
                // State first (sync) so pollers never miss Ready even if event is dropped.
                _connectionState.value = ConnectionState.Ready
                // tryEmit is non-suspending; fall back to launch if buffer full
                if (!_events.tryEmit(LiveEvent.SetupComplete)) {
                    scope.launch { _events.emit(LiveEvent.SetupComplete) }
                }
                return
            }

            if (root.has("error")) {
                val err = root.optJSONObject("error")
                val message = buildString {
                    if (err != null) {
                        val code = err.opt("code")
                        val status = err.optString("status")
                        val msg = err.optString("message")
                        if (code != null) append("[$code] ")
                        if (status.isNotBlank()) append("$status: ")
                        append(msg.ifBlank { err.toString() })
                    } else {
                        append(root.toString())
                    }
                }
                fail(message)
                return
            }

            // Top-level session-management messages arrive without serverContent —
            // they must be handled before the serverContent branch below returns.
            val goAway = root.optJSONObject("goAway") ?: root.optJSONObject("go_away")
            if (goAway != null) {
                val timeLeftMs = parseDurationMs(goAway.optString("timeLeft").ifBlank { goAway.optString("time_left") })
                Log.i(TAG, "goAway: timeLeft=$timeLeftMs ms")
                emitEvent(LiveEvent.GoAway(timeLeftMs))
            }

            val resumption = root.optJSONObject("sessionResumptionUpdate")
                ?: root.optJSONObject("session_resumption_update")
            if (resumption != null) {
                val resumable = resumption.optBoolean("resumable", false)
                val newHandle = resumption.optStringOrNull("newHandle")
                    ?: resumption.optStringOrNull("new_handle")
                if (resumable && !newHandle.isNullOrBlank()) {
                    lastResumptionHandle = newHandle
                    emitDebug("会话可续接（handle 已更新）")
                }
            }

            val serverContent = root.optJSONObject("serverContent")
                ?: root.optJSONObject("server_content")
                ?: return

            val input = serverContent.optJSONObject("inputTranscription")
                ?: serverContent.optJSONObject("input_transcription")
            if (input != null) {
                val t = input.optString("text")
                if (t.isNotBlank()) {
                    emitEvent(
                        LiveEvent.InputTranscript(
                            text = t,
                            languageCode = input.optStringOrNull("languageCode")
                                ?: input.optStringOrNull("language_code"),
                        ),
                    )
                }
            }

            val output = serverContent.optJSONObject("outputTranscription")
                ?: serverContent.optJSONObject("output_transcription")
            if (output != null) {
                val t = output.optString("text")
                if (t.isNotBlank()) {
                    emitEvent(
                        LiveEvent.OutputTranscript(
                            text = t,
                            languageCode = output.optStringOrNull("languageCode")
                                ?: output.optStringOrNull("language_code"),
                        ),
                    )
                }
            }

            val modelTurn = serverContent.optJSONObject("modelTurn")
                ?: serverContent.optJSONObject("model_turn")
            val parts: JSONArray? = modelTurn?.optJSONArray("parts")
            if (parts != null) {
                for (i in 0 until parts.length()) {
                    val part = parts.optJSONObject(i) ?: continue
                    val inline = part.optJSONObject("inlineData")
                        ?: part.optJSONObject("inline_data")
                        ?: continue
                    val dataB64 = inline.optString("data")
                    if (dataB64.isBlank()) continue
                    val mime = inline.optStringOrNull("mimeType")
                        ?: inline.optStringOrNull("mime_type")
                    val bytes = Base64.decode(dataB64, Base64.DEFAULT)
                    emitEvent(LiveEvent.AudioChunk(bytes, mime))
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to parse message: ${e.message}")
            emitDebug("解析消息失败: ${e.message}")
        }
    }

    /** Replay audio buffered between connections, then let live audio through. */
    private fun completeSetup() {
        synchronized(pendingLock) {
            val ws = webSocket
            if (ws != null && pendingAudio.sizeBytes > 0) {
                Log.i(
                    TAG,
                    "replaying ${pendingAudio.sizeBytes / BYTES_PER_MS_16K} ms of buffered audio" +
                        " (dropped ${pendingAudio.droppedBytes / BYTES_PER_MS_16K} ms)",
                )
                pendingAudio.drain().forEach { sendAudio(ws, it, 16_000) }
            }
            setupComplete.set(true)
            connectionWasReady.set(true)
        }
    }

    /**
     * Build setup message matching google-genai mldev converter:
     * - responseModalities + translationConfig → generationConfig
     * - input/output transcription → setup top-level
     * - sessionResumption + contextWindowCompression (per session-management docs):
     *   sliding-window compression lifts the 15-minute session cap, and the
     *   resumption handle lets one session survive the ~10-minute connection cap.
     */
    private fun buildSetupMessage(config: SessionConfig): String {
        val model = config.modelId.trim().removePrefix("models/")
        val target = config.targetLanguageCode.trim().ifBlank { "zh-Hans" }

        val generationConfig = JSONObject()
            .put("responseModalities", JSONArray().put("AUDIO"))
            .put(
                "translationConfig",
                JSONObject()
                    .put("targetLanguageCode", target)
                    .put("echoTargetLanguage", config.echoTargetLanguage),
            )

        val resumption = config.resumptionHandle?.let { handle ->
            JSONObject().put("handle", handle)
        } ?: JSONObject()

        val setup = JSONObject()
            .put("model", "models/$model")
            .put("generationConfig", generationConfig)
            .put("inputAudioTranscription", JSONObject())
            .put("outputAudioTranscription", JSONObject())
            .put("sessionResumption", resumption)
            .put(
                "contextWindowCompression",
                JSONObject().put("slidingWindow", JSONObject()),
            )

        return JSONObject().put("setup", setup).toString()
    }

    /** protobuf JSON duration (e.g. "59.5s", "60s") → milliseconds, null if absent. */
    private fun parseDurationMs(value: String): Long? {
        if (value.isBlank()) return null
        val trimmed = value.trim().trimEnd('s')
        return trimmed.toDoubleOrNull()?.let { (it * 1000).toLong() }
    }

    private fun buildUrl(endpoint: String, apiKey: String): String {
        var base = endpoint.trim()
        // Strip trailing spaces / accidental quotes from paste
        base = base.trim('"', '\'')
        // If user pasted a full URL that already has key=, leave it (but prefer our key)
        if (base.contains("key=")) {
            // Replace existing key
            return base.replace(Regex("""([?&]key=)[^&]*"""), "$1$apiKey")
        }
        val separator = if (base.contains("?")) "&" else "?"
        return "$base${separator}key=$apiKey"
    }

    private fun redactUrl(url: String): String =
        url.replace(Regex("""([?&]key=)[^&]+"""), "$1***")

    private fun JSONObject.optStringOrNull(name: String): String? {
        if (!has(name) || isNull(name)) return null
        val v = optString(name, "")
        return v.ifBlank { null }
    }

    companion object {
        private const val TAG = "LiveTranslateClient"

        /** 16 kHz mono PCM16: 32 bytes per millisecond. */
        private const val BYTES_PER_MS_16K = 32
        private const val MAX_PENDING_AUDIO_MS = 10_000
        private const val REPLAY_FRAME_MS = 1_000

        private val KEY_ERROR_MARKERS = listOf(
            // Quota / rate limit
            "RESOURCE_EXHAUSTED", "quota", "429",
            // Invalid, revoked or unauthorized key
            "API_KEY_INVALID", "API key not valid", "invalid api key",
            "UNAUTHENTICATED", "PERMISSION_DENIED",
            // Generic HTTP / provider auth failures (Doubao and others)
            "401", "403", "Invalid", "invalid",
        )

        /** Failures tied to the API key itself (quota, invalid key): fail over to the next key. */
        fun isKeyError(message: String): Boolean =
            KEY_ERROR_MARKERS.any { message.contains(it, ignoreCase = true) }
    }
}
