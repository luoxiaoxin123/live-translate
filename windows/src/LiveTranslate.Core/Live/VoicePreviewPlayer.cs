using System.Buffers.Binary;
using System.Net.WebSockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using LiveTranslate.Core.Data;
using NAudio.Wave;

namespace LiveTranslate.Core.Live;

public enum VoicePreviewStatus
{
    Idle,
    Loading,
    Playing,
    Error,
}

public sealed record VoicePreviewState(VoicePreviewStatus Status, string VoiceId = "", string Message = "")
{
    public static readonly VoicePreviewState Idle = new(VoicePreviewStatus.Idle);
}

public sealed record VoiceSamplePrompt(string LanguageKey, string UserPrompt);

public sealed record DecodedWavPcm(int SampleRate, byte[] Pcm);

/// <summary>
/// Short preview sentences spoken in the user's current target language so
/// voices are auditioned under realistic translation playback conditions.
/// </summary>
public static class VoicePreviewSamples
{
    private static readonly Dictionary<string, string> LiteralSentences = new(StringComparer.OrdinalIgnoreCase)
    {
        ["zh-hans"] = "你好，这是实时翻译的预设音色试听效果。",
        ["zh-hant"] = "你好，這是即時翻譯的預設音色試聽效果。",
        ["en"] = "Hello, this is a preview of the translated voice.",
        ["ja"] = "こんにちは、こちらはリアルタイム翻訳の音声プレビューです。",
        ["ko"] = "안녕하세요, 실시간 번역 음성 미리듣기입니다.",
        ["es"] = "Hola, esta es una muestra de la voz de traducción en vivo.",
        ["fr"] = "Bonjour, voici un aperçu de la voix de traduction en direct.",
        ["de"] = "Hallo, dies ist eine Vorschau der Übersetzungsstimme.",
        ["ru"] = "Привет, это образец голоса для живого перевода.",
        ["pt-br"] = "Olá, esta é uma prévia da voz de tradução ao vivo.",
        ["pt-pt"] = "Olá, esta é uma pré-visualização da voz de tradução em direto.",
        ["it"] = "Ciao, questa è un'anteprima della voce di traduzione dal vivo.",
        ["ar"] = "مرحبًا، هذه معاينة لصوت الترجمة الفورية.",
        ["hi"] = "नमस्ते, यह लाइव अनुवाद की आवाज़ का पूर्वावलोकन है।",
        ["th"] = "สวัสดี นี่คือตัวอย่างเสียงสำหรับการแปลแบบเรียลไทม์",
        ["vi"] = "Xin chào, đây là bản nghe thử giọng dịch trực tiếp.",
        ["id"] = "Halo, ini adalah pratinjau suara terjemahan langsung.",
        ["tr"] = "Merhaba, bu canlı çeviri sesinin bir önizlemesidir.",
        ["pl"] = "Cześć, to jest próbka głosu tłumaczenia na żywo.",
        ["nl"] = "Hallo, dit is een voorbeeld van de vertaalstem.",
        ["uk"] = "Привіт, це приклад голосу для живого перекладу.",
    };

    public static VoiceSamplePrompt ForTargetLanguage(string? targetLanguageCode)
    {
        var normalized = (targetLanguageCode ?? "").Trim().Replace('_', '-').ToLowerInvariant();
        if (normalized.Length == 0) normalized = "en";

        if (LiteralSentences.TryGetValue(normalized, out var exact))
        {
            return new VoiceSamplePrompt(
                normalized,
                $"Read this exact sentence aloud once, naturally and clearly, with nothing before or after it: {exact}");
        }
        var primary = normalized.Split('-')[0];
        if (LiteralSentences.TryGetValue(primary, out var byPrimary))
        {
            return new VoiceSamplePrompt(
                primary,
                $"Read this exact sentence aloud once, naturally and clearly, with nothing before or after it: {byPrimary}");
        }
        return new VoiceSamplePrompt(
            normalized,
            $"Say one short, natural greeting (about 8 words) in BCP-47 language '{normalized}' introducing yourself as a live translation voice preview. Say only that sentence.");
    }
}

/// <summary>Minimal 16-bit LE mono PCM WAV codec for self-describing local preview cache files.</summary>
public static class PcmWavCodec
{
    public const int HeaderSize = 44;

    public static byte[] Encode(byte[] pcm, int sampleRate)
    {
        var dataSize = pcm.Length;
        var outBytes = new byte[HeaderSize + dataSize];
        var span = outBytes.AsSpan();
        "RIFF"u8.CopyTo(span);
        BinaryPrimitives.WriteInt32LittleEndian(span[4..], 36 + dataSize);
        "WAVE"u8.CopyTo(span[8..]);
        "fmt "u8.CopyTo(span[12..]);
        BinaryPrimitives.WriteInt32LittleEndian(span[16..], 16);
        BinaryPrimitives.WriteInt16LittleEndian(span[20..], 1); // PCM
        BinaryPrimitives.WriteInt16LittleEndian(span[22..], 1); // mono
        BinaryPrimitives.WriteInt32LittleEndian(span[24..], sampleRate);
        BinaryPrimitives.WriteInt32LittleEndian(span[28..], sampleRate * 2);
        BinaryPrimitives.WriteInt16LittleEndian(span[32..], 2); // block align
        BinaryPrimitives.WriteInt16LittleEndian(span[34..], 16); // bits per sample
        "data"u8.CopyTo(span[36..]);
        BinaryPrimitives.WriteInt32LittleEndian(span[40..], dataSize);
        Buffer.BlockCopy(pcm, 0, outBytes, HeaderSize, dataSize);
        return outBytes;
    }

    public static DecodedWavPcm? Decode(byte[] wav)
    {
        if (wav.Length <= HeaderSize) return null;
        var span = wav.AsSpan();
        if (!span[..4].SequenceEqual("RIFF"u8) || !span.Slice(8, 4).SequenceEqual("WAVE"u8))
            return null;

        var format = BinaryPrimitives.ReadInt16LittleEndian(span[20..]);
        var channels = BinaryPrimitives.ReadInt16LittleEndian(span[22..]);
        var sampleRate = BinaryPrimitives.ReadInt32LittleEndian(span[24..]);
        var bits = BinaryPrimitives.ReadInt16LittleEndian(span[34..]);
        if (format != 1 || channels != 1 || bits != 16 || sampleRate is < 8_000 or > 48_000)
            return null;

        var declared = Math.Clamp(BinaryPrimitives.ReadInt32LittleEndian(span[40..]), 0, wav.Length - HeaderSize);
        if (declared <= 0) return null;
        var pcm = new byte[declared];
        Buffer.BlockCopy(wav, HeaderSize, pcm, 0, declared);
        return new DecodedWavPcm(sampleRate, pcm);
    }
}

/// <summary>
/// On-demand voice audition player ("Plan A") backed by <c>gemini-4-live</c> WebSocket
/// with local <c>.wav</c> disk caching (LRU cap: 36 files / 8 MB) and NAudio playback.
/// </summary>
public sealed partial class VoicePreviewPlayer : IDisposable
{
    public const string PreviewModelId = "gemini-4-live";
    private const int DefaultSampleRate = 24_000;
    private const int MaxPreviewPcmBytes = DefaultSampleRate * 2 * 12; // ~12 s safety cap
    private static readonly TimeSpan PreviewTimeout = TimeSpan.FromSeconds(25);
    private const string CacheVersion = "v1";
    private const int MaxCacheFiles = 36;
    private const long MaxCacheBytes = 8L * 1024L * 1024L;

    private readonly string _cacheDir;
    private readonly object _gate = new();
    private CancellationTokenSource? _activeCts;
    private WaveOutEvent? _waveOut;
    private BufferedWaveProvider? _provider;
    private int _deviceRate;
    private long _runSeq;
    private volatile bool _disposed;

    public VoicePreviewState State { get; private set; } = VoicePreviewState.Idle;

    public bool IsActivelyPlaying => State.Status == VoicePreviewStatus.Playing;

    public event Action<VoicePreviewState>? StateChanged;

    public VoicePreviewPlayer(string? cacheDir = null)
    {
        _cacheDir = cacheDir ?? Path.Combine(UserSettingsRepository.DefaultDirectory(), "voice_previews");
    }

    public bool IsCached(string? voiceId, string? targetLanguageCode)
    {
        var cleaned = voiceId?.Trim() ?? "";
        if (cleaned.Length == 0) return false;
        var sample = VoicePreviewSamples.ForTargetLanguage(targetLanguageCode);
        var path = CacheFilePath(cleaned, sample.LanguageKey);
        try
        {
            var info = new FileInfo(path);
            return info.Exists && info.Length > PcmWavCodec.HeaderSize;
        }
        catch
        {
            return false;
        }
    }

    public void TogglePreview(
        string voiceId,
        string targetLanguageCode,
        string wsEndpoint,
        IEnumerable<string> apiKeys,
        double volume,
        string emptyKeyMessage = "API key is empty",
        string unsupportedVoiceMessage = "Custom voices (voice_ / voicekey_) are not supported by Live Translate",
        Action<string>? onKeyFailed = null,
        Action? onCached = null)
    {
        if (_disposed) return;
        var cleaned = voiceId.Trim();
        if (cleaned.Length == 0) return;

        var current = State;
        if (current.VoiceId.Equals(cleaned, StringComparison.OrdinalIgnoreCase)
            && current.Status is VoicePreviewStatus.Loading or VoicePreviewStatus.Playing)
        {
            Stop();
            return;
        }

        if (UserSettings.IsUnsupportedCustomVoiceId(cleaned))
        {
            Stop();
            SetState(new VoicePreviewState(VoicePreviewStatus.Error, cleaned, unsupportedVoiceMessage));
            return;
        }

        Stop();
        var effectiveVolume = volume <= 0.05 ? 0.8f : (float)Math.Clamp(volume, 0.1, 1.0);
        var sample = VoicePreviewSamples.ForTargetLanguage(targetLanguageCode);
        var cachePath = CacheFilePath(cleaned, sample.LanguageKey);
        var keyList = apiKeys.Select(k => k.Trim()).Where(k => k.Length > 0).Distinct(StringComparer.Ordinal).ToList();

        CancellationTokenSource cts;
        long seq;
        lock (_gate)
        {
            cts = new CancellationTokenSource();
            _activeCts = cts;
            seq = ++_runSeq;
        }

        _ = Task.Run(() => RunPreviewAsync(
            seq, cleaned, sample, cachePath, wsEndpoint, keyList, effectiveVolume,
            emptyKeyMessage, onKeyFailed, onCached, cts.Token));
    }

    public void ClearError()
    {
        if (State.Status == VoicePreviewStatus.Error)
        {
            SetState(VoicePreviewState.Idle);
        }
    }

    public void Stop()
    {
        CancellationTokenSource? toCancel;
        lock (_gate)
        {
            _runSeq++;
            toCancel = _activeCts;
            _activeCts = null;
            DisposeDeviceLocked();
        }
        try { toCancel?.Cancel(); } catch { }
        SetState(VoicePreviewState.Idle);
    }

    private async Task RunPreviewAsync(
        long seq,
        string voiceId,
        VoiceSamplePrompt sample,
        string cachePath,
        string wsEndpoint,
        List<string> keys,
        float volume,
        string emptyKeyMessage,
        Action<string>? onKeyFailed,
        Action? onCached,
        CancellationToken ct)
    {
        try
        {
            if (File.Exists(cachePath))
            {
                DecodedWavPcm? decoded = null;
                try { decoded = PcmWavCodec.Decode(await File.ReadAllBytesAsync(cachePath, ct).ConfigureAwait(false)); }
                catch when (!ct.IsCancellationRequested) { }

                if (decoded != null)
                {
                    try { File.SetLastWriteTimeUtc(cachePath, DateTime.UtcNow); } catch { }
                    if (!IsCurrent(seq)) return;
                    SetState(new VoicePreviewState(VoicePreviewStatus.Playing, voiceId));
                    EnqueueAudio(decoded.Pcm, decoded.SampleRate, volume);
                    await DrainDeviceAsync(seq, decoded.Pcm.Length, decoded.SampleRate, ct).ConfigureAwait(false);
                    if (IsCurrent(seq)) SetState(VoicePreviewState.Idle);
                    return;
                }
                try { File.Delete(cachePath); } catch { }
            }

            if (keys.Count == 0)
            {
                if (IsCurrent(seq))
                    SetState(new VoicePreviewState(VoicePreviewStatus.Error, voiceId, emptyKeyMessage));
                return;
            }

            SetState(new VoicePreviewState(VoicePreviewStatus.Loading, voiceId));
            var lastError = "Preview failed";

            foreach (var key in keys)
            {
                ct.ThrowIfCancellationRequested();
                var (ok, cached, error) = await StreamAndCacheAsync(
                    seq, voiceId, sample, wsEndpoint, key, volume, cachePath, ct).ConfigureAwait(false);
                if (!IsCurrent(seq)) return;
                if (ok)
                {
                    if (cached) onCached?.Invoke();
                    SetState(VoicePreviewState.Idle);
                    return;
                }
                lastError = error;
                if (LiveTranslateClient.IsKeyError(error))
                {
                    onKeyFailed?.Invoke(key);
                    continue;
                }
                break;
            }

            if (IsCurrent(seq))
                SetState(new VoicePreviewState(VoicePreviewStatus.Error, voiceId, lastError));
        }
        catch (OperationCanceledException)
        {
        }
        catch (Exception ex)
        {
            if (IsCurrent(seq))
                SetState(new VoicePreviewState(VoicePreviewStatus.Error, voiceId, ex.Message));
        }
        finally
        {
            lock (_gate)
            {
                if (_runSeq == seq) DisposeDeviceLocked();
            }
        }
    }

    private async Task<(bool Ok, bool Cached, string Error)> StreamAndCacheAsync(
        long seq,
        string voiceId,
        VoiceSamplePrompt sample,
        string wsEndpoint,
        string apiKey,
        float volume,
        string cachePath,
        CancellationToken ct)
    {
        using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeoutCts.CancelAfter(PreviewTimeout);
        var token = timeoutCts.Token;

        using var socket = new ClientWebSocket();
        using var recorded = new MemoryStream(DefaultSampleRate * 2 * 4);
        var recordedRate = DefaultSampleRate;
        var startedPlaying = false;
        string? serverError = null;
        var completedCleanly = false;

        try
        {
            var url = GeminiEndpoint.BuildWebSocketUrl(wsEndpoint, apiKey);
            await socket.ConnectAsync(new Uri(url), token).ConfigureAwait(false);
            var setupBytes = Encoding.UTF8.GetBytes(BuildSetupMessage(voiceId));
            await socket.SendAsync(setupBytes, WebSocketMessageType.Text, true, token).ConfigureAwait(false);

            var buffer = new byte[32 * 1024];
            using var frame = new MemoryStream();
            var stopReceiving = false;

            while (!stopReceiving && socket.State == WebSocketState.Open && !token.IsCancellationRequested)
            {
                frame.SetLength(0);
                WebSocketReceiveResult result;
                do
                {
                    result = await socket.ReceiveAsync(buffer, token).ConfigureAwait(false);
                    if (result.MessageType == WebSocketMessageType.Close)
                    {
                        serverError ??= string.IsNullOrWhiteSpace(result.CloseStatusDescription)
                            ? $"code {(int?)result.CloseStatus ?? 0}"
                            : result.CloseStatusDescription;
                        stopReceiving = true;
                        break;
                    }
                    frame.Write(buffer, 0, result.Count);
                } while (!result.EndOfMessage);

                if (stopReceiving) break;

                var text = Encoding.UTF8.GetString(frame.GetBuffer(), 0, (int)frame.Length);
                if (string.IsNullOrWhiteSpace(text)) continue;

                using var doc = JsonDocument.Parse(text);
                var root = doc.RootElement;
                if (root.ValueKind != JsonValueKind.Object) continue;

                if (root.TryGetProperty("setupComplete", out _) || root.TryGetProperty("setup_complete", out _))
                {
                    var promptBytes = Encoding.UTF8.GetBytes(BuildPromptMessage(sample));
                    await socket.SendAsync(promptBytes, WebSocketMessageType.Text, true, token).ConfigureAwait(false);
                    continue;
                }

                if (root.TryGetProperty("error", out var errObj) && errObj.ValueKind == JsonValueKind.Object)
                {
                    var st = errObj.TryGetProperty("status", out var sp) ? sp.GetString() : null;
                    var msg = errObj.TryGetProperty("message", out var mp) ? mp.GetString() : null;
                    var combined = string.Join(": ", new[] { st, msg }.Where(s => !string.IsNullOrWhiteSpace(s)));
                    serverError = string.IsNullOrEmpty(combined) ? errObj.GetRawText() : combined;
                    break;
                }

                if (!TryGet(root, out var sc, "serverContent", "server_content")) continue;

                if (TryGet(sc, out var mt, "modelTurn", "model_turn")
                    && mt.TryGetProperty("parts", out var parts)
                    && parts.ValueKind == JsonValueKind.Array)
                {
                    foreach (var part in parts.EnumerateArray())
                    {
                        if (!TryGet(part, out var inline, "inlineData", "inline_data")) continue;
                        if (!inline.TryGetProperty("data", out var dataProp) || dataProp.ValueKind != JsonValueKind.String)
                            continue;
                        var b64 = dataProp.GetString();
                        if (string.IsNullOrWhiteSpace(b64)) continue;

                        string? mime = null;
                        if (TryGet(inline, out var mimeProp, "mimeType", "mime_type") && mimeProp.ValueKind == JsonValueKind.String)
                            mime = mimeProp.GetString();
                        var rate = ParseSampleRate(mime) ?? DefaultSampleRate;

                        byte[] pcm;
                        try { pcm = Convert.FromBase64String(b64); }
                        catch (FormatException) { continue; }
                        if (pcm.Length == 0) continue;

                        var remaining = MaxPreviewPcmBytes - (int)recorded.Length;
                        if (remaining <= 0)
                        {
                            completedCleanly = true;
                            stopReceiving = true;
                            break;
                        }
                        if (pcm.Length > remaining)
                        {
                            var even = remaining & ~1;
                            if (even <= 0)
                            {
                                completedCleanly = true;
                                stopReceiving = true;
                                break;
                            }
                            pcm = pcm[..even];
                        }

                        recordedRate = rate;
                        recorded.Write(pcm, 0, pcm.Length);
                        if (!startedPlaying)
                        {
                            startedPlaying = true;
                            if (IsCurrent(seq))
                                SetState(new VoicePreviewState(VoicePreviewStatus.Playing, voiceId));
                        }
                        EnqueueAudio(pcm, rate, volume);
                        if (recorded.Length >= MaxPreviewPcmBytes)
                        {
                            completedCleanly = true;
                            stopReceiving = true;
                            break;
                        }
                    }
                }

                if (stopReceiving) break;

                var turnDone = TryGet(sc, out var tc, "turnComplete", "turn_complete") && tc.ValueKind == JsonValueKind.True;
                var genDone = TryGet(sc, out var gc, "generationComplete", "generation_complete") && gc.ValueKind == JsonValueKind.True;
                if (turnDone || genDone)
                {
                    completedCleanly = true;
                    break;
                }
            }

            if (socket.State == WebSocketState.Open)
            {
                try
                {
                    using var closeCts = new CancellationTokenSource(TimeSpan.FromSeconds(1));
                    await socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "preview done", closeCts.Token).ConfigureAwait(false);
                }
                catch { }
            }
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        {
            if (recorded.Length == 0)
            {
                return (false, false, $"Timed out after {(int)PreviewTimeout.TotalSeconds}s");
            }
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            if (recorded.Length == 0)
            {
                var inner = ex;
                while (inner.InnerException != null) inner = inner.InnerException;
                return (false, false, inner.Message);
            }
        }

        if (recorded.Length == 0)
        {
            return (false, false, serverError ?? $"No audio returned for voice \"{voiceId}\"");
        }

        var didCache = false;
        if (completedCleanly && serverError == null)
        {
            didCache = WriteWavCache(cachePath, recorded.ToArray(), recordedRate);
        }

        await DrainDeviceAsync(seq, (int)recorded.Length, recordedRate, ct).ConfigureAwait(false);
        return (true, didCache, "");
    }

    private void EnqueueAudio(byte[] pcm, int sampleRate, float volume)
    {
        lock (_gate)
        {
            if (_disposed) return;
            if (_provider == null || _waveOut == null || _deviceRate != sampleRate)
            {
                DisposeDeviceLocked();
                _provider = new BufferedWaveProvider(new WaveFormat(sampleRate, 16, 1))
                {
                    BufferDuration = TimeSpan.FromSeconds(20),
                    DiscardOnBufferOverflow = true,
                };
                _waveOut = new WaveOutEvent { DesiredLatency = 150 };
                _waveOut.Init(_provider);
                _waveOut.Volume = Math.Clamp(volume, 0f, 1f);
                _waveOut.Play();
                _deviceRate = sampleRate;
            }
            _provider.AddSamples(pcm, 0, pcm.Length);
            if (_waveOut.PlaybackState != PlaybackState.Playing) _waveOut.Play();
        }
    }

    private async Task DrainDeviceAsync(long seq, int totalBytes, int sampleRate, CancellationToken ct)
    {
        var maxWaitMs = (int)Math.Clamp((totalBytes / 2.0 / Math.Max(8000, sampleRate)) * 1000.0 + 1200.0, 300, 15_000);
        var deadline = Environment.TickCount64 + maxWaitMs;
        while (IsCurrent(seq) && Environment.TickCount64 < deadline)
        {
            int buffered;
            lock (_gate) buffered = _provider?.BufferedBytes ?? 0;
            if (buffered <= 0)
            {
                await Task.Delay(180, ct).ConfigureAwait(false);
                break;
            }
            await Task.Delay(40, ct).ConfigureAwait(false);
        }
    }

    private void DisposeDeviceLocked()
    {
        try { _waveOut?.Stop(); } catch { }
        try { _waveOut?.Dispose(); } catch { }
        _waveOut = null;
        _provider = null;
        _deviceRate = 0;
    }

    private bool IsCurrent(long seq)
    {
        lock (_gate) return !_disposed && _runSeq == seq;
    }

    private void SetState(VoicePreviewState next)
    {
        State = next;
        StateChanged?.Invoke(next);
    }

    private string CacheFilePath(string voiceId, string languageKey)
    {
        var input = $"{CacheVersion}|{voiceId.ToLowerInvariant()}|{languageKey.ToLowerInvariant()}";
        var hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(input)))[..24].ToLowerInvariant();
        return Path.Combine(_cacheDir, $"vp_{hash}.wav");
    }

    private bool WriteWavCache(string path, byte[] pcm, int sampleRate)
    {
        try
        {
            Directory.CreateDirectory(_cacheDir);
            var wav = PcmWavCodec.Encode(pcm, sampleRate);
            var tmp = path + ".tmp";
            File.WriteAllBytes(tmp, wav);
            File.Move(tmp, path, overwrite: true);
            PruneCache();
            return true;
        }
        catch
        {
            return false;
        }
    }

    private void PruneCache()
    {
        try
        {
            var files = new DirectoryInfo(_cacheDir).GetFiles("*.wav");
            var totalBytes = files.Sum(f => f.Length);
            if (files.Length <= MaxCacheFiles && totalBytes <= MaxCacheBytes) return;
            var count = files.Length;
            foreach (var file in files.OrderBy(f => f.LastWriteTimeUtc))
            {
                if (count <= MaxCacheFiles && totalBytes <= MaxCacheBytes) break;
                var len = file.Length;
                try
                {
                    file.Delete();
                    count--;
                    totalBytes -= len;
                }
                catch { }
            }
        }
        catch { }
    }

    private static int? ParseSampleRate(string? mimeType)
    {
        if (string.IsNullOrWhiteSpace(mimeType)) return null;
        var match = RateRegex().Match(mimeType);
        if (!match.Success || !int.TryParse(match.Groups[1].Value, out var rate)) return null;
        return rate is >= 8_000 and <= 48_000 ? rate : null;
    }

    private static bool TryGet(JsonElement el, out JsonElement value, string camel, string snake) =>
        el.TryGetProperty(camel, out value) || el.TryGetProperty(snake, out value);

    public static string BuildSetupMessage(string voiceName)
    {
        using var stream = new MemoryStream();
        using (var writer = new Utf8JsonWriter(stream))
        {
            writer.WriteStartObject();
            writer.WriteStartObject("setup");
            writer.WriteString("model", $"models/{PreviewModelId}");
            writer.WriteStartObject("generationConfig");
            writer.WriteStartArray("responseModalities");
            writer.WriteStringValue("AUDIO");
            writer.WriteEndArray();
            writer.WriteStartObject("speechConfig");
            writer.WriteStartObject("voiceConfig");
            writer.WriteStartObject("prebuiltVoiceConfig");
            writer.WriteString("voiceName", voiceName.Trim());
            writer.WriteEndObject();
            writer.WriteEndObject();
            writer.WriteEndObject();
            writer.WriteEndObject();
            writer.WriteStartObject("systemInstruction");
            writer.WriteStartArray("parts");
            writer.WriteStartObject();
            writer.WriteString(
                "text",
                "You are a voice preview narrator. Read the requested short sentence aloud once, naturally and clearly, with no extra commentary or preface.");
            writer.WriteEndObject();
            writer.WriteEndArray();
            writer.WriteEndObject();
            writer.WriteEndObject();
            writer.WriteEndObject();
        }
        return Encoding.UTF8.GetString(stream.ToArray());
    }

    public static string BuildPromptMessage(VoiceSamplePrompt sample)
    {
        using var stream = new MemoryStream();
        using (var writer = new Utf8JsonWriter(stream))
        {
            writer.WriteStartObject();
            writer.WriteStartObject("clientContent");
            writer.WriteStartArray("turns");
            writer.WriteStartObject();
            writer.WriteString("role", "user");
            writer.WriteStartArray("parts");
            writer.WriteStartObject();
            writer.WriteString("text", sample.UserPrompt);
            writer.WriteEndObject();
            writer.WriteEndArray();
            writer.WriteEndObject();
            writer.WriteEndArray();
            writer.WriteBoolean("turnComplete", true);
            writer.WriteEndObject();
            writer.WriteEndObject();
        }
        return Encoding.UTF8.GetString(stream.ToArray());
    }

    public void Dispose()
    {
        _disposed = true;
        Stop();
    }

    [GeneratedRegex(@"rate=(\d+)", RegexOptions.IgnoreCase)]
    private static partial Regex RateRegex();
}
