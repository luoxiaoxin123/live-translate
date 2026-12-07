using LiveTranslate.App.Localization;
using LiveTranslate.App.ViewModels;
using LiveTranslate.Core.Data;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace LiveTranslate.App.Views;

public sealed partial class PromptGlossaryDialog : ContentDialog
{
    private readonly SubtitleViewModel _vm;
    private PromptPreset? _pendingDelete;

    public string PromptText => PromptBox.Text;

    public PromptGlossaryDialog(SubtitleViewModel vm)
    {
        _vm = vm;
        InitializeComponent();
        Style = (Style)Application.Current.Resources["DefaultContentDialogStyle"];
        Title = L.PromptDialogTitle;
        PrimaryButtonText = L.ActionSave;
        CloseButtonText = L.Cancel;

        if (_vm.IsActive)
        {
            SessionRunningBar.IsOpen = true;
            SessionRunningBar.Visibility = Visibility.Visible;
        }

        PromptBox.Text = _vm.CurrentSystemInstruction;
        var matched = PromptPreset.FindMatching(_vm.CurrentPresets, PromptBox.Text);
        if (matched != null) PresetNameBox.Text = matched.Name;

        RebuildPresetChips();
        UpdateDraftUi();
    }

    private void RebuildPresetChips()
    {
        var presets = _vm.CurrentPresets;
        PresetsSection.Visibility = presets.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        PresetsHeaderText.Text = L.PresetsHeader(presets.Count, PromptPreset.MaxPresets);
        PresetsChipRow.Children.Clear();

        var normalizedDraft = UserSettings.NormalizeSystemInstruction(PromptBox.Text);
        foreach (var preset in presets)
        {
            var isMatch = normalizedDraft.Length > 0
                && UserSettings.NormalizeSystemInstruction(preset.Text) == normalizedDraft;

            var nameBtn = new Button
            {
                Padding = new Thickness(10, 4, 6, 4),
                BorderThickness = new Thickness(0),
                Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
                Content = new TextBlock
                {
                    Text = preset.Name,
                    FontSize = 12,
                    MaxWidth = 160,
                    MaxLines = 1,
                    TextTrimming = TextTrimming.CharacterEllipsis,
                },
            };
            ToolTipService.SetToolTip(nameBtn, preset.Text);
            nameBtn.Click += (_, _) =>
            {
                PromptBox.Text = preset.Text;
                PresetNameBox.Text = preset.Name;
                _pendingDelete = null;
                DeleteConfirmPanel.Visibility = Visibility.Collapsed;
                RebuildPresetChips();
                UpdateDraftUi();
            };

            var delBtn = new Button
            {
                Padding = new Thickness(5, 4, 8, 4),
                BorderThickness = new Thickness(0),
                Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
                Content = new FontIcon { FontSize = 9, Glyph = "\uE711" },
            };
            ToolTipService.SetToolTip(delBtn, L.ActionDelete);
            delBtn.Click += (_, _) =>
            {
                _pendingDelete = preset;
                DeleteConfirmText.Text = L.PresetDeleteConfirm(preset.Name);
                DeleteConfirmPanel.Visibility = Visibility.Visible;
            };

            var pill = new Border
            {
                CornerRadius = new CornerRadius(14),
                BorderThickness = new Thickness(1),
                BorderBrush = (Brush)Application.Current.Resources[isMatch
                    ? "AccentFillColorDefaultBrush"
                    : "ControlStrokeColorDefaultBrush"],
                Background = (Brush)Application.Current.Resources[isMatch
                    ? "SubtleFillColorSecondaryBrush"
                    : "ControlFillColorDefaultBrush"],
                Child = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Children = { nameBtn, delBtn },
                },
            };
            PresetsChipRow.Children.Add(pill);
        }
    }

    private void UpdateDraftUi()
    {
        var len = PromptBox.Text.Trim().Length;
        CharCounterText.Text = $"{len} / {UserSettings.MaxSystemInstructionChars}";
        ClearButton.IsEnabled = PromptBox.Text.Length > 0;
        ToggleSavePresetButton.IsEnabled = len > 0;
        if (len == 0) SavePresetPanel.Visibility = Visibility.Collapsed;
        UpdateSavePresetFormState();
    }

    private void UpdateSavePresetFormState()
    {
        var presets = _vm.CurrentPresets;
        var normName = PromptPreset.NormalizeName(PresetNameBox.Text);
        var hasText = PromptBox.Text.Trim().Length > 0;
        var isOverwrite = PromptPreset.HasName(presets, normName);
        var limitBlocked = presets.Count >= PromptPreset.MaxPresets && !isOverwrite;

        CommitPresetButton.Content = isOverwrite ? L.PresetUpdateAction : L.ActionSave;
        CommitPresetButton.IsEnabled = hasText && normName.Length > 0 && !limitBlocked;

        if (isOverwrite)
        {
            PresetHintText.Text = L.PresetOverwriteHint(normName);
            PresetHintText.Foreground = (Brush)Application.Current.Resources["AccentTextFillColorPrimaryBrush"];
            PresetHintText.Visibility = Visibility.Visible;
        }
        else if (limitBlocked)
        {
            PresetHintText.Text = L.PresetLimitHint(PromptPreset.MaxPresets);
            PresetHintText.Foreground = (Brush)Application.Current.Resources["SystemFillColorCautionBrush"];
            PresetHintText.Visibility = Visibility.Visible;
        }
        else
        {
            PresetHintText.Visibility = Visibility.Collapsed;
        }
    }

    private void PromptBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        UpdateDraftUi();
        RebuildPresetChips();
    }

    private void PresetNameBox_TextChanged(object sender, TextChangedEventArgs e) =>
        UpdateSavePresetFormState();

    private void ClearButton_Click(object sender, RoutedEventArgs e)
    {
        PromptBox.Text = "";
        SavePresetPanel.Visibility = Visibility.Collapsed;
    }

    private void ToggleSavePresetButton_Click(object sender, RoutedEventArgs e)
    {
        var opening = SavePresetPanel.Visibility != Visibility.Visible;
        if (opening && string.IsNullOrWhiteSpace(PresetNameBox.Text))
        {
            var matched = PromptPreset.FindMatching(_vm.CurrentPresets, PromptBox.Text);
            if (matched != null) PresetNameBox.Text = matched.Name;
        }
        SavePresetPanel.Visibility = opening ? Visibility.Visible : Visibility.Collapsed;
        if (opening) UpdateSavePresetFormState();
    }

    private void CancelSavePreset_Click(object sender, RoutedEventArgs e) =>
        SavePresetPanel.Visibility = Visibility.Collapsed;

    private void CommitPresetButton_Click(object sender, RoutedEventArgs e)
    {
        if (_vm.SavePromptPreset(PresetNameBox.Text, PromptBox.Text))
        {
            SavePresetPanel.Visibility = Visibility.Collapsed;
            RebuildPresetChips();
            UpdateSavePresetFormState();
        }
    }

    private void CancelDeletePreset_Click(object sender, RoutedEventArgs e)
    {
        _pendingDelete = null;
        DeleteConfirmPanel.Visibility = Visibility.Collapsed;
    }

    private void ConfirmDeletePreset_Click(object sender, RoutedEventArgs e)
    {
        if (_pendingDelete != null)
        {
            _vm.DeletePromptPreset(_pendingDelete.Id);
            _pendingDelete = null;
        }
        DeleteConfirmPanel.Visibility = Visibility.Collapsed;
        RebuildPresetChips();
        UpdateSavePresetFormState();
    }
}
