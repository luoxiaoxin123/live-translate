using System.Text.Json;
using System.Text.Json.Serialization;
using System.Threading;

namespace LiveTranslate.Core.Data;

/// <summary>
/// JSON persistence for <see cref="UserSettings"/> at %LocalAppData%\LiveTranslate\settings.json.
/// Thread-safe; writes are atomic (temp file + move). Corrupt or missing files fall back to defaults.
/// </summary>
public sealed class UserSettingsRepository
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Converters = { new JsonStringEnumConverter() },
    };

    private const int SaveDebounceMs = 400;

    private readonly string _filePath;
    private readonly object _lock = new();
    private UserSettings _current;
    private UserSettings? _pendingSave;
    private Timer? _saveTimer;

    public event Action<UserSettings>? SettingsChanged;

    public UserSettingsRepository(string? filePath = null)
    {
        _filePath = filePath ?? Path.Combine(DefaultDirectory(), "settings.json");
        _current = Load();
    }

    public static string DefaultDirectory() =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LiveTranslate");

    public UserSettings Current
    {
        get
        {
            lock (_lock) return _current;
        }
    }

    public UserSettings Update(Func<UserSettings, UserSettings> mutate)
    {
        UserSettings updated;
        lock (_lock)
        {
            updated = Normalize(mutate(_current), migratedToG4: true);
            if (updated == _current) return updated;
            _current = updated;
            _pendingSave = updated;
            _saveTimer ??= new Timer(SaveCallback, null, Timeout.Infinite, Timeout.Infinite);
            _saveTimer.Change(SaveDebounceMs, Timeout.Infinite);
        }
        SettingsChanged?.Invoke(updated);
        return updated;
    }

    /// <summary>Writes any debounced change now. Safe to call when nothing is pending.</summary>
    public void Flush()
    {
        UserSettings? toSave;
        lock (_lock)
        {
            _saveTimer?.Change(Timeout.Infinite, Timeout.Infinite);
            toSave = _pendingSave;
            _pendingSave = null;
        }
        if (toSave != null) Save(toSave);
    }

    private void SaveCallback(object? _)
    {
        UserSettings? toSave;
        lock (_lock)
        {
            toSave = _pendingSave;
            _pendingSave = null;
        }
        if (toSave != null) Save(toSave);
    }

    private UserSettings Load()
    {
        try
        {
            if (File.Exists(_filePath))
            {
                var json = File.ReadAllText(_filePath);
                var loaded = JsonSerializer.Deserialize<UserSettings>(json, JsonOptions);
                if (loaded != null)
                {
                    var needsMigration = !loaded.ModelMigratedToG4;
                    var normalized = Normalize(loaded, migratedToG4: loaded.ModelMigratedToG4);
                    if (needsMigration)
                    {
                        Save(normalized);
                    }
                    return normalized;
                }
            }
        }
        catch
        {
            // Corrupt settings file — start over with defaults.
        }
        return new UserSettings { ModelMigratedToG4 = true };
    }

    private static UserSettings Normalize(UserSettings s, bool migratedToG4)
    {
        var endpoint = string.IsNullOrWhiteSpace(s.Endpoint) ? UserSettings.DefaultEndpoint : s.Endpoint.Trim();
        var modelId = UserSettings.ResolveModelId(s.ModelId, migratedToG4);
        var instruction = UserSettings.NormalizeSystemInstruction(s.SystemInstruction);
        var presets = PromptPreset.NormalizeList(s.PromptPresets);
        var voice = s.VoiceName?.Trim() ?? "";
        if (UserSettings.IsUnsupportedCustomVoiceId(voice)) voice = "";
        var opacity = Math.Clamp(s.BackgroundOpacity, 0.0, 1.0);
        var fontSize = Math.Clamp(s.FontSize, 12.0, 32.0);
        var volume = Math.Clamp(s.TranslatedVolume, 0.0, 2.0);

        return s with
        {
            Endpoint = endpoint,
            ModelId = modelId,
            ModelMigratedToG4 = true,
            SystemInstruction = instruction,
            PromptPresets = presets,
            VoiceName = voice,
            BackgroundOpacity = opacity,
            FontSize = fontSize,
            TranslatedVolume = volume,
        };
    }

    private void Save(UserSettings settings)
    {
        try
        {
            var directory = Path.GetDirectoryName(_filePath)!;
            Directory.CreateDirectory(directory);
            var tempPath = _filePath + ".tmp";
            File.WriteAllText(tempPath, JsonSerializer.Serialize(settings, JsonOptions));
            File.Move(tempPath, _filePath, overwrite: true);
        }
        catch
        {
            // Persisting settings must never crash the app; the in-memory value stays authoritative.
        }
    }
}
