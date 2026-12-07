using System.Collections.ObjectModel;
using System.Text.RegularExpressions;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LiveTranslate.App.Localization;
using LiveTranslate.App.Services;
using LiveTranslate.Core.Audio;
using LiveTranslate.Core.Data;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml.Controls;

namespace LiveTranslate.App.ViewModels;

public sealed record LanguageChoice(string Code, string Name);

public sealed partial class PresetChipItem : ObservableObject
{
    public string Id { get; }
    public string Name { get; }
    public string Text { get; }
    public bool IsOffChip { get; }

    [ObservableProperty]
    public partial bool IsSelected { get; set; }

    public PresetChipItem(string id, string name, string text, bool isOffChip, bool isSelected)
    {
        Id = id;
        Name = name;
        Text = text;
        IsOffChip = isOffChip;
        IsSelected = isSelected;
    }
}

public sealed partial class SubtitleViewModel : ObservableObject
{
    private readonly SubtitleSessionService _session;
    private readonly UserSettingsRepository _settings;
    private readonly DispatcherQueue _dispatcher;
    private bool _initializing = true;

    public IReadOnlyList<LanguageChoice> TargetLanguages { get; }
    public IReadOnlyList<string> AudioSources { get; } = new[]
    {
        L.AudioSourceMedia,
        L.AudioSourceMic,
        L.AudioSourceBoth,
    };

    public ObservableCollection<PresetChipItem> QuickPresets { get; } = new();

    [ObservableProperty]
    public partial int TargetLanguageIndex { get; set; }

    [ObservableProperty]
    public partial int AudioSourceIndex { get; set; }

    [ObservableProperty]
    public partial string StatusText { get; set; }

    [ObservableProperty]
    public partial string StatusMessage { get; set; }

    [ObservableProperty]
    public partial InfoBarSeverity StatusSeverity { get; set; }

    [ObservableProperty]
    public partial string StartStopText { get; set; }

    [ObservableProperty]
    public partial bool IsActive { get; set; }

    [ObservableProperty]
    public partial bool CanEditSession { get; set; }

    [ObservableProperty]
    public partial string PromptSummary { get; set; }

    [ObservableProperty]
    public partial bool HasPrompt { get; set; }

    [ObservableProperty]
    public partial string PromptBadgeText { get; set; }

    [ObservableProperty]
    public partial bool HasPresets { get; set; }

    [ObservableProperty]
    public partial string InputPreview { get; set; }

    [ObservableProperty]
    public partial string OutputPreview { get; set; }

    [ObservableProperty]
    public partial bool HasInputPreview { get; set; }

    [ObservableProperty]
    public partial bool HasOutputPreview { get; set; }

    [ObservableProperty]
    public partial bool ShowPreviewLabels { get; set; }

    [ObservableProperty]
    public partial bool HasPreview { get; set; }

    [ObservableProperty]
    public partial bool CanExport { get; set; }

    [ObservableProperty]
    public partial string ExportMessage { get; set; }

    public string CurrentSystemInstruction => _settings.Current.SystemInstruction;
    public IReadOnlyList<PromptPreset> CurrentPresets => _settings.Current.PromptPresets;

    public SubtitleViewModel(
        SubtitleSessionService session,
        UserSettingsRepository settings,
        DispatcherQueue dispatcher)
    {
        _session = session;
        _settings = settings;
        _dispatcher = dispatcher;

        TargetLanguages = Languages.TargetOptions
            .Select(o => new LanguageChoice(o.Code, o.DisplayName(L.IsChinese)))
            .ToList();

        var current = _settings.Current;
        TargetLanguageIndex = IndexOf(TargetLanguages, Languages.CanonicalOrDefault(current.TargetLanguageCode));
        AudioSourceIndex = current.AudioSourceMode switch
        {
            AudioSourceMode.Mic => 1,
            AudioSourceMode.MediaAndMic => 2,
            _ => 0,
        };
        PromptSummary = "";
        PromptBadgeText = "";
        StatusText = "";
        StatusMessage = "";
        StartStopText = L.StartSubtitles;
        InputPreview = "";
        OutputPreview = "";
        ExportMessage = "";
        _initializing = false;

        RefreshPromptState(current);
        _settings.SettingsChanged += s => _dispatcher.TryEnqueue(() => RefreshPromptState(s));
        _session.StateChanged += RefreshFromSession;
        _session.TranscriptChanged += RefreshTranscripts;
        RefreshFromSession();
    }

    private static int IndexOf(IReadOnlyList<LanguageChoice> options, string code)
    {
        for (var i = 0; i < options.Count; i++)
        {
            if (options[i].Code == code) return i;
        }
        return 0;
    }

    partial void OnTargetLanguageIndexChanged(int value)
    {
        if (_initializing || value < 0 || value >= TargetLanguages.Count) return;
        var code = TargetLanguages[value].Code;
        _settings.Update(s => s with { TargetLanguageCode = code });
    }

    partial void OnAudioSourceIndexChanged(int value)
    {
        if (_initializing || value < 0) return;
        var mode = value switch
        {
            1 => AudioSourceMode.Mic,
            2 => AudioSourceMode.MediaAndMic,
            _ => AudioSourceMode.Media,
        };
        _settings.Update(s => s with { AudioSourceMode = mode });
    }

    public void SetSystemInstruction(string raw)
    {
        var normalized = UserSettings.NormalizeSystemInstruction(raw);
        _settings.Update(s => s with { SystemInstruction = normalized });
        _settings.Flush();
    }

    public bool SavePromptPreset(string name, string text)
    {
        var current = _settings.Current;
        var updated = PromptPreset.Upsert(current.PromptPresets, name, text);
        if (updated is null) return false;
        var normalizedText = UserSettings.NormalizeSystemInstruction(text);
        _settings.Update(s => s with
        {
            PromptPresets = updated,
            SystemInstruction = normalizedText,
        });
        _settings.Flush();
        return true;
    }

    public void DeletePromptPreset(string id)
    {
        _settings.Update(s => s with { PromptPresets = PromptPreset.Remove(s.PromptPresets, id) });
        _settings.Flush();
    }

    private void RefreshPromptState(UserSettings s)
    {
        var normalized = UserSettings.NormalizeSystemInstruction(s.SystemInstruction);
        HasPrompt = normalized.Length > 0;
        PromptSummary = HasPrompt
            ? WhitespaceRegex().Replace(normalized, " ")
            : L.PromptEmpty;

        var matched = PromptPreset.FindMatching(s.PromptPresets, normalized);
        PromptBadgeText = matched != null ? matched.Name : (HasPrompt ? L.PromptActive : "");
        HasPresets = s.PromptPresets.Count > 0;

        QuickPresets.Clear();
        if (HasPresets)
        {
            QuickPresets.Add(new PresetChipItem("__off__", L.PresetNone, "", isOffChip: true, isSelected: !HasPrompt));
            foreach (var preset in s.PromptPresets)
            {
                var selected = HasPrompt && UserSettings.NormalizeSystemInstruction(preset.Text) == normalized;
                QuickPresets.Add(new PresetChipItem(preset.Id, preset.Name, preset.Text, isOffChip: false, isSelected: selected));
            }
        }
    }

    [RelayCommand]
    private async Task ToggleSessionAsync()
    {
        ExportMessage = "";
        if (_session.IsActive)
        {
            await _session.StopAsync();
        }
        else
        {
            await _session.StartAsync();
        }
    }

    [RelayCommand]
    private async Task ExportAsync()
    {
        var (_, message) = await _session.ExportLastSessionAsync();
        ExportMessage = message;
    }

    private void RefreshFromSession()
    {
        IsActive = _session.IsActive;
        CanEditSession = !_session.IsActive;
        StartStopText = _session.IsActive ? L.StopSubtitles : L.StartSubtitles;

        (StatusText, StatusSeverity) = _session.Status switch
        {
            SessionStatus.Starting => (L.StatusStarting, InfoBarSeverity.Warning),
            SessionStatus.Running => (L.StatusRunning, InfoBarSeverity.Success),
            SessionStatus.Reconnecting => (L.StatusReconnecting, InfoBarSeverity.Warning),
            SessionStatus.Stopped => (L.StatusStopped, InfoBarSeverity.Informational),
            SessionStatus.Error => (L.StatusError, InfoBarSeverity.Error),
            _ => (L.StatusIdle, InfoBarSeverity.Informational),
        };
        StatusMessage = _session.StatusMessage;

        RefreshTranscripts();
        CanExport = _session.CanExport && !_session.IsActive;
    }

    private void RefreshTranscripts()
    {
        InputPreview = _session.InputPreview;
        OutputPreview = _session.OutputPreview;
        HasInputPreview = !string.IsNullOrWhiteSpace(InputPreview);
        HasOutputPreview = !string.IsNullOrWhiteSpace(OutputPreview);
        ShowPreviewLabels = HasInputPreview && HasOutputPreview;
        HasPreview = HasInputPreview || HasOutputPreview;
    }

    [GeneratedRegex(@"\s+")]
    private static partial Regex WhitespaceRegex();
}
