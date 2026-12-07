using LiveTranslate.App.ViewModels;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;

namespace LiveTranslate.App.Views;

public sealed partial class SettingsPage : Page
{
    public SettingsViewModel Vm { get; }

    public SettingsPage()
    {
        Vm = App.Services.GetRequiredService<SettingsViewModel>();
        InitializeComponent();

        // Drag-selecting in a TextBox raises BringIntoView on every mouse move.
        // Let the field scroll itself; don't relayout the whole settings page.
        BringIntoViewRequested += (_, e) =>
        {
            if (e.OriginalSource is TextBox or PasswordBox) e.Handled = true;
        };
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        Vm.RefreshVoiceSummary();
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        Vm.StopVoicePreview();
    }

    private async void ChooseVoiceButton_Click(object sender, RoutedEventArgs e)
    {
        if (XamlRoot is null) return;
        Vm.IsVoiceDialogOpen = true;
        Vm.ClearVoicePreviewError();
        var dialog = new VoicePickerDialog(Vm)
        {
            XamlRoot = XamlRoot,
        };
        try
        {
            await dialog.ShowAsync();
        }
        catch (Exception)
        {
            // Another ContentDialog is already open on this XamlRoot.
        }
        finally
        {
            Vm.IsVoiceDialogOpen = false;
            Vm.StopVoicePreview();
            Vm.RefreshVoiceSummary();
        }
    }
}
