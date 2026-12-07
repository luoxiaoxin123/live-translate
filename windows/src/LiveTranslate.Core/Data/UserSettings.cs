using LiveTranslate.Core.Audio;

namespace LiveTranslate.Core.Data;

/// <summary>All persisted user settings.</summary>
public sealed record UserSettings
{
    public const string DefaultEndpoint =
        "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent";

    public const string DefaultModelId = "gemini-4-live-translate";
    public const string LegacyPreviewModelId = "gemini-3.5-live-translate-preview";
    public const int MaxSystemInstructionChars = 2_000;

    public string Endpoint { get; init; } = DefaultEndpoint;
    public string ModelId { get; init; } = DefaultModelId;
    public bool ModelMigratedToG4 { get; init; }
    public string TargetLanguageCode { get; init; } = "zh-Hans";

    public string SystemInstruction { get; init; } = "";
    public IReadOnlyList<PromptPreset> PromptPresets { get; init; } = Array.Empty<PromptPreset>();
    public string VoiceName { get; init; } = "";

    public double FontSize { get; init; } = 18;
    public double BackgroundOpacity { get; init; } = 0.65;
    public bool Bilingual { get; init; }

    public bool PlayTranslatedAudio { get; init; }
    public double TranslatedVolume { get; init; } = 0.8;

    /// <summary>Overlay geometry in physical pixels; -1 means "not placed yet" (auto-position).</summary>
    public int OverlayX { get; init; } = -1;
    public int OverlayY { get; init; } = -1;
    public int OverlayWidth { get; init; } = -1;
    public int OverlayHeight { get; init; } = -1;

    public AudioSourceMode AudioSourceMode { get; init; } = AudioSourceMode.Media;

    public UserSettings ResetSubtitleAppearance() => this with
    {
        FontSize = 18,
        BackgroundOpacity = 0.65,
        Bilingual = false,
    };

    /// <summary>
    /// Migrates users who still have the legacy preview default saved to <see cref="DefaultModelId"/>
    /// once, while preserving custom model IDs and allowing intentional manual rollback afterwards.
    /// </summary>
    public static string ResolveModelId(string? stored, bool migratedToG4)
    {
        var trimmed = stored?.Trim() ?? "";
        if (trimmed.Length == 0) return DefaultModelId;
        var bare = trimmed.StartsWith("models/", StringComparison.OrdinalIgnoreCase)
            ? trimmed["models/".Length..]
            : trimmed;
        if (!migratedToG4 && bare.Equals(LegacyPreviewModelId, StringComparison.OrdinalIgnoreCase))
        {
            return DefaultModelId;
        }
        return trimmed;
    }

    /// <summary>
    /// <c>gemini-4-live-translate</c> only supports preset (<c>prebuilt</c>) voices.
    /// Custom/replicated IDs (<c>voice_...</c>, <c>voicekey_...</c>) fail at setup with <c>400 INVALID_ARGUMENT</c>.
    /// </summary>
    public static bool IsUnsupportedCustomVoiceId(string? voiceName)
    {
        if (string.IsNullOrWhiteSpace(voiceName)) return false;
        var norm = voiceName.Trim();
        return norm.StartsWith("voice_", StringComparison.OrdinalIgnoreCase)
               || norm.StartsWith("voicekey_", StringComparison.OrdinalIgnoreCase);
    }

    public static string NormalizeSystemInstruction(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return "";
        var trimmed = raw.Trim();
        return trimmed.Length <= MaxSystemInstructionChars ? trimmed : trimmed[..MaxSystemInstructionChars];
    }
}
