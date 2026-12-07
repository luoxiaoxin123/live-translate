namespace LiveTranslate.Core.Overlay;

/// <summary>
/// Pure placement and contrast calculations for the click-through overlay's companion
/// unlock badge window (matching Android &amp; HarmonyOS 7 behavior).
/// </summary>
public static class OverlayLockPolicy
{
    public const double BackdropThreshold = 0.25;
    public const double BackdropMaxAlpha = 0.48;

    /// <summary>
    /// Returns a subtle dark pill alpha behind the floating unlock padlock when the main
    /// subtitle overlay backdrop is very transparent, so the icon stays legible over bright video.
    /// </summary>
    public static double ComputeUnlockBackdropAlpha(double backgroundOpacity)
    {
        var clamped = Math.Clamp(backgroundOpacity, 0.0, 1.0);
        if (clamped >= BackdropThreshold) return 0.0;
        return ((BackdropThreshold - clamped) / BackdropThreshold) * BackdropMaxAlpha;
    }

    /// <summary>
    /// Computes the centered screen coordinates (X, Y) for the floating unlock badge window
    /// over the lock button center, clamped inside the target monitor's work area.
    /// </summary>
    public static (int X, int Y) CenterWithinWorkArea(
        int anchorCenterX,
        int anchorCenterY,
        int badgeWidthPx,
        int badgeHeightPx,
        int workX,
        int workY,
        int workWidth,
        int workHeight)
    {
        var maxX = Math.Max(workX, workX + workWidth - badgeWidthPx);
        var maxY = Math.Max(workY, workY + workHeight - badgeHeightPx);
        var x = Math.Clamp(anchorCenterX - badgeWidthPx / 2, workX, maxX);
        var y = Math.Clamp(anchorCenterY - badgeHeightPx / 2, workY, maxY);
        return (x, y);
    }
}
