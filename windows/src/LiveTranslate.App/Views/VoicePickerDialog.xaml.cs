using LiveTranslate.App.Localization;
using LiveTranslate.App.ViewModels;
using LiveTranslate.Core.Data;
using LiveTranslate.Core.Live;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace LiveTranslate.App.Views;

public sealed partial class VoicePickerDialog : ContentDialog
{
    private readonly SettingsViewModel _vm;
    private VoiceScopeFilter _scope = VoiceScopeFilter.All;
    private VoiceGenderFilter _gender = VoiceGenderFilter.Any;
    private List<VoiceRowItem> _currentRows = new();
    private bool _initializing = true;

    public VoicePickerDialog(SettingsViewModel vm)
    {
        _vm = vm;
        InitializeComponent();
        Style = (Style)Application.Current.Resources["DefaultContentDialogStyle"];
        Title = L.VoicePickerTitle;
        CloseButtonText = L.ActionClose;

        ScopeTargetButton.Content = L.VoiceFilterTargetLang(_vm.TargetLanguageDisplayName);
        PreviewHintText.Text = L.VoicePreviewHint(_vm.TargetLanguageDisplayName);
        SessionRunningHint.Visibility = _vm.IsSessionActive ? Visibility.Visible : Visibility.Collapsed;

        GenderCombo.ItemsSource = new[]
        {
            L.VoiceGenderAny,
            L.VoiceGenderFemale,
            L.VoiceGenderMale,
            L.VoiceGenderNeutral,
        };
        GenderCombo.SelectedIndex = 0;
        _initializing = false;

        _vm.VoiceCatalogChanged += OnCatalogChanged;
        _vm.VoicePreviewStateChanged += OnPreviewStateChanged;
        _vm.VoiceCacheUpdated += OnCacheUpdated;
        Closed += (_, _) =>
        {
            _vm.VoiceCatalogChanged -= OnCatalogChanged;
            _vm.VoicePreviewStateChanged -= OnPreviewStateChanged;
            _vm.VoiceCacheUpdated -= OnCacheUpdated;
            _vm.StopVoicePreview();
        };

        SyncCatalogStatus();
        RebuildList();
        OnPreviewStateChanged(_vm.CurrentPreviewState);
        _ = _vm.LoadVoiceCatalogAsync(forceRefresh: false);
    }

    private void OnCatalogChanged()
    {
        SyncCatalogStatus();
        RebuildList();
    }

    private void OnPreviewStateChanged(VoicePreviewState state)
    {
        foreach (var row in _currentRows)
        {
            row.ApplyPreviewState(state);
        }

        if (state.Status == VoicePreviewStatus.Error)
        {
            PreviewErrorBar.Message = L.VoicePreviewFailed(state.VoiceId, state.Message);
            PreviewErrorBar.IsOpen = true;
            PreviewErrorBar.Visibility = Visibility.Visible;
        }
        else
        {
            PreviewErrorBar.IsOpen = false;
            PreviewErrorBar.Visibility = Visibility.Collapsed;
        }
    }

    private void OnCacheUpdated()
    {
        foreach (var row in _currentRows)
        {
            row.IsCached = _vm.IsVoiceCached(row.Id);
        }
    }

    private void SyncCatalogStatus()
    {
        var loading = _vm.CatalogLoading;
        CatalogSpinner.IsActive = loading;
        CatalogSpinner.Visibility = loading ? Visibility.Visible : Visibility.Collapsed;
        RefreshButton.IsEnabled = !loading;

        if (loading)
        {
            CatalogStatusText.Text = L.VoiceCatalogLoading;
        }
        else
        {
            CatalogStatusText.Text = _vm.CatalogFromRemote
                ? L.VoiceCatalogCountOnline(_vm.CatalogVoices.Count)
                : L.VoiceCatalogCountOffline(_vm.CatalogVoices.Count);
        }

        var showErr = !loading && !string.IsNullOrWhiteSpace(_vm.CatalogError);
        CatalogErrorBar.Message = showErr ? L.VoiceCatalogErrorBanner(_vm.CatalogError) : "";
        CatalogErrorBar.IsOpen = showErr;
        CatalogErrorBar.Visibility = showErr ? Visibility.Visible : Visibility.Collapsed;
    }

    private void RebuildList()
    {
        var query = SearchBox.Text ?? "";
        var trimmedQuery = query.Trim();
        var selectedVoice = _vm.CurrentVoiceName.Trim();
        DefaultCheckIcon.Visibility = selectedVoice.Length == 0 ? Visibility.Visible : Visibility.Collapsed;

        var showManual = trimmedQuery.Length > 0
            && !trimmedQuery.Contains(' ')
            && VoiceCatalogClient.FindById(_vm.CatalogVoices, trimmedQuery) == null;
        if (showManual && UserSettings.IsUnsupportedCustomVoiceId(trimmedQuery))
        {
            UnsupportedCustomBar.IsOpen = true;
            UnsupportedCustomBar.Visibility = Visibility.Visible;
            ManualVoiceRow.Visibility = Visibility.Collapsed;
        }
        else if (showManual)
        {
            UnsupportedCustomBar.IsOpen = false;
            UnsupportedCustomBar.Visibility = Visibility.Collapsed;
            ManualVoiceTitle.Text = L.VoiceUseManual(trimmedQuery);
            ManualVoiceRow.Visibility = Visibility.Visible;
        }
        else
        {
            UnsupportedCustomBar.IsOpen = false;
            UnsupportedCustomBar.Visibility = Visibility.Collapsed;
            ManualVoiceRow.Visibility = Visibility.Collapsed;
        }

        var filtered = VoiceCatalogClient.FilterVoices(
            _vm.CatalogVoices,
            query,
            _scope,
            _gender,
            _vm.TargetLanguageCode);
        var preview = _vm.CurrentPreviewState;

        var rows = new List<VoiceRowItem>(filtered.Count);
        foreach (var v in filtered)
        {
            rows.Add(new VoiceRowItem(
                v,
                SettingsViewModel.FormatVoiceSubtitle(v),
                isSelected: selectedVoice.Equals(v.Id, StringComparison.OrdinalIgnoreCase),
                isCached: _vm.IsVoiceCached(v.Id),
                previewState: preview));
        }

        _currentRows = rows;
        VoicesList.ItemsSource = rows;

        var isEmpty = rows.Count == 0;
        EmptyStatePanel.Visibility = isEmpty ? Visibility.Visible : Visibility.Collapsed;
        ResetFiltersButton.Visibility = (_scope != VoiceScopeFilter.All || _gender != VoiceGenderFilter.Any || trimmedQuery.Length > 0)
            ? Visibility.Visible
            : Visibility.Collapsed;
    }

    private void UpdateScopeButtons()
    {
        ScopeAllButton.IsChecked = _scope == VoiceScopeFilter.All;
        ScopeTargetButton.IsChecked = _scope == VoiceScopeFilter.TargetLanguage;
        ScopeFeaturedButton.IsChecked = _scope == VoiceScopeFilter.Featured;
        RebuildList();
    }

    private void SearchBox_TextChanged(object sender, TextChangedEventArgs e) => RebuildList();

    private void ScopeAll_Click(object sender, RoutedEventArgs e)
    {
        _scope = VoiceScopeFilter.All;
        UpdateScopeButtons();
    }

    private void ScopeTarget_Click(object sender, RoutedEventArgs e)
    {
        _scope = VoiceScopeFilter.TargetLanguage;
        UpdateScopeButtons();
    }

    private void ScopeFeatured_Click(object sender, RoutedEventArgs e)
    {
        _scope = VoiceScopeFilter.Featured;
        UpdateScopeButtons();
    }

    private void GenderCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_initializing) return;
        _gender = GenderCombo.SelectedIndex switch
        {
            1 => VoiceGenderFilter.Female,
            2 => VoiceGenderFilter.Male,
            3 => VoiceGenderFilter.Neutral,
            _ => VoiceGenderFilter.Any,
        };
        RebuildList();
    }

    private void RefreshButton_Click(object sender, RoutedEventArgs e) =>
        _ = _vm.LoadVoiceCatalogAsync(forceRefresh: true);

    private void PreviewErrorBar_Closed(InfoBar sender, InfoBarClosedEventArgs args)
    {
        PreviewErrorBar.Visibility = Visibility.Collapsed;
        _vm.ClearVoicePreviewError();
    }

    private void DefaultVoiceButton_Click(object sender, RoutedEventArgs e)
    {
        _vm.SelectVoice("");
        Hide();
    }

    private void ManualVoiceSelect_Click(object sender, RoutedEventArgs e)
    {
        var chosen = (SearchBox.Text ?? "").Trim();
        if (chosen.Length == 0 || UserSettings.IsUnsupportedCustomVoiceId(chosen)) return;
        _vm.SelectVoice(chosen);
        Hide();
    }

    private void ManualPreviewButton_Click(object sender, RoutedEventArgs e)
    {
        var chosen = (SearchBox.Text ?? "").Trim();
        if (chosen.Length > 0) _vm.ToggleVoicePreview(chosen);
    }

    private void VoicesList_ItemClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is not VoiceRowItem row) return;
        _vm.SelectVoice(row.Id);
        Hide();
    }

    private void PreviewRowButton_Click(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is string voiceId && voiceId.Length > 0)
        {
            _vm.ToggleVoicePreview(voiceId);
        }
    }

    private void ResetFilters_Click(object sender, RoutedEventArgs e)
    {
        _initializing = true;
        SearchBox.Text = "";
        _scope = VoiceScopeFilter.All;
        _gender = VoiceGenderFilter.Any;
        GenderCombo.SelectedIndex = 0;
        _initializing = false;
        UpdateScopeButtons();
    }
}
