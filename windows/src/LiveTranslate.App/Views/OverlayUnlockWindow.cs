using System.Runtime.InteropServices;
using LiveTranslate.App.Localization;
using LiveTranslate.Core.Overlay;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;
using Windows.UI;
using WinUIEx;

namespace LiveTranslate.App.Views;

/// <summary>
/// Tiny borderless topmost companion window floating directly over the locked overlay's
/// padlock slot so the user can unlock click-through mode with a single click while every
/// other pixel of <see cref="OverlayWindow"/> passes mouse events through to the app below.
/// </summary>
internal sealed class OverlayUnlockWindow : WindowEx
{
    public event Action? UnlockRequested;

    private const int BadgeSizeDip = 26;
    private const int IdleDimDelayMs = 2500;
    private const double DimmedOpacity = 0.55;

    private readonly Border _pill;
    private readonly Button _button;
    private readonly DispatcherQueueTimer _dimTimer;
    private bool _allowClose;
    private bool _hovering;

    public OverlayUnlockWindow(double initialBackgroundOpacity)
    {
        SystemBackdrop = new TransparentTintBackdrop();

        _pill = new Border
        {
            Width = BadgeSizeDip,
            Height = BadgeSizeDip,
            CornerRadius = new CornerRadius(BadgeSizeDip / 2.0),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            Background = new SolidColorBrush(Colors.Transparent),
        };

        _button = new Button
        {
            Width = BadgeSizeDip,
            Height = BadgeSizeDip,
            Padding = new Thickness(0),
            BorderThickness = new Thickness(0),
            CornerRadius = new CornerRadius(BadgeSizeDip / 2.0),
            IsTabStop = false,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            Content = new FontIcon { FontSize = 11, Glyph = "\uE72E" }, // closed padlock
        };
        _button.Resources["ButtonBackground"] = new SolidColorBrush(Color.FromArgb(0x24, 0xFF, 0xFF, 0xFF));
        _button.Resources["ButtonBackgroundPointerOver"] = new SolidColorBrush(Color.FromArgb(0x48, 0xFF, 0xFF, 0xFF));
        _button.Resources["ButtonBackgroundPressed"] = new SolidColorBrush(Color.FromArgb(0x66, 0xFF, 0xFF, 0xFF));
        _button.Resources["ButtonForeground"] = new SolidColorBrush(Color.FromArgb(0xE8, 0xFF, 0xFF, 0xFF));
        _button.Resources["ButtonForegroundPointerOver"] = new SolidColorBrush(Colors.White);
        _button.Resources["ButtonForegroundPressed"] = new SolidColorBrush(Colors.White);
        _button.Resources["ButtonBorderBrush"] = new SolidColorBrush(Colors.Transparent);
        _button.Resources["ButtonBorderBrushPointerOver"] = new SolidColorBrush(Colors.Transparent);
        _button.Resources["ButtonBorderBrushPressed"] = new SolidColorBrush(Colors.Transparent);

        AutomationProperties.SetName(_button, L.UnlockOverlay);
        ToolTipService.SetToolTip(_button, L.UnlockOverlay);
        _button.Click += (_, _) => UnlockRequested?.Invoke();
        _button.PointerEntered += (_, _) =>
        {
            _hovering = true;
            _dimTimer?.Stop();
            _pill.Opacity = 1.0;
        };
        _button.PointerExited += (_, _) =>
        {
            _hovering = false;
            ScheduleDim();
        };

        _pill.Child = _button;
        Content = new Grid
        {
            Background = new SolidColorBrush(Colors.Transparent),
            Children = { _pill },
        };

        if (AppWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.SetBorderAndTitleBar(false, false);
            presenter.IsResizable = false;
            presenter.IsMaximizable = false;
            presenter.IsMinimizable = false;
            presenter.IsAlwaysOnTop = true;
        }
        AppWindow.IsShownInSwitchers = false;

        ApplyWindowStyles();
        UpdateBackdropAlpha(initialBackgroundOpacity);

        _dimTimer = DispatcherQueue.CreateTimer();
        _dimTimer.Interval = TimeSpan.FromMilliseconds(IdleDimDelayMs);
        _dimTimer.IsRepeating = false;
        _dimTimer.Tick += (_, _) =>
        {
            if (!_hovering) _pill.Opacity = DimmedOpacity;
        };

        AppWindow.Closing += (_, e) =>
        {
            if (!_allowClose) e.Cancel = true;
        };
    }

    public void UpdateBackdropAlpha(double overlayBackgroundOpacity)
    {
        var alpha = OverlayLockPolicy.ComputeUnlockBackdropAlpha(overlayBackgroundOpacity);
        var byteAlpha = (byte)Math.Round(alpha * 255.0);
        _pill.Background = new SolidColorBrush(Color.FromArgb(byteAlpha, 0x00, 0x00, 0x00));
    }

    public void ShowAtAnchor(int anchorCenterX, int anchorCenterY, double scale, RectInt32 workArea)
    {
        PositionOverAnchor(anchorCenterX, anchorCenterY, scale, workArea);
        AppWindow.Show(activateWindow: false);
        // Re-center after first show in case Windows adjusted window dimensions for min-track rules,
        // and guarantee we float strictly above the locked subtitle window.
        PositionOverAnchor(anchorCenterX, anchorCenterY, scale, workArea);
        _pill.Opacity = 1.0;
        ScheduleDim();
    }

    public void PositionOverAnchor(int anchorCenterX, int anchorCenterY, double scale, RectInt32 workArea)
    {
        var hwnd = this.GetWindowHandle();
        var desiredSize = Math.Max(20, (int)Math.Round(BadgeSizeDip * scale));
        var (x, y) = OverlayLockPolicy.CenterWithinWorkArea(
            anchorCenterX, anchorCenterY, desiredSize, desiredSize,
            workArea.X, workArea.Y, workArea.Width, workArea.Height);

        SetWindowPos(hwnd, HwndTopmost, x, y, desiredSize, desiredSize, SwpNoactivate);

        if (GetWindowRect(hwnd, out var actual))
        {
            var actualW = actual.Right - actual.Left;
            var actualH = actual.Bottom - actual.Top;
            if (actualW > 0 && actualH > 0 && (actualW != desiredSize || actualH != desiredSize))
            {
                var (cx, cy) = OverlayLockPolicy.CenterWithinWorkArea(
                    anchorCenterX, anchorCenterY, actualW, actualH,
                    workArea.X, workArea.Y, workArea.Width, workArea.Height);
                SetWindowPos(hwnd, HwndTopmost, cx, cy, 0, 0, SwpNosize | SwpNoactivate);
            }
        }
    }

    public void CloseUnlockWindow()
    {
        _dimTimer.Stop();
        _allowClose = true;
        try { Close(); } catch { }
    }

    private void ScheduleDim()
    {
        _dimTimer.Stop();
        _dimTimer.Start();
    }

    private void ApplyWindowStyles()
    {
        const int GWL_STYLE = -16;
        const int GWL_EXSTYLE = -20;
        const long WS_BORDER = 0x00800000;
        const long WS_DLGFRAME = 0x00400000;
        const long WS_THICKFRAME = 0x00040000;
        const long WS_CAPTION = 0x00C00000;
        const long WS_EX_DLGMODALFRAME = 0x00000001;
        const long WS_EX_WINDOWEDGE = 0x00000100;
        const long WS_EX_TOOLWINDOW = 0x00000080;
        const long WS_EX_NOACTIVATE = 0x08000000;
        const int DWMWA_BORDER_COLOR = 34;

        var hwnd = this.GetWindowHandle();
        var style = GetWindowLongPtrW(hwnd, GWL_STYLE).ToInt64();
        SetWindowLongPtrW(hwnd, GWL_STYLE, new IntPtr(style & ~(WS_BORDER | WS_DLGFRAME | WS_THICKFRAME | WS_CAPTION)));
        var exStyle = GetWindowLongPtrW(hwnd, GWL_EXSTYLE).ToInt64();
        exStyle &= ~(WS_EX_DLGMODALFRAME | WS_EX_WINDOWEDGE);
        exStyle |= WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW;
        SetWindowLongPtrW(hwnd, GWL_EXSTYLE, new IntPtr(exStyle));
        SetWindowPos(hwnd, HwndTopmost, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate | SwpFramechanged);

        var colorNone = unchecked((int)0xFFFFFFFE);
        _ = DwmSetWindowAttribute(hwnd, DWMWA_BORDER_COLOR, ref colorNone, sizeof(int));
    }

    private static readonly IntPtr HwndTopmost = new(-1);
    private const uint SwpNosize = 0x0001;
    private const uint SwpNomove = 0x0002;
    private const uint SwpNoactivate = 0x0010;
    private const uint SwpFramechanged = 0x0020;

    [DllImport("user32.dll", ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetWindowPos(IntPtr hwnd, IntPtr hwndInsertAfter, int x, int y, int cx, int cy, uint flags);

    [DllImport("user32.dll", ExactSpelling = true)]
    private static extern IntPtr GetWindowLongPtrW(IntPtr hwnd, int index);

    [DllImport("user32.dll", ExactSpelling = true)]
    private static extern IntPtr SetWindowLongPtrW(IntPtr hwnd, int index, IntPtr value);

    [DllImport("user32.dll", ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetWindowRect(IntPtr hwnd, out NativeRect rect);

    [DllImport("dwmapi.dll", ExactSpelling = true)]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeRect
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }
}
