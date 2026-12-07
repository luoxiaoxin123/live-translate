using LiveTranslate.App.Localization;
using LiveTranslate.App.Views;
using LiveTranslate.Core.Audio;
using LiveTranslate.Core.Data;
using LiveTranslate.Core.Export;
using LiveTranslate.Core.Live;
using LiveTranslate.Core.Text;
using Microsoft.UI.Dispatching;

namespace LiveTranslate.App.Services;

public enum SessionStatus
{
    Idle,
    Starting,
    Running,
    Reconnecting,
    Stopped,
    Error,
}

/// <summary>
/// Orchestrates one subtitle session: audio capture → Live API client → overlay subtitles,
/// translated-audio playback and transcript accumulation. All public state is mutated on the
/// UI thread; client/capture callbacks are marshaled through the DispatcherQueue.
/// </summary>
public sealed class SubtitleSessionService
{
    private readonly UserSettingsRepository _settings;
    private readonly ApiKeyStore _keys;
    private readonly VoicePreviewPlayer _previewPlayer;
    private readonly DispatcherQueue _dispatcher;

    private volatile LiveTranslateClient? _client;
    private SystemAudioCapturer? _systemCapturer;
    private MicAudioCapturer? _micCapturer;
    private PcmMixer? _mixer;
    private TranslatedAudioPlayer? _player;
    private OverlayWindow? _overlay;
    private bool _captureStarted;

    private readonly TranscriptAccumulator _overlayInput = new(800);
    private readonly TranscriptAccumulator _overlayOutput = new(800);
    private readonly TranscriptAccumulator _fullInput = new(200_000);
    private readonly TranscriptAccumulator _fullOutput = new(200_000);

    // Input already in the target language → one caption line and no echoed voice. Updated on the
    // client's receive thread under its own lock (in order with the audio chunks it gates).
    private readonly SameLanguageCaptionMode _sameLanguage = new();
    private volatile string _targetLanguage = Languages.CanonicalOrDefault(null);
    private string _sessionSystemInstruction = "";
    private string _sessionVoiceName = "";

    public SessionStatus Status { get; private set; } = SessionStatus.Idle;
    public string StatusMessage { get; private set; } = "";
    public string InputPreview { get; private set; } = "";
    public string OutputPreview { get; private set; } = "";
    public bool CanExport { get; private set; }
    public string LastInputFull { get; private set; } = "";
    public string LastOutputFull { get; private set; } = "";
    private DateTime _lastStoppedAt;

    public bool IsActive => Status is SessionStatus.Starting or SessionStatus.Running or SessionStatus.Reconnecting;

    /// <summary>Raised on the UI thread whenever status changes.</summary>
    public event Action? StateChanged;

    /// <summary>Raised on the UI thread when caption previews change (not status/buttons).</summary>
    public event Action? TranscriptChanged;

    public SubtitleSessionService(
        UserSettingsRepository settings,
        ApiKeyStore keys,
        VoicePreviewPlayer previewPlayer,
        DispatcherQueue dispatcher)
    {
        _settings = settings;
        _keys = keys;
        _previewPlayer = previewPlayer;
        _dispatcher = dispatcher;
        _settings.SettingsChanged += OnSettingsChanged;
    }

    private static readonly string LogPath =
        Path.Combine(UserSettingsRepository.DefaultDirectory(), "session.log");

    private int _loggedInputs;
    private int _loggedOutputs;
    private int _transcriptFlushScheduled;
    private DispatcherQueueTimer? _transcriptTimer;
    private DispatcherQueueTimer? _stableTimer;

    private string? _currentApiKey;
    private bool _reconnectInFlight;
    private int _unexpectedReconnects;
    // Keys that failed since the last successful setup; once all have, give up.
    private readonly HashSet<string> _failedKeys = new();
    private CancellationTokenSource? _reconnectCts;

    // Latest server-issued session handle; reconnects pass it so the same session continues.
    private volatile string? _resumptionHandle;
    // True while a connection carrying a handle has not reached setupComplete yet.
    private volatile bool _resumePending;

    private const int MaxUnexpectedReconnects = 5;
    private static readonly TimeSpan StableAfter = TimeSpan.FromSeconds(30);

    private static void Log(string message)
    {
        try
        {
            File.AppendAllText(LogPath, $"{DateTime.Now:HH:mm:ss.fff} {message}\r\n");
        }
        catch
        {
        }
    }

    private static void RotateLogIfLarge()
    {
        try
        {
            var info = new FileInfo(LogPath);
            if (info.Exists && info.Length > 256 * 1024) info.Delete();
        }
        catch
        {
        }
    }

    public async Task StartAsync()
    {
        if (IsActive) return;

        var apiKey = _keys.ActiveKey();
        if (apiKey == null)
        {
            SetStatus(SessionStatus.Error, L.NoApiKey);
            return;
        }

        _overlayInput.Reset();
        _overlayOutput.Reset();
        _fullInput.Reset();
        _fullOutput.Reset();
        InputPreview = "";
        OutputPreview = "";
        CanExport = false;
        _captureStarted = false;
        _loggedInputs = 0;
        _loggedOutputs = 0;
        _unexpectedReconnects = 0;
        _reconnectInFlight = false;
        _failedKeys.Clear();
        _currentApiKey = apiKey;
        _resumptionHandle = null;
        _resumePending = false;
        lock (_sameLanguage) _sameLanguage.Reset();
        RotateLogIfLarge();

        var settings = _settings.Current;
        _targetLanguage = Languages.CanonicalOrDefault(settings.TargetLanguageCode);
        _sessionSystemInstruction = UserSettings.NormalizeSystemInstruction(settings.SystemInstruction);
        var rawVoice = settings.VoiceName?.Trim() ?? "";
        _sessionVoiceName = UserSettings.IsUnsupportedCustomVoiceId(rawVoice) ? "" : rawVoice;
        Log($"start target={_targetLanguage} voice={(_sessionVoiceName.Length > 0 ? _sessionVoiceName : "default")} promptChars={_sessionSystemInstruction.Length}");
        SetStatus(SessionStatus.Starting, "");

        _player = new TranslatedAudioPlayer();
        _player.SetVolume((float)settings.TranslatedVolume);
        ApplyTranslatedAudioEnabled(settings);

        _overlay = new OverlayWindow(_settings);
        // The overlay is the caption surface: closing it ends the session (transcripts stay exportable).
        _overlay.CloseRequested += () => _ = StopAsync(L.ClosedFromOverlay);
        _overlay.ShowNoActivate();

        var client = BindClient();
        _client = client;

        await client.ConnectAsync(BuildSessionConfig(settings, apiKey));
    }

    // Echo stays on (the SessionConfig default): without it, speech already in the target language
    // yields no captions at all. Such sessions collapse to one line and mute the echo instead.
    private SessionConfig BuildSessionConfig(UserSettings settings, string apiKey) =>
        new(
            settings.Endpoint,
            apiKey,
            settings.ModelId,
            _targetLanguage,
            ResumptionHandle: _resumptionHandle,
            SystemInstruction: _sessionSystemInstruction,
            VoiceName: _sessionVoiceName);

    private LiveTranslateClient BindClient()
    {
        var client = new LiveTranslateClient();
        client.StateChanged += (state, message) => OnClientStateChanged(client, state, message);
        client.GoAwayReceived += timeLeft => OnGoAway(client, timeLeft);
        client.ResumptionHandleUpdated += handle =>
        {
            if (!ReferenceEquals(_client, client)) return;
            if (_resumptionHandle == null) Log("session resumption handle received");
            _resumptionHandle = handle;
        };
        client.InputTranscript += (text, languageCode) => OnTranscript(client, text, languageCode, isInput: true);
        client.OutputTranscript += (text, _) => OnTranscript(client, text, null, isInput: false);
        client.AudioChunk += (pcm, mime) =>
        {
            // Same-language echo just repeats the original audio — never play it.
            if (ReferenceEquals(_client, client) && !_sameLanguage.Enabled) _player?.PlayPcm(pcm, mime);
        };
        client.ErrorOccurred += message => _dispatcher.TryEnqueue(() =>
        {
            if (ReferenceEquals(_client, client) && IsActive)
            {
                StatusMessage = message;
                StateChanged?.Invoke();
            }
        });
        return client;
    }

    private void ForwardPcm(byte[] pcm) => _client?.SendPcm16Le(pcm);

    private bool _finalizing;

    public async Task StopAsync(string message = "")
    {
        if (Status is SessionStatus.Idle or SessionStatus.Stopped) return;
        if (_finalizing) return;
        _finalizing = true;
        try
        {
            await TearDownAsync();
            KeepLastSession();
            SetStatus(SessionStatus.Stopped, message);
        }
        finally
        {
            _finalizing = false;
        }
    }

    public async Task ShutdownAsync()
    {
        _previewPlayer.Dispose();
        await TearDownAsync();
        _settings.Flush();
    }

    public async Task<(bool Ok, string Message)> ExportLastSessionAsync()
    {
        var source = LastInputFull;
        var translation = LastOutputFull;
        var stoppedAt = _lastStoppedAt == default ? DateTime.Now : _lastStoppedAt;
        var chinese = L.IsChinese;
        try
        {
            // Formatting a long transcript and writing the file stay off the UI thread.
            var path = await Task.Run(() =>
            {
                var markdown = MarkdownExporter.BuildMarkdown(
                    SentenceLineBreaker.Format(source),
                    SentenceLineBreaker.Format(translation),
                    stoppedAt,
                    chinese);
                return MarkdownExporter.SaveToDownloads(markdown, stoppedAt, chinese: chinese);
            });
            return (true, L.ExportedTo(path));
        }
        catch (Exception ex)
        {
            return (false, L.ExportFailed(ex.Message));
        }
    }

    private void KeepLastSession()
    {
        LastInputFull = _fullInput.Text;
        var output = _fullOutput.Text;
        // A same-language session may have no separate translation; its source is the result.
        LastOutputFull = string.IsNullOrWhiteSpace(output) && _sameLanguage.Enabled ? LastInputFull : output;
        CanExport = LastInputFull.Length > 0 || LastOutputFull.Length > 0;
        _lastStoppedAt = DateTime.Now;

        if (CanExport)
        {
            var inClean = LastInputFull.Trim();
            var outClean = LastOutputFull.Trim();
            var showSeparateSource = !_sameLanguage.Enabled
                && inClean.Length > 0
                && outClean.Length > 0
                && !string.Equals(inClean, outClean, StringComparison.Ordinal);
            InputPreview = showSeparateSource ? SentenceLineBreaker.Format(Tail(LastInputFull, 240)) : "";
            OutputPreview = SentenceLineBreaker.Format(Tail(outClean.Length > 0 ? LastOutputFull : LastInputFull, 300));
            TranscriptChanged?.Invoke();
        }
    }

    private void OnClientStateChanged(LiveTranslateClient client, LiveConnectionState state, string? message)
    {
        _dispatcher.TryEnqueue(() =>
        {
            if (!ReferenceEquals(_client, client)) return;

            switch (state)
            {
                case LiveConnectionState.Ready:
                    OnClientReady();
                    break;

                case LiveConnectionState.Failed:
                    HandleDisconnect(client, message ?? "Connection failed.");
                    break;

                case LiveConnectionState.Closed when IsActive:
                    HandleDisconnect(client, message ?? "");
                    break;
            }
        });
    }

    private void OnClientReady()
    {
        _reconnectInFlight = false;
        _failedKeys.Clear();
        if (_resumePending)
        {
            _resumePending = false;
            Log("session resumed");
        }
        if (!_captureStarted)
        {
            StartCapturePipeline();
            return;
        }

        SetStatus(SessionStatus.Running, _systemCapturer is { UsingProcessExclude: false } ? L.UsingClassicLoopback : "");
        ArmStableTimer();
    }

    private void OnGoAway(LiveTranslateClient client, TimeSpan? timeLeft)
    {
        _dispatcher.TryEnqueue(() =>
        {
            if (!ReferenceEquals(_client, client) || _finalizing || !IsActive) return;
            Log($"goAway timeLeft={timeLeft}");
            _ = ReconnectAsync(expected: true, reason: "");
        });
    }

    private void HandleDisconnect(LiveTranslateClient client, string message)
    {
        if (!ReferenceEquals(_client, client) || _finalizing || !IsActive) return;

        if (_resumePending)
        {
            // The resumed connection died before setup completed (e.g. an expired or rejected
            // handle). Retry as a new session so a stale handle can't trap us in a retry loop.
            _resumePending = false;
            _resumptionHandle = null;
            Log("resume failed before setup; next attempt starts a new session");
        }

        if (LiveTranslateClient.IsKeyError(message) && FailOverKey(message))
            return;

        if (!LiveTranslateClient.IsReconnectableFailure(message))
        {
            _ = FailSessionAsync(message);
            return;
        }

        _reconnectInFlight = false;
        _ = ReconnectAsync(expected: false, reason: message);
    }

    /// <summary>
    /// The current key is invalid or out of quota: switch to the next stored key right away
    /// (no backoff, no retry budget). False when every key has failed — the caller then
    /// handles the error as usual (fatal or ordinary retry).
    /// </summary>
    private bool FailOverKey(string message)
    {
        if (_currentApiKey == null) return false;
        _failedKeys.Add(_currentApiKey);
        var next = _keys.FailoverFrom(_currentApiKey);
        if (next == null || _failedKeys.Contains(next)) return false;

        Log("API key failed; switching to the next key");
        _currentApiKey = next;
        // A handle belongs to the old key's project; start a new session.
        _resumptionHandle = null;
        _reconnectInFlight = false;
        _ = ReconnectAsync(expected: false, reason: L.SwitchingKey(message), keySwitch: true);
        return true;
    }

    private async Task ReconnectAsync(bool expected, string reason, bool keySwitch = false)
    {
        if (_finalizing || !IsActive) return;
        if (_reconnectInFlight) return;
        _reconnectInFlight = true;

        if (!expected && !keySwitch)
        {
            _unexpectedReconnects++;
            if (_unexpectedReconnects > MaxUnexpectedReconnects)
            {
                _reconnectInFlight = false;
                await FailSessionAsync(L.ReconnectGaveUp);
                return;
            }
        }

        // goAway is the planned ~10-minute connection rotation, not a failure: switch quietly and
        // keep showing Running. Audio captured meanwhile is buffered and replayed after setup.
        if (!expected) SetStatus(SessionStatus.Reconnecting, reason);
        Log($"reconnect expected={expected} unexpected={_unexpectedReconnects}");

        var delay = expected || keySwitch || _unexpectedReconnects <= 0
            ? TimeSpan.Zero
            : TimeSpan.FromSeconds(Math.Min(16, Math.Pow(2, _unexpectedReconnects - 1)));

        var old = _client;
        var replacement = BindClient();
        _client = replacement;
        // Capture now feeds the replacement; carry over what the old client buffered since its
        // connection stopped taking audio (goAway / drop) so the handover loses no speech.
        if (old != null) replacement.TakePendingAudioFrom(old);

        var cts = new CancellationTokenSource();
        _reconnectCts?.Cancel();
        _reconnectCts = cts;

        try
        {
            if (old != null)
            {
                try { await old.CloseAsync().ConfigureAwait(false); } catch { }
            }

            if (delay > TimeSpan.Zero)
                await Task.Delay(delay, cts.Token).ConfigureAwait(false);

            if (_finalizing || !ReferenceEquals(_client, replacement) || cts.IsCancellationRequested)
            {
                _reconnectInFlight = false;
                return;
            }

            var settings = _settings.Current;
            var key = _currentApiKey;

            if (string.IsNullOrEmpty(key))
            {
                _reconnectInFlight = false;
                _dispatcher.TryEnqueue(() => _ = FailSessionAsync(L.NoApiKey));
                return;
            }

            var config = BuildSessionConfig(settings, key);
            _resumePending = config.ResumptionHandle != null;
            Log($"reconnect connecting resume={_resumePending}");
            await replacement.ConnectAsync(config).ConfigureAwait(false);

            if (_finalizing || !ReferenceEquals(_client, replacement))
            {
                try { await replacement.CloseAsync().ConfigureAwait(false); } catch { }
                _reconnectInFlight = false;
            }
        }
        catch (OperationCanceledException)
        {
            _reconnectInFlight = false;
        }
        catch (Exception ex)
        {
            _reconnectInFlight = false;
            _dispatcher.TryEnqueue(() =>
            {
                if (!_finalizing && ReferenceEquals(_client, replacement))
                    _ = FailSessionAsync(ex.Message);
            });
        }
    }

    private void ArmStableTimer()
    {
        _stableTimer ??= _dispatcher.CreateTimer();
        _stableTimer.Stop();
        _stableTimer.Interval = StableAfter;
        _stableTimer.IsRepeating = false;
        _stableTimer.Tick -= OnStableTick;
        _stableTimer.Tick += OnStableTick;
        _stableTimer.Start();
    }

    private void OnStableTick(DispatcherQueueTimer sender, object args) => _unexpectedReconnects = 0;

    private async Task FailSessionAsync(string message)
    {
        // A manual Stop may already be finalizing on this (UI) thread — don't fight over the final status.
        if (_finalizing) return;
        _finalizing = true;
        try
        {
            await TearDownAsync();
            KeepLastSession();
            SetStatus(SessionStatus.Error, message);
        }
        finally
        {
            _finalizing = false;
        }
    }

    private void StartCapturePipeline()
    {
        if (_captureStarted) return;
        _captureStarted = true;
        var mode = _settings.Current.AudioSourceMode;

        // Capture start-up joins device/COM threads — keep it off the UI thread.
        // The capturers are built as locals and only published to the fields on the UI
        // thread, where teardown also runs: either the session is still current and takes
        // ownership, or they are disposed immediately (no leaked live microphone).
        _ = Task.Run(() =>
        {
            SystemAudioCapturer? system = null;
            MicAudioCapturer? mic = null;
            PcmMixer? mixer = null;
            var warning = "";
            try
            {
                Action<string> onCaptureError = message => _dispatcher.TryEnqueue(() =>
                {
                    if (!_finalizing && IsActive) _ = FailSessionAsync(L.CaptureStopped(message));
                });

                if (mode.NeedsSystemAudio())
                {
                    system = new SystemAudioCapturer
                    {
                        ShouldMuteOutgoing = () => _player?.IsActivelyPlaying == true || _previewPlayer.IsActivelyPlaying,
                        OnCaptureError = onCaptureError,
                    };
                }
                if (mode.NeedsMicrophone())
                {
                    mic = new MicAudioCapturer { OnCaptureError = onCaptureError };
                }

                if (mode == AudioSourceMode.MediaAndMic)
                {
                    var localMixer = new PcmMixer(mixed => ForwardPcm(mixed));
                    mixer = localMixer;
                    system!.Start(pcm => localMixer.OfferMedia(pcm));
                    mic!.Start(pcm => localMixer.OfferMic(pcm));
                }
                else if (mode == AudioSourceMode.Media)
                {
                    system!.Start(pcm => ForwardPcm(pcm));
                }
                else
                {
                    mic!.Start(pcm => ForwardPcm(pcm));
                }

                if (system != null)
                {
                    Log($"system capture: processExclude={system.UsingProcessExclude}");
                    if (!system.UsingProcessExclude) warning = L.UsingClassicLoopback;
                }
            }
            catch (Exception ex)
            {
                try { system?.Dispose(); } catch { }
                try { mic?.Dispose(); } catch { }
                _dispatcher.TryEnqueue(() =>
                {
                    if (!_finalizing && IsActive) _ = FailSessionAsync(L.CaptureFailed(ex.Message));
                });
                return;
            }

            _dispatcher.TryEnqueue(() =>
            {
                // Capture outlives a single WebSocket: publish if the session is still up,
                // even if we already swapped to a replacement client during start-up.
                if (!_finalizing && IsActive && _systemCapturer is null && _micCapturer is null)
                {
                    _systemCapturer = system;
                    _micCapturer = mic;
                    _mixer = mixer;
                    _reconnectInFlight = false;
                    SetStatus(SessionStatus.Running, warning);
                    ArmStableTimer();
                }
                else
                {
                    // Session was stopped while capture was spinning up — don't leak it.
                    try { system?.Dispose(); } catch { }
                    try { mic?.Dispose(); } catch { }
                }
            });
        });
    }

    private void OnTranscript(LiveTranslateClient client, string text, string? languageCode, bool isInput)
    {
        if (!ReferenceEquals(_client, client)) return;

        if (isInput)
        {
            _overlayInput.Append(text);
            _fullInput.Append(text);
            DetectSameLanguage(languageCode);
        }
        else
        {
            _overlayOutput.Append(text);
            _fullOutput.Append(text);
        }

        var logged = isInput ? Interlocked.Increment(ref _loggedInputs) : Interlocked.Increment(ref _loggedOutputs);
        if (logged is 1 or 10 or 50) Log($"transcript {(isInput ? "in" : "out")} #{logged}: {Tail(text, 60)}");

        // The flush also re-syncs the overlay layout when same-language mode flipped.
        ScheduleTranscriptFlush();
    }

    /// <summary>
    /// Runs on the receive thread, so the voice is muted before the next echoed audio chunk
    /// from the same connection is handled.
    /// </summary>
    private void DetectSameLanguage(string? languageCode)
    {
        var target = _targetLanguage;
        bool? toggled;
        lock (_sameLanguage)
        {
            toggled = string.IsNullOrWhiteSpace(languageCode)
                ? _sameLanguage.OnInputTextFallback(_overlayInput.Text, target, outputEmpty: _overlayOutput.Text.Length == 0)
                : _sameLanguage.OnDetectedInputLanguage(languageCode, target);
        }
        if (toggled is not { } enabled) return;

        Log($"same-language captions {(enabled ? "on" : "off")} (detected={languageCode ?? "?"}, target={target})");
        ApplyTranslatedAudioEnabled(_settings.Current);
    }

    /// <summary>Plays the translated voice only when the user wants it and the input isn't already the target language.</summary>
    private void ApplyTranslatedAudioEnabled(UserSettings settings) =>
        _player?.SetEnabled(_sameLanguage.ShouldPlayTranslatedAudio(settings.PlayTranslatedAudio));

    private void ScheduleTranscriptFlush()
    {
        if (Interlocked.CompareExchange(ref _transcriptFlushScheduled, 1, 0) != 0) return;
        _dispatcher.TryEnqueue(() =>
        {
            _transcriptTimer ??= CreateTranscriptTimer();
            if (!_transcriptTimer.IsRunning) _transcriptTimer.Start();
        });
    }

    private DispatcherQueueTimer CreateTranscriptTimer()
    {
        var timer = _dispatcher.CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(50);
        timer.IsRepeating = false;
        timer.Tick += (_, _) => FlushTranscriptUi();
        return timer;
    }

    private void FlushTranscriptUi()
    {
        Interlocked.Exchange(ref _transcriptFlushScheduled, 0);
        _transcriptTimer?.Stop();

        var source = SentenceLineBreaker.Format(_overlayInput.Text);
        var translation = SentenceLineBreaker.Format(_overlayOutput.Text);
        var sameLanguage = _sameLanguage.Enabled;
        _overlay?.SetSameLanguageMode(sameLanguage);
        if (sameLanguage)
        {
            // The source already reads in the target language: show it as the only caption line.
            var line = string.IsNullOrWhiteSpace(source) ? translation : source;
            InputPreview = "";
            OutputPreview = Tail(line, 300);
            _overlay?.SetTexts("", line);
        }
        else
        {
            var inTrim = source.Trim();
            var outTrim = translation.Trim();
            var identical = inTrim.Length > 0 && outTrim.Length > 0 && string.Equals(inTrim, outTrim, StringComparison.Ordinal);
            InputPreview = identical ? "" : Tail(source, 240);
            OutputPreview = Tail(translation, 300);
            _overlay?.SetTexts(source, translation);
        }
        TranscriptChanged?.Invoke();
    }

    private async Task TearDownAsync()
    {
        _reconnectCts?.Cancel();
        _reconnectInFlight = false;
        _stableTimer?.Stop();
        _transcriptTimer?.Stop();
        FlushTranscriptUi();

        var client = _client;
        _client = null;

        var systemCapturer = _systemCapturer;
        var micCapturer = _micCapturer;
        _systemCapturer = null;
        _micCapturer = null;
        _mixer = null;

        var player = _player;
        _player = null;
        if (player is { DroppedChunks: > 0 }) Log($"translated audio dropped {player.DroppedChunks} chunks (queue full)");

        await Task.Run(() =>
        {
            try { systemCapturer?.Dispose(); } catch { }
            try { micCapturer?.Dispose(); } catch { }
            try { player?.Dispose(); } catch { }
        });

        if (client != null)
        {
            try { await client.CloseAsync(); } catch { }
        }

        _overlay?.CloseOverlay();
        _overlay = null;
    }

    private void OnSettingsChanged(UserSettings settings)
    {
        _dispatcher.TryEnqueue(() =>
        {
            _player?.SetVolume((float)settings.TranslatedVolume);
            ApplyTranslatedAudioEnabled(settings);
            _overlay?.ApplyAppearance(settings);
        });
    }

    private void SetStatus(SessionStatus status, string message)
    {
        Status = status;
        StatusMessage = message;
        Log($"status={status} {message}".TrimEnd());
        StateChanged?.Invoke();
    }

    private static string Tail(string text, int maxChars)
    {
        if (text.Length <= maxChars) return text;
        var start = text.Length - maxChars;
        if (char.IsLowSurrogate(text[start])) start++; // never split a surrogate pair
        return text[start..];
    }
}
