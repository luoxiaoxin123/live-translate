using System.Text.RegularExpressions;

namespace LiveTranslate.Core.Data;

/// <summary>
/// A user-saved reusable translation prompt / glossary preset for quick
/// one-tap switching between scenarios (e.g. tech talk, meeting, gaming).
/// </summary>
public sealed partial record PromptPreset(string Id, string Name, string Text)
{
    public const int MaxPresets = 20;
    public const int MaxNameChars = 40;

    public static string NormalizeName(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return "";
        var collapsed = WhitespaceRegex().Replace(raw.Trim(), " ");
        return collapsed.Length <= MaxNameChars ? collapsed : collapsed[..MaxNameChars];
    }

    public static IReadOnlyList<PromptPreset> NormalizeList(IEnumerable<PromptPreset>? raw)
    {
        if (raw is null) return Array.Empty<PromptPreset>();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        var list = new List<PromptPreset>();
        foreach (var item in raw)
        {
            if (list.Count >= MaxPresets) break;
            if (item is null) continue;
            var id = item.Id?.Trim() ?? "";
            var name = NormalizeName(item.Name);
            var text = UserSettings.NormalizeSystemInstruction(item.Text);
            if (id.Length > 0 && name.Length > 0 && text.Length > 0 && seen.Add(id))
            {
                list.Add(new PromptPreset(id, name, text));
            }
        }
        return list;
    }

    /// <summary>Returns the saved preset whose normalized prompt matches <paramref name="currentInstruction"/>, if any.</summary>
    public static PromptPreset? FindMatching(IReadOnlyList<PromptPreset> presets, string? currentInstruction)
    {
        var normalized = UserSettings.NormalizeSystemInstruction(currentInstruction);
        if (normalized.Length == 0) return null;
        foreach (var preset in presets)
        {
            if (UserSettings.NormalizeSystemInstruction(preset.Text) == normalized)
            {
                return preset;
            }
        }
        return null;
    }

    public static bool HasName(IReadOnlyList<PromptPreset> presets, string? name)
    {
        var norm = NormalizeName(name);
        if (norm.Length == 0) return false;
        return presets.Any(p => p.Name.Equals(norm, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>
    /// Saves or overwrites a preset matched case-insensitively by <paramref name="name"/>.
    /// Returns <c>null</c> when <paramref name="name"/> or <paramref name="text"/> is blank,
    /// or when adding a new preset would exceed <see cref="MaxPresets"/>.
    /// </summary>
    public static IReadOnlyList<PromptPreset>? Upsert(
        IReadOnlyList<PromptPreset> presets,
        string? name,
        string? text,
        Func<string>? newId = null)
    {
        var normName = NormalizeName(name);
        var normText = UserSettings.NormalizeSystemInstruction(text);
        if (normName.Length == 0 || normText.Length == 0) return null;

        var copy = presets.ToList();
        for (var i = 0; i < copy.Count; i++)
        {
            if (copy[i].Name.Equals(normName, StringComparison.OrdinalIgnoreCase))
            {
                copy[i] = copy[i] with { Name = normName, Text = normText };
                return copy;
            }
        }

        if (copy.Count >= MaxPresets) return null;
        var id = newId?.Invoke() ?? Guid.NewGuid().ToString("D");
        copy.Add(new PromptPreset(id, normName, normText));
        return copy;
    }

    public static IReadOnlyList<PromptPreset> Remove(IReadOnlyList<PromptPreset> presets, string id) =>
        presets.Where(p => !string.Equals(p.Id, id, StringComparison.Ordinal)).ToList();

    [GeneratedRegex(@"\s+")]
    private static partial Regex WhitespaceRegex();
}
