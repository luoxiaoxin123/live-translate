using System.Globalization;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading.Channels;

namespace LiveTranslate.Core.Live;

public enum LiveConnectionState
{
    Idle,
    Connecting,
    Ready,
    Failed,
    Closed,
}

/// <summary>
/// Gemini Live Translate WebSocket client.
///
/// Wire format aligned with https://ai.google.dev/gemini-api/docs/live-api/live-translate :
/// on open we send a setup message with translationConfig (target language only — the source
/// language is auto-detected server-side), then stream 16 kHz PCM via realtimeInput. The server
/// answers with setupComplete, input/output transcriptions (carrying the detected languageCode
/// when available) and translated audio as inlineData.
/// Both camelCase and snake_case field names are accepted; binary frames carry UTF-8 JSON too.
/// A <c>goAway</c> frame means this WebSocket is about to be aborted (~10 min connection
/// limit); the client must close promptly so the session layer can open a fresh socket.
/// Setup enables session resumption and sliding-window context compression (per the Live API
/// session-management docs): the server keeps sending <c>sessionResumptionUpdate</c> handles,
/// and passing the latest one to the next connection continues the same session.
/// </summary>
public sealed class LiveTranslateClient : IDisposable
{
    private const string AudioMimeType = "audio/pcm;rate=16000";

    // 16 kHz mono PCM16 is 32 bytes per millisecond.
    private const int BytesPerMs = 32;
    private const int MaxPendingAudioMs = 10_000;
    private const int ReplayFrameMs = 1_000;

    private readonly object _stateLock = new();
    private ClientWebSocket? _socket;
    private CancellationTokenSource? _sessionCts;
    private Channel<byte[]>? _sendQueue;
    // Gate for live audio: true only while the current connection can take it.
    private volatile bool _setupComplete;
    // The current connection reached setupComplete (stays true once it closes).
    private volatile bool _connectionWasReady;
    private volatile bool _intentionalClose;
    private volatile bool _goAway;

    // Audio captured while no connection is ready (rotation / reconnect), replayed after the next
    // setupComplete. The lock also orders that replay ahead of live chunks.
    private readonly object _pendingLock = new();
    private readonly PendingAudioBuffer _pendingAudio = new(MaxPendingAudioMs * BytesPerMs, ReplayFrameMs * BytesPerMs);

    public LiveConnectionState State { get; private set; } = LiveConnectionState.Idle;

    public string? FailureMessage { get; private set; }

    public event Action<LiveConnectionState, string?>? StateChanged;
    /// <summary>Transcript text plus the server-detected BCP-47 language code, when present.</summary>
    public event Action<string, string?>? InputTranscript;
    /// <summary>Transcript text plus the server-detected BCP-47 language code, when present.</summary>
    public event Action<string, string?>? OutputTranscript;
    public event Action<byte[], string?>? AudioChunk;
    public event Action<string>? ErrorOccurred;
    /// <summary>Raised when the server asks us to close; <c>timeLeft</c> is informational.</summary>
    public event Action<TimeSpan?>? GoAwayReceived;
    /// <summary>Raised with each new resumable-session handle from the server.</summary>
    public event Action<string>? ResumptionHandleUpdated;

    /// <summary>Latest resumable-session handle; null until the server issues one.</summary>
    public string? LastResumptionHandle { get; private set; }

    public async Task ConnectAsync(SessionConfig config)
    {
        await CloseAsync().ConfigureAwait(false);

        _intentionalClose = false;
        _setupComplete = false;
        _connectionWasReady = false;
        _goAway = false;
        SetState(LiveConnectionState.Connecting, null);

        var apiKey = config.ApiKey.Trim();
        if (apiKey.Length == 0)
        {
            SetState(LiveConnectionState.Failed, "API key is empty.");
            return;
        }
        if (string.IsNullOrWhiteSpace(config.Endpoint))
        {
            SetState(LiveConnectionState.Failed, "Endpoint is empty.");
            return;
        }

        var socket = new ClientWebSocket();
        socket.Options.KeepAliveInterval = TimeSpan.FromSeconds(15);
        var cts = new CancellationTokenSource();
        var sendQueue = Channel.CreateBounded<byte[]>(new BoundedChannelOptions(64)
        {
            FullMode = BoundedChannelFullMode.DropOldest,
            SingleReader = true,
        });

        _socket = socket;
        _sessionCts = cts;
        _sendQueue = sendQueue;

        try
        {
            using var connectTimeout = CancellationTokenSource.CreateLinkedTokenSource(cts.Token);
            connectTimeout.CancelAfter(TimeSpan.FromSeconds(20));
            var url = BuildUrl(config.Endpoint, apiKey);
            await socket.ConnectAsync(new Uri(url), connectTimeout.Token).ConfigureAwait(false);

            var setup = BuildSetupMessage(
                config.ModelId,
                config.TargetLanguageCode,
                config.EchoTargetLanguage,
                config.ResumptionHandle,
                config.SystemInstruction,
                config.VoiceName);
            await socket.SendAsync(Encoding.UTF8.GetBytes(setup), WebSocketMessageType.Text, true, cts.Token).ConfigureAwait(false);
        }
        catch (Exception ex)
        {
            // Must never escape: a concurrent CloseAsync can null _socket while ConnectAsync
            // is pending, and callers await this from async-void command contexts.
            if (ReferenceEquals(_socket, socket))
            {
                SetState(LiveConnectionState.Failed, $"Connection failed: {Simplify(ex)}");
            }
            return;
        }

        _ = Task.Run(() => ReceiveLoopAsync(socket, cts.Token));
        _ = Task.Run(() => SendLoopAsync(socket, sendQueue.Reader, cts.Token));
    }

    /// <summary>
    /// Queues one 16 kHz mono PCM16 LE chunk. While no connection is ready (before setupComplete,
    /// after goAway or a drop) the chunk is buffered instead and replayed once a connection
    /// completes setup — see <see cref="TakePendingAudioFrom"/> for carrying it across clients.
    /// </summary>
    public void SendPcm16Le(byte[] pcm)
    {
        if (pcm.Length == 0) return;
        lock (_pendingLock)
        {
            var queue = _sendQueue;
            if (!_setupComplete || queue == null)
            {
                _pendingAudio.Add(pcm);
                return;
            }
            queue.Writer.TryWrite(pcm);
        }
    }

    /// <summary>
    /// Moves audio that <paramref name="previous"/> buffered after its connection stopped taking
    /// audio ahead of anything already buffered here, so a connection handover loses nothing.
    /// </summary>
    public void TakePendingAudioFrom(LiveTranslateClient previous)
    {
        if (ReferenceEquals(previous, this)) return;
        List<byte[]> carried;
        lock (previous._pendingLock) carried = previous._pendingAudio.TakeChunks();
        if (carried.Count == 0) return;
        lock (_pendingLock) _pendingAudio.Prepend(carried);
    }

    internal int PendingAudioBytes
    {
        get
        {
            lock (_pendingLock) return _pendingAudio.SizeBytes;
        }
    }

    /// <summary>Replays buffered audio, then lets live audio through.</summary>
    private void CompleteSetup()
    {
        lock (_pendingLock)
        {
            var queue = _sendQueue;
            if (queue != null)
            {
                foreach (var frame in _pendingAudio.Drain()) queue.Writer.TryWrite(frame);
            }
            _setupComplete = true;
            _connectionWasReady = true;
        }
    }

    public async Task CloseAsync()
    {
        _intentionalClose = true;
        ClientWebSocket? socket;
        CancellationTokenSource? cts;
        lock (_stateLock)
        {
            socket = _socket;
            cts = _sessionCts;
            _socket = null;
            _sessionCts = null;
            _sendQueue?.Writer.TryComplete();
            _sendQueue = null;
        }

        // Cancel first so the receive/send loops exit via cancellation instead of
        // observing a disposed socket (which could surface as a spurious failure).
        cts?.Cancel();

        if (socket != null)
        {
            try
            {
                if (socket.State == WebSocketState.Open)
                {
                    using var closeTimeout = new CancellationTokenSource(TimeSpan.FromSeconds(3));
                    await socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "client close", closeTimeout.Token).ConfigureAwait(false);
                }
            }
            catch
            {
            }
        }

        socket?.Dispose();
        // The CTS is deliberately not disposed here: the loops may still hold its token,
        // and a timer-less CTS holds no scarce resources.
    }

    /// <summary>
    /// Connects and polls the connection state (events could fire before a subscriber attaches,
    /// so state polling is the reliable signal). Always closes the session afterwards.
    /// </summary>
    public async Task<(bool Ok, string Message)> TestConnectionAsync(SessionConfig config, int timeoutMs = 25000, CancellationToken cancellationToken = default)
    {
        try
        {
            await ConnectAsync(config).ConfigureAwait(false);
            var deadline = Environment.TickCount64 + timeoutMs;
            while (Environment.TickCount64 < deadline)
            {
                cancellationToken.ThrowIfCancellationRequested();
                switch (State)
                {
                    case LiveConnectionState.Ready:
                        return (true, "OK");
                    case LiveConnectionState.Failed:
                        return (false, FailureMessage ?? "Connection failed.");
                    case LiveConnectionState.Closed:
                        return (false, FailureMessage ?? "Connection closed before setup completed.");
                }
                await Task.Delay(100, cancellationToken).ConfigureAwait(false);
            }

            return State == LiveConnectionState.Connecting
                ? (false, "Timed out while connecting — the endpoint looks valid but the network, proxy or firewall may be blocking generativelanguage.googleapis.com.")
                : (false, "Timed out waiting for setup to complete.");
        }
        finally
        {
            await CloseAsync().ConfigureAwait(false);
        }
    }

    private async Task SendLoopAsync(ClientWebSocket socket, ChannelReader<byte[]> reader, CancellationToken token)
    {
        try
        {
            await foreach (var pcm in reader.ReadAllAsync(token).ConfigureAwait(false))
            {
                if (socket.State != WebSocketState.Open) break;
                var message = BuildRealtimeAudioMessage(pcm);
                await socket.SendAsync(message, WebSocketMessageType.Text, true, token).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException)
        {
        }
        catch (Exception ex)
        {
            if (ReferenceEquals(_socket, socket) && !_intentionalClose)
            {
                HandleClosed(socket, $"Audio send failed: {Simplify(ex)}");
            }
        }
    }

    private async Task ReceiveLoopAsync(ClientWebSocket socket, CancellationToken token)
    {
        var buffer = new byte[32 * 1024];
        using var message = new MemoryStream();
        try
        {
            while (socket.State == WebSocketState.Open && !token.IsCancellationRequested)
            {
                message.SetLength(0);
                WebSocketReceiveResult result;
                do
                {
                    result = await socket.ReceiveAsync(buffer, token).ConfigureAwait(false);
                    if (result.MessageType == WebSocketMessageType.Close)
                    {
                        if (_goAway)
                        {
                            await CloseAsync().ConfigureAwait(false);
                            return;
                        }
                        HandleClosed(socket, $"Server closed the connection ({result.CloseStatus}): {result.CloseStatusDescription}");
                        return;
                    }
                    message.Write(buffer, 0, result.Count);
                } while (!result.EndOfMessage);

                // Binary frames also carry UTF-8 JSON on this API.
                HandleMessage(Encoding.UTF8.GetString(message.GetBuffer(), 0, (int)message.Length));
                if (_goAway)
                {
                    await CloseAsync().ConfigureAwait(false);
                    return;
                }
            }

            HandleClosed(socket, "Connection ended.");
        }
        catch (OperationCanceledException)
        {
        }
        catch (Exception ex)
        {
            HandleClosed(socket, $"Connection lost: {Simplify(ex)}");
        }
    }

    private void HandleClosed(ClientWebSocket socket, string reason)
    {
        if (!ReferenceEquals(_socket, socket) || _intentionalClose) return;
        // Buffer from here on so the next connection can replay it.
        _setupComplete = false;
        if (_connectionWasReady)
        {
            SetState(LiveConnectionState.Closed, reason);
        }
        else
        {
            SetState(LiveConnectionState.Failed, $"Closed before setup completed. {reason}");
        }
    }

    internal void HandleMessage(string text)
    {
        try
        {
            using var doc = JsonDocument.Parse(text);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) return;

            if (TryGet(root, out _, "setupComplete", "setup_complete"))
            {
                CompleteSetup();
                SetState(LiveConnectionState.Ready, null);
                return;
            }

            if (root.TryGetProperty("error", out var error))
            {
                Fail(FormatError(error));
                return;
            }

            // Top-level session-management message; it may share a frame with goAway, so no return.
            if (TryGet(root, out var resumption, "sessionResumptionUpdate", "session_resumption_update")
                && resumption.ValueKind == JsonValueKind.Object
                && resumption.TryGetProperty("resumable", out var resumable) && resumable.ValueKind == JsonValueKind.True
                && (TryGetString(resumption, "newHandle", out var handle) || TryGetString(resumption, "new_handle", out handle))
                && !string.IsNullOrWhiteSpace(handle))
            {
                LastResumptionHandle = handle;
                ResumptionHandleUpdated?.Invoke(handle);
            }

            if (TryGet(root, out var goAway, "goAway", "go_away"))
            {
                // Stop sending (later audio is buffered for the next connection); the receive loop
                // closes the socket after this returns.
                _setupComplete = false;
                _goAway = true;
                GoAwayReceived?.Invoke(ParseTimeLeft(goAway));
                return;
            }

            if (TryGet(root, out var content, "serverContent", "server_content"))
            {
                if (TryGet(content, out var input, "inputTranscription", "input_transcription")
                    && TryGetString(input, "text", out var inputText) && inputText.Length > 0)
                {
                    InputTranscript?.Invoke(inputText, ReadLanguageCode(input));
                }

                if (TryGet(content, out var output, "outputTranscription", "output_transcription")
                    && TryGetString(output, "text", out var outputText) && outputText.Length > 0)
                {
                    OutputTranscript?.Invoke(outputText, ReadLanguageCode(output));
                }

                if (TryGet(content, out var turn, "modelTurn", "model_turn")
                    && turn.TryGetProperty("parts", out var parts) && parts.ValueKind == JsonValueKind.Array)
                {
                    foreach (var part in parts.EnumerateArray())
                    {
                        if (!TryGet(part, out var inline, "inlineData", "inline_data")) continue;
                        if (!TryGetString(inline, "data", out var data) || data.Length == 0) continue;

                        TryGetString(inline, "mimeType", out var mime);
                        if (string.IsNullOrEmpty(mime)) TryGetString(inline, "mime_type", out mime);

                        try
                        {
                            AudioChunk?.Invoke(Convert.FromBase64String(data), mime);
                        }
                        catch (FormatException)
                        {
                        }
                    }
                }
            }
        }
        catch (JsonException)
        {
            // Ignore non-JSON frames.
        }
    }

    private static string? ReadLanguageCode(JsonElement transcription)
    {
        if (!TryGetString(transcription, "languageCode", out var code) || code.Length == 0)
            TryGetString(transcription, "language_code", out code);
        return string.IsNullOrWhiteSpace(code) ? null : code;
    }

    private static string FormatError(JsonElement error)
    {
        if (error.ValueKind != JsonValueKind.Object) return $"Server error: {error}";
        TryGetString(error, "message", out var message);
        TryGetString(error, "status", out var status);
        var code = error.TryGetProperty("code", out var codeEl) && codeEl.ValueKind == JsonValueKind.Number
            ? codeEl.GetRawText()
            : null;

        var parts = new List<string>();
        if (!string.IsNullOrEmpty(code)) parts.Add($"code {code}");
        if (!string.IsNullOrEmpty(status)) parts.Add(status);
        if (!string.IsNullOrEmpty(message)) parts.Add(message);
        return parts.Count > 0 ? $"Server error: {string.Join(" — ", parts)}" : "Unknown server error.";
    }

    private void Fail(string message)
    {
        _setupComplete = false;
        ErrorOccurred?.Invoke(message);
        SetState(LiveConnectionState.Failed, message);
    }

    private void SetState(LiveConnectionState state, string? message)
    {
        lock (_stateLock)
        {
            if (State == state && FailureMessage == message) return;
            State = state;
            FailureMessage = state is LiveConnectionState.Failed or LiveConnectionState.Closed ? message : null;
        }
        StateChanged?.Invoke(state, message);
    }

    private static bool TryGet(JsonElement element, out JsonElement value, string camelCase, string snakeCase)
    {
        if (element.TryGetProperty(camelCase, out value)) return true;
        return element.TryGetProperty(snakeCase, out value);
    }

    private static bool TryGetString(JsonElement element, string name, out string value)
    {
        if (element.TryGetProperty(name, out var prop) && prop.ValueKind == JsonValueKind.String)
        {
            value = prop.GetString() ?? "";
            return true;
        }
        value = "";
        return false;
    }

    private static string Simplify(Exception ex)
    {
        var inner = ex;
        while (inner.InnerException != null) inner = inner.InnerException;
        return inner.Message;
    }

    /// <summary>
    /// True when <paramref name="json"/> is a Live API <c>goAway</c> / <c>go_away</c> server message.
    /// </summary>
    public static bool TryParseGoAway(string json, out TimeSpan? timeLeft)
    {
        timeLeft = null;
        try
        {
            using var doc = JsonDocument.Parse(json);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) return false;
            if (!TryGet(root, out var goAway, "goAway", "go_away")) return false;
            timeLeft = ParseTimeLeft(goAway);
            return true;
        }
        catch (JsonException)
        {
            return false;
        }
    }

    /// <summary>
    /// True for disconnects the session layer should retry (GoAway, network blip, 1011).
    /// False for auth/config errors that will fail again on the same key.
    /// </summary>
    public static bool IsReconnectableFailure(string? reason)
    {
        if (string.IsNullOrWhiteSpace(reason)) return true;
        return !IsFatalFailure(reason);
    }

    /// <summary>Quota / rate-limit errors.</summary>
    public static bool IsQuotaError(string? reason)
    {
        if (string.IsNullOrWhiteSpace(reason)) return false;
        return ContainsIgnoreCase(reason, "RESOURCE_EXHAUSTED")
               || ContainsIgnoreCase(reason, "quota")
               || ContainsIgnoreCase(reason, "429");
    }

    /// <summary>Failures tied to the API key itself (quota, invalid key): fail over to the next stored key.</summary>
    public static bool IsKeyError(string? reason)
    {
        if (string.IsNullOrWhiteSpace(reason)) return false;
        return IsQuotaError(reason)
               || ContainsIgnoreCase(reason, "invalid api key")
               || ContainsIgnoreCase(reason, "API_KEY_INVALID")
               || ContainsIgnoreCase(reason, "API key not valid")
               || ContainsIgnoreCase(reason, "UNAUTHENTICATED")
               || ContainsIgnoreCase(reason, "PERMISSION_DENIED");
    }

    private static bool IsFatalFailure(string reason) =>
        ContainsIgnoreCase(reason, "API key is empty")
        || ContainsIgnoreCase(reason, "Endpoint is empty")
        || ContainsIgnoreCase(reason, "invalid api key")
        || ContainsIgnoreCase(reason, "API_KEY_INVALID")
        || ContainsIgnoreCase(reason, "API key not valid")
        || ContainsIgnoreCase(reason, "UNAUTHENTICATED")
        || ContainsIgnoreCase(reason, "PERMISSION_DENIED")
        || ContainsIgnoreCase(reason, "INVALID_ARGUMENT");

    private static bool ContainsIgnoreCase(string haystack, string needle) =>
        haystack.IndexOf(needle, StringComparison.OrdinalIgnoreCase) >= 0;

    private static TimeSpan? ParseTimeLeft(JsonElement goAway)
    {
        if (!TryGet(goAway, out var timeLeft, "timeLeft", "time_left")) return null;

        if (timeLeft.ValueKind == JsonValueKind.String)
            return ParseDurationString(timeLeft.GetString());

        if (timeLeft.ValueKind == JsonValueKind.Number && timeLeft.TryGetDouble(out var seconds))
            return TimeSpan.FromSeconds(seconds);

        if (timeLeft.ValueKind == JsonValueKind.Object)
        {
            var wholeSeconds = 0L;
            var nanos = 0;
            if (timeLeft.TryGetProperty("seconds", out var secEl))
            {
                if (secEl.ValueKind == JsonValueKind.Number && secEl.TryGetInt64(out var s))
                    wholeSeconds = s;
                else if (secEl.ValueKind == JsonValueKind.String)
                    long.TryParse(secEl.GetString(), NumberStyles.Integer, CultureInfo.InvariantCulture, out wholeSeconds);
            }
            if (timeLeft.TryGetProperty("nanos", out var nanoEl) && nanoEl.ValueKind == JsonValueKind.Number)
                nanoEl.TryGetInt32(out nanos);
            return TimeSpan.FromSeconds(wholeSeconds) + TimeSpan.FromTicks(nanos / 100);
        }

        return null;
    }

    private static TimeSpan? ParseDurationString(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        var value = text.Trim();
        if (value.EndsWith('s') || value.EndsWith('S'))
            value = value[..^1];
        return double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out var seconds)
            ? TimeSpan.FromSeconds(seconds)
            : null;
    }

    // ---- wire-format builders (public static so tests can pin the exact shapes) ----

    public static string BuildSetupMessage(
        string modelId,
        string targetLanguageCode,
        bool echoTargetLanguage,
        string? resumptionHandle = null,
        string? systemInstruction = null,
        string? voiceName = null)
    {
        var model = modelId.Trim();
        if (model.StartsWith("models/", StringComparison.OrdinalIgnoreCase))
        {
            model = model["models/".Length..];
        }

        var target = string.IsNullOrWhiteSpace(targetLanguageCode) ? "zh-Hans" : targetLanguageCode.Trim();
        var cleanVoice = voiceName?.Trim() ?? "";
        var cleanInstruction = systemInstruction?.Trim() ?? "";

        using var stream = new MemoryStream();
        using (var writer = new Utf8JsonWriter(stream))
        {
            writer.WriteStartObject();
            writer.WriteStartObject("setup");
            writer.WriteString("model", "models/" + model);
            writer.WriteStartObject("generationConfig");
            writer.WriteStartArray("responseModalities");
            writer.WriteStringValue("AUDIO");
            writer.WriteEndArray();
            if (cleanVoice.Length > 0)
            {
                writer.WriteStartObject("speechConfig");
                writer.WriteStartObject("voiceConfig");
                writer.WriteStartObject("prebuiltVoiceConfig");
                writer.WriteString("voiceName", cleanVoice);
                writer.WriteEndObject();
                writer.WriteEndObject();
                writer.WriteEndObject();
            }
            writer.WriteStartObject("translationConfig");
            writer.WriteString("targetLanguageCode", target);
            writer.WriteBoolean("echoTargetLanguage", echoTargetLanguage);
            writer.WriteEndObject();
            writer.WriteEndObject();
            if (cleanInstruction.Length > 0)
            {
                writer.WriteStartObject("systemInstruction");
                writer.WriteStartArray("parts");
                writer.WriteStartObject();
                writer.WriteString("text", cleanInstruction);
                writer.WriteEndObject();
                writer.WriteEndArray();
                writer.WriteEndObject();
            }
            writer.WriteStartObject("inputAudioTranscription");
            writer.WriteEndObject();
            writer.WriteStartObject("outputAudioTranscription");
            writer.WriteEndObject();
            // Empty object = resumable new session; a handle continues an earlier one.
            writer.WriteStartObject("sessionResumption");
            if (!string.IsNullOrWhiteSpace(resumptionHandle)) writer.WriteString("handle", resumptionHandle);
            writer.WriteEndObject();
            // Sliding-window compression lifts the session length cap for long streams.
            writer.WriteStartObject("contextWindowCompression");
            writer.WriteStartObject("slidingWindow");
            writer.WriteEndObject();
            writer.WriteEndObject();
            writer.WriteEndObject();
            writer.WriteEndObject();
        }
        return Encoding.UTF8.GetString(stream.ToArray());
    }

    public static byte[] BuildRealtimeAudioMessage(byte[] pcm16le)
    {
        using var stream = new MemoryStream();
        using (var writer = new Utf8JsonWriter(stream))
        {
            writer.WriteStartObject();
            writer.WriteStartObject("realtimeInput");
            writer.WriteStartObject("audio");
            writer.WriteBase64String("data", pcm16le);
            writer.WriteString("mimeType", AudioMimeType);
            writer.WriteEndObject();
            writer.WriteEndObject();
            writer.WriteEndObject();
        }
        return stream.ToArray();
    }

    /// <summary>Appends or replaces the key= query parameter; strips stray quotes/whitespace.</summary>
    public static string BuildUrl(string endpoint, string apiKey) =>
        GeminiEndpoint.BuildWebSocketUrl(endpoint, apiKey);

    public static string RedactKey(string url) =>
        GeminiEndpoint.RedactKey(url);

    public void Dispose()
    {
        try
        {
            CloseAsync().GetAwaiter().GetResult();
        }
        catch
        {
        }
    }
}
