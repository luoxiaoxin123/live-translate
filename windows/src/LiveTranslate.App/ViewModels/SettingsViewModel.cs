using System.Collections.ObjectModel;
using System.Reflection;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LiveTranslate.App.Localization;
using LiveTranslate.App.Services;
using LiveTranslate.Core.Data;
using LiveTranslate.Core.Live;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml.Controls;

namespace LiveTranslate.App.ViewModels;

public sealed partial class ApiKeyEntry : ObservableObject
{
    private readonly Action<ApiKeyEntry> _remove;

    [ObservableProperty]
    public partial string Value { get; set; }

    [ObservableProperty]
    public partial PasswordRevealMode RevealMode { get; set; }

    public ApiKeyEntry(string initial, Action<ApiKeyEntry> remove)
    {
        Value = initial;
        RevealMode = PasswordRevealMode.Hidden;
        _remove = remove;
    }

    [RelayCommand]
    private void Remove() => _remove(this);
}

public sealed partial class VoiceRowItem : ObservableObject
{
    public string Id { get; }
    public string DisplayName { get; }
    public string Subtitle { get; }
    public bool HasSubtitle => Subtitle.Length > 0;
    public bool IsFeatured { get; }

    [ObservableProperty]
    public partial bool IsSelected { get; set; }

    [ObservableProperty]
    public partial bool IsCached { get; set; }

    [ObservableProperty]
    public partial bool IsLoading { get; set; }

    [ObservableProperty]
    public partial bool IsPlaying { get; set; }

    [ObservableProperty]
    public partial bool ShowPlayIcon { get; set; }

    [ObservableProperty]
    public partial string PreviewToolTip { get; set; }

    public VoiceRowItem(PrebuiltVoice voice, string subtitle, bool isSelected, bool isCached, VoicePreviewState previewState)
    {
        Id = voice.Id;
        DisplayName = voice.DisplayName;
        Subtitle = subtitle;
        IsFeatured = voice.Featured;
        IsSelected = isSelected;
        IsCached = isCached;
        PreviewToolTip = L.VoicePreviewPlay;
        ApplyPreviewState(previewState);
    }

    public void ApplyPreviewState(VoicePreviewState state)
    {
        var same = state.VoiceId.Equals(Id, StringComparison.OrdinalIgnoreCase);
        IsLoading = same && state.Status == VoicePreviewStatus.Loading;
        IsPlaying = same && state.Status == VoicePreviewStatus.Playing;
        ShowPlayIcon = !IsLoading && !IsPlaying;
        PreviewToolTip = (IsLoading || IsPlaying) ? L.VoicePreviewStop : L.VoicePreviewPlay;
    }
}

public sealed partial class SettingsViewModel : ObservableObject
{
    private readonly UserSettingsRepository _settings;
    private readonly ApiKeyStore _keys;
    private readonly SubtitleSessionService _session;
    private readonly VoicePreviewPlayer _previewPlayer;
    private readonly DispatcherQueue _dispatcher;
    private readonly bool _initializing;

    public ObservableCollection<ApiKeyEntry> ApiKeys { get; } = new();

    public IReadOnlyList<PrebuiltVoice> CatalogVoices { get; private set; } = VoiceCatalogClient.FeaturedVoices;
    public bool CatalogFromRemote { get; private set; }
    public bool CatalogLoading { get; private set; }
    public string CatalogError { get; private set; } = "";
    public bool IsVoiceDialogOpen { get; set; }

    public VoicePreviewState CurrentPreviewState => _previewPlayer.State;
    public string TargetLanguageCode => Languages.CanonicalOrDefault(_settings.Current.TargetLanguageCode);
    public string TargetLanguageDisplayName => Languages.FindTarget(TargetLanguageCode).DisplayName(L.IsChinese);
    public string CurrentVoiceName => _settings.Current.VoiceName;

    public event Action? VoiceCatalogChanged;
    public event Action<VoicePreviewState>? VoicePreviewStateChanged;
    public event Action? VoiceCacheUpdated;

    [ObservableProperty]
    public partial string Endpoint { get; set; }

    [ObservableProperty]
    public partial string ModelId { get; set; }

    [ObservableProperty]
    public partial bool RevealKeys { get; set; }

    [ObservableProperty]
    public partial bool CanAddKey { get; set; }

    [ObservableProperty]
    public partial bool IsTesting { get; set; }

    [ObservableProperty]
    public partial string TestResult { get; set; }

    [ObservableProperty]
    public partial double FontSize { get; set; }

    [ObservableProperty]
    public partial double OpacityPercent { get; set; }

    [ObservableProperty]
    public partial bool Bilingual { get; set; }

    [ObservableProperty]
    public partial string BilingualSummary { get; set; }

    [ObservableProperty]
    public partial bool PlayTranslatedAudio { get; set; }

    [ObservableProperty]
    public partial double VolumePercent { get; set; }

    [ObservableProperty]
    public partial bool VolumeBoosted { get; set; }

    [ObservableProperty]
    public partial string SelectedVoiceTitle { get; set; }

    [ObservableProperty]
    public partial string SelectedVoiceSummary { get; set; }

    [ObservableProperty]
    public partial bool HasSelectedVoice { get; set; }

    [ObservableProperty]
    public partial bool IsSelectedVoiceLoading { get; set; }

    [ObservableProperty]
    public partial bool IsSelectedVoicePlaying { get; set; }

    [ObservableProperty]
    public partial bool ShowSelectedVoicePlayIcon { get; set; }

    [ObservableProperty]
    public partial string SelectedVoicePreviewToolTip { get; set; }

    [ObservableProperty]
    public partial bool HasInlinePreviewError { get; set; }

    [ObservableProperty]
    public partial string InlinePreviewError { get; set; }

    [ObservableProperty]
    public partial bool IsSessionActive { get; set; }

    public string VersionText { get; } = ReadVersion();
    public Uri GitHubUri { get; } = new(L.GitHubUrl);

    internal static string ReadVersion()
    {
        var assembly = typeof(SettingsViewModel).Assembly;
        var informational = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        if (!string.IsNullOrWhiteSpace(informational))
        {
            var plus = informational.IndexOf('+');
            return plus >= 0 ? informational[..plus] : informational;
        }
        return assembly.GetName().Version?.ToString(3) ?? "0.1.0";
    }

    public SettingsViewModel(
        UserSettingsRepository settings,
        ApiKeyStore keys,
        SubtitleSessionService session,
        VoicePreviewPlayer previewPlayer,
        DispatcherQueue dispatcher)
    {
        _settings = settings;
        _keys = keys;
        _session = session;
        _previewPlayer = previewPlayer;
        _dispatcher = dispatcher;

        _initializing = true;
        TestResult = "";
        SelectedVoiceTitle = "";
        SelectedVoiceSummary = "";
        SelectedVoicePreviewToolTip = L.VoicePreviewPlay;
        ShowSelectedVoicePlayIcon = true;
        InlinePreviewError = "";

        var current = _settings.Current;
        Endpoint = current.Endpoint;
        ModelId = current.ModelId;
        FontSize = current.FontSize;
        OpacityPercent = Math.Round(current.BackgroundOpacity * 100);
        Bilingual = current.Bilingual;
        BilingualSummary = current.Bilingual ? L.BilingualOn : L.BilingualOff;
        PlayTranslatedAudio = current.PlayTranslatedAudio;
        VolumePercent = Math.Round(current.TranslatedVolume * 100);
        VolumeBoosted = VolumePercent > 100;
        IsSessionActive = _session.IsActive;
        _initializing = false;

        foreach (var key in _keys.GetKeys())
        {
            ApiKeys.Add(new ApiKeyEntry(key, RemoveKey));
        }
        if (ApiKeys.Count == 0)
        {
            ApiKeys.Add(new ApiKeyEntry("", RemoveKey));
        }
        UpdateCanAddKey();
        RefreshVoiceSummary();

        _session.StateChanged += () => IsSessionActive = _session.IsActive;
        _previewPlayer.StateChanged += state => _dispatcher.TryEnqueue(() =>
        {
            RefreshSelectedVoicePreviewIndicators(state);
            VoicePreviewStateChanged?.Invoke(state);
        });
    }

    // ---- API section ----

    [RelayCommand]
    private void AddKey()
    {
        if (ApiKeys.Count >= ApiKeyStore.MaxKeys) return;
        var entry = new ApiKeyEntry("", RemoveKey)
        {
            RevealMode = RevealKeys ? PasswordRevealMode.Visible : PasswordRevealMode.Hidden,
        };
        ApiKeys.Add(entry);
        UpdateCanAddKey();
    }

    private void RemoveKey(ApiKeyEntry entry)
    {
        if (ApiKeys.Count <= 1)
        {
            entry.Value = "";
            return;
        }
        ApiKeys.Remove(entry);
        UpdateCanAddKey();
    }

    private void UpdateCanAddKey() => CanAddKey = ApiKeys.Count < ApiKeyStore.MaxKeys;

    partial void OnRevealKeysChanged(bool value)
    {
        var mode = value ? PasswordRevealMode.Visible : PasswordRevealMode.Hidden;
        foreach (var entry in ApiKeys)
        {
            entry.RevealMode = mode;
        }
    }

    [RelayCommand]
    private void SaveKeys()
    {
        TestResult = PersistApiSettings(out var error) ? L.Saved : L.SaveFailed(error);
    }

    [RelayCommand(IncludeCancelCommand = true)]
    private async Task SaveAndTestAsync(CancellationToken cancellationToken)
    {
        if (!PersistApiSettings(out var error))
        {
            TestResult = L.SaveFailed(error);
            return;
        }

        IsTesting = true;
        var lines = new List<string>();
        try
        {
            var keys = ApiKeys.Select(k => k.Value.Trim()).Where(k => k.Length > 0).ToList();
            if (keys.Count == 0)
            {
                TestResult = L.NoApiKey;
                return;
            }

            var settings = _settings.Current;
            var safePrompt = UserSettings.NormalizeSystemInstruction(settings.SystemInstruction);
            var rawVoice = settings.VoiceName?.Trim() ?? "";
            var safeVoice = UserSettings.IsUnsupportedCustomVoiceId(rawVoice) ? "" : rawVoice;
            var ok = 0;
            for (var i = 0; i < keys.Count; i++)
            {
                TestResult = string.Join("\n", lines.Append(L.Testing(i + 1, keys.Count)));

                if (keys[i].Length < 16)
                {
                    lines.Add($"Key {i + 1}: ❌ {L.KeyTooShort}");
                    continue;
                }

                using var client = new LiveTranslateClient();
                var (success, message) = await client.TestConnectionAsync(new SessionConfig(
                    settings.Endpoint,
                    keys[i],
                    settings.ModelId,
                    Languages.CanonicalOrDefault(settings.TargetLanguageCode),
                    SystemInstruction: safePrompt,
                    VoiceName: safeVoice),
                    cancellationToken: cancellationToken);
                if (success)
                {
                    ok++;
                    lines.Add($"Key {i + 1}: {L.KeyOk}");
                }
                else
                {
                    lines.Add($"Key {i + 1}: ❌ {message}");
                }
            }

            lines.Add(L.TestSummary(ok, keys.Count));
            TestResult = string.Join("\n", lines);
        }
        catch (OperationCanceledException)
        {
            lines.Add(L.TestCancelled);
            TestResult = string.Join("\n", lines);
        }
        finally
        {
            IsTesting = false;
        }
    }

    private bool PersistApiSettings(out string error)
    {
        var endpointValue = Endpoint.Trim();
        var modelValue = ModelId.Trim();
        var persisted = _settings.Update(s => s with
        {
            Endpoint = endpointValue.Length > 0 ? endpointValue : UserSettings.DefaultEndpoint,
            ModelId = modelValue.Length > 0 ? modelValue : UserSettings.DefaultModelId,
        });
        _settings.Flush();
        // Blank fields fall back to defaults — reflect what was actually persisted in the UI.
        Endpoint = persisted.Endpoint;
        ModelId = persisted.ModelId;

        try
        {
            _keys.SaveKeys(ApiKeys.Select(k => k.Value));
            error = "";
            return true;
        }
        catch (Exception ex)
        {
            error = ex.Message;
            return false;
        }
    }

    // ---- appearance ----

    partial void OnFontSizeChanged(double value)
    {
        if (_initializing) return;
        _settings.Update(s => s with { FontSize = Math.Clamp(value, 12, 32) });
    }

    partial void OnOpacityPercentChanged(double value)
    {
        if (_initializing) return;
        _settings.Update(s => s with { BackgroundOpacity = Math.Clamp(value / 100.0, 0, 1.0) });
    }

    partial void OnBilingualChanged(bool value)
    {
        BilingualSummary = value ? L.BilingualOn : L.BilingualOff;
        if (_initializing) return;
        _settings.Update(s => s with { Bilingual = value });
    }

    [RelayCommand]
    private void ResetAppearance()
    {
        var reset = _settings.Update(s => s.ResetSubtitleAppearance());
        FontSize = reset.FontSize;
        OpacityPercent = Math.Round(reset.BackgroundOpacity * 100);
        Bilingual = reset.Bilingual;
    }

    // ---- translated voice ----

    partial void OnPlayTranslatedAudioChanged(bool value)
    {
        if (!_initializing)
        {
            _settings.Update(s => s with { PlayTranslatedAudio = value });
        }
        RefreshVoiceSummary();
    }

    partial void OnVolumePercentChanged(double value)
    {
        VolumeBoosted = value > 100;
        if (_initializing) return;
        _settings.Update(s => s with { TranslatedVolume = Math.Clamp(value / 100.0, 0, 2.0) });
    }

    public void SelectVoice(string voiceId)
    {
        var clean = voiceId.Trim();
        if (UserSettings.IsUnsupportedCustomVoiceId(clean)) return;
        _settings.Update(s => s with { VoiceName = clean });
        _settings.Flush();
        RefreshVoiceSummary();
    }

    public async Task LoadVoiceCatalogAsync(bool forceRefresh)
    {
        if (CatalogLoading) return;
        var keys = EffectiveApiKeys();
        if (keys.Count == 0)
        {
            CatalogError = L.VoiceNeedApiKey;
            VoiceCatalogChanged?.Invoke();
            return;
        }

        CatalogLoading = true;
        CatalogError = "";
        VoiceCatalogChanged?.Invoke();
        try
        {
            var result = await VoiceCatalogClient.LoadPrebuiltVoicesAsync(
                EffectiveEndpoint(),
                keys,
                forceRefresh: forceRefresh,
                onKeyFailed: k => _keys.FailoverFrom(k));
            if (result.Ok)
            {
                CatalogVoices = result.Voices;
                CatalogFromRemote = result.FromRemote;
                CatalogError = "";
            }
            else
            {
                CatalogError = string.IsNullOrWhiteSpace(result.ErrorMessage)
                    ? L.VoiceCatalogErrorGeneric
                    : result.ErrorMessage;
            }
        }
        finally
        {
            CatalogLoading = false;
            RefreshVoiceSummary();
            VoiceCatalogChanged?.Invoke();
        }
    }

    [RelayCommand]
    private void ToggleSelectedVoicePreview()
    {
        var current = CurrentVoiceName.Trim();
        if (current.Length > 0) ToggleVoicePreview(current);
    }

    public void ToggleVoicePreview(string voiceId)
    {
        _previewPlayer.TogglePreview(
            voiceId: voiceId,
            targetLanguageCode: TargetLanguageCode,
            wsEndpoint: EffectiveEndpoint(),
            apiKeys: EffectiveApiKeys(),
            volume: _settings.Current.TranslatedVolume,
            emptyKeyMessage: L.VoiceNeedApiKey,
            unsupportedVoiceMessage: L.VoiceCustomIdUnsupported,
            onKeyFailed: k => _keys.FailoverFrom(k),
            onCached: () => _dispatcher.TryEnqueue(() => VoiceCacheUpdated?.Invoke()));
    }

    public bool IsVoiceCached(string voiceId) =>
        _previewPlayer.IsCached(voiceId, TargetLanguageCode);

    public void StopVoicePreview() => _previewPlayer.Stop();

    public void ClearVoicePreviewError() => _previewPlayer.ClearError();

    public static string FormatVoiceSubtitle(PrebuiltVoice voice)
    {
        var parts = new List<string>(6);
        if (!string.IsNullOrWhiteSpace(voice.LanguageCode)) parts.Add(voice.LanguageCode);
        if (!string.IsNullOrWhiteSpace(voice.Accent)) parts.Add(voice.Accent);
        var gender = voice.Gender switch
        {
            "female" => L.VoiceGenderFemale,
            "male" => L.VoiceGenderMale,
            "neutral" => L.VoiceGenderNeutral,
            _ => voice.Gender,
        };
        if (!string.IsNullOrWhiteSpace(gender)) parts.Add(gender);
        var pitch = voice.Pitch switch
        {
            "low" => L.VoicePitchLow,
            "medium" => L.VoicePitchMedium,
            "high" => L.VoicePitchHigh,
            _ => voice.Pitch,
        };
        if (!string.IsNullOrWhiteSpace(pitch)) parts.Add(pitch);
        if (!string.IsNullOrWhiteSpace(voice.Persona)) parts.Add(voice.Persona);
        if (!string.IsNullOrWhiteSpace(voice.Context)) parts.Add(voice.Context);
        return string.Join(" · ", parts);
    }

    public void RefreshVoiceSummary()
    {
        var current = _settings.Current.VoiceName?.Trim() ?? "";
        HasSelectedVoice = current.Length > 0;
        if (!HasSelectedVoice)
        {
            SelectedVoiceTitle = L.VoiceDefaultLabel;
            SelectedVoiceSummary = PlayTranslatedAudio ? L.VoiceDefaultSummary : L.VoicePresetWhenOff;
        }
        else
        {
            var found = VoiceCatalogClient.FindById(CatalogVoices, current);
            SelectedVoiceTitle = found?.DisplayName ?? current;
            if (!PlayTranslatedAudio)
            {
                SelectedVoiceSummary = L.VoicePresetWhenOff;
            }
            else
            {
                var meta = found != null ? FormatVoiceSubtitle(found) : "";
                SelectedVoiceSummary = meta.Length > 0 ? meta : L.VoicePresetSummary;
            }
        }
        RefreshSelectedVoicePreviewIndicators(_previewPlayer.State);
    }

    private void RefreshSelectedVoicePreviewIndicators(VoicePreviewState state)
    {
        var current = _settings.Current.VoiceName?.Trim() ?? "";
        var same = current.Length > 0 && state.VoiceId.Equals(current, StringComparison.OrdinalIgnoreCase);
        IsSelectedVoiceLoading = same && state.Status == VoicePreviewStatus.Loading;
        IsSelectedVoicePlaying = same && state.Status == VoicePreviewStatus.Playing;
        ShowSelectedVoicePlayIcon = !IsSelectedVoiceLoading && !IsSelectedVoicePlaying;
        SelectedVoicePreviewToolTip = (IsSelectedVoiceLoading || IsSelectedVoicePlaying)
            ? L.VoicePreviewStop
            : L.VoicePreviewPlay;

        if (!IsVoiceDialogOpen && state.Status == VoicePreviewStatus.Error)
        {
            InlinePreviewError = L.VoicePreviewFailed(state.VoiceId, state.Message);
            HasInlinePreviewError = true;
        }
        else
        {
            InlinePreviewError = "";
            HasInlinePreviewError = false;
        }
    }

    private string EffectiveEndpoint()
    {
        var draft = Endpoint.Trim();
        return draft.Length > 0 ? draft : _settings.Current.Endpoint;
    }

    private List<string> EffectiveApiKeys()
    {
        var saved = _keys.GetKeysFromActive();
        var draft = ApiKeys.Select(k => k.Value.Trim()).Where(k => k.Length > 0);
        return saved.Concat(draft).Distinct(StringComparer.Ordinal).ToList();
    }
}
