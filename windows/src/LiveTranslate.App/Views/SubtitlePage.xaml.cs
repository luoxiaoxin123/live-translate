using LiveTranslate.App.ViewModels;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;

namespace LiveTranslate.App.Views;

public sealed partial class SubtitlePage : Page
{
    public SubtitleViewModel Vm { get; }

    public SubtitlePage()
    {
        Vm = App.Services.GetRequiredService<SubtitleViewModel>();
        InitializeComponent();
    }

    private void PresetChip_Click(object sender, RoutedEventArgs e)
    {
        if (sender is not ToggleButton btn || btn.Tag is not PresetChipItem chip) return;
        Vm.SetSystemInstruction(chip.IsOffChip ? "" : chip.Text);
    }

    private async void EditPromptButton_Click(object sender, RoutedEventArgs e)
    {
        if (XamlRoot is null) return;
        var dialog = new PromptGlossaryDialog(Vm)
        {
            XamlRoot = XamlRoot,
        };
        try
        {
            var result = await dialog.ShowAsync();
            if (result == ContentDialogResult.Primary)
            {
                Vm.SetSystemInstruction(dialog.PromptText);
            }
        }
        catch (Exception)
        {
            // Another ContentDialog is already open on this XamlRoot.
        }
    }
}
