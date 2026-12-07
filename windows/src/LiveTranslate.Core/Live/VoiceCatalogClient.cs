using System.Net;
using System.Text.Json;
using System.Text.Json.Serialization;
using LiveTranslate.Core.Data;

namespace LiveTranslate.Core.Live;

public sealed record PrebuiltVoice(
    string Id,
    string DisplayName,
    string LanguageCode = "",
    string RegionCode = "",
    string Accent = "",
    string Gender = "",
    string Pitch = "",
    string Persona = "",
    string Context = "",
    string Description = "",
    bool Featured = false);

public enum VoiceScopeFilter
{
    All,
    TargetLanguage,
    Featured,
}

public enum VoiceGenderFilter
{
    Any,
    Female,
    Male,
    Neutral,
}

public sealed record VoiceCatalogResult(
    bool Ok,
    IReadOnlyList<PrebuiltVoice> Voices,
    bool FromRemote,
    bool FromCache,
    string ErrorMessage = "");

public sealed record VoicesPage(
    IReadOnlyList<PrebuiltVoice> Voices,
    string? NextPageToken);

/// <summary>
/// Fetches and caches <c>prebuilt</c> preset voices from <c>GET /v1beta/voices?type=prebuilt</c>.
/// <c>gemini-4-live-translate</c> rejects custom Voices API IDs (<c>voice_...</c>, <c>voicekey_...</c>)
/// with <c>400 INVALID_ARGUMENT</c>, so filtering is enforced both in the query string and on the parsed payload.
/// </summary>
public static class VoiceCatalogClient
{
    private const int PageSize = 1000;
    private const int MaxPages = 10;
    private static readonly TimeSpan CacheTtl = TimeSpan.FromHours(24);

    private static readonly JsonSerializerOptions CacheJsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    private static readonly HttpClient SharedHttp = new()
    {
        Timeout = TimeSpan.FromSeconds(25),
    };

    private sealed record DiskCache(string ScopeKey, long FetchedAtMs, List<PrebuiltVoice> Voices);

    /// <summary>30 official Gemini studio prebuilt voices — always available offline.</summary>
    public static readonly IReadOnlyList<PrebuiltVoice> FeaturedVoices =
    [
        Studio("Zephyr", "Bright"),
        Studio("Puck", "Upbeat"),
        Studio("Charon", "Informative"),
        Studio("Kore", "Firm"),
        Studio("Fenrir", "Excitable"),
        Studio("Leda", "Youthful"),
        Studio("Orus", "Firm"),
        Studio("Aoede", "Breezy"),
        Studio("Callirrhoe", "Easy-going"),
        Studio("Autonoe", "Bright"),
        Studio("Enceladus", "Breathy"),
        Studio("Iapetus", "Clear"),
        Studio("Umbriel", "Easy-going"),
        Studio("Algieba", "Smooth"),
        Studio("Despina", "Smooth"),
        Studio("Erinome", "Clear"),
        Studio("Algenib", "Gravelly"),
        Studio("Rasalgethi", "Informative"),
        Studio("Laomedeia", "Upbeat"),
        Studio("Achernar", "Soft"),
        Studio("Alnilam", "Firm"),
        Studio("Schedar", "Even"),
        Studio("Gacrux", "Mature"),
        Studio("Pulcherrima", "Forward"),
        Studio("Achird", "Friendly"),
        Studio("Zubenelgenubi", "Casual"),
        Studio("Vindemiatrix", "Gentle"),
        Studio("Sadachbia", "Lively"),
        Studio("Sadaltager", "Knowledgeable"),
        Studio("Sulafat", "Warm"),
    ];

    private static readonly Dictionary<string, PrebuiltVoice> FeaturedById =
        FeaturedVoices.ToDictionary(v => v.Id, StringComparer.OrdinalIgnoreCase);

    private static readonly Dictionary<string, int> FeaturedOrder =
        FeaturedVoices.Select((v, i) => (v.Id, i)).ToDictionary(x => x.Id, x => x.i, StringComparer.OrdinalIgnoreCase);

    private static PrebuiltVoice Studio(string name, string style) =>
        new(name, name, Persona: style, Featured: true);

    public static string DefaultCachePath() =>
        Path.Combine(UserSettingsRepository.DefaultDirectory(), "voices_prebuilt_cache.json");

    public static PrebuiltVoice? FindById(IReadOnlyList<PrebuiltVoice> voices, string? id)
    {
        var trimmed = id?.Trim() ?? "";
        if (trimmed.Length == 0) return null;
        return voices.FirstOrDefault(v => v.Id.Equals(trimmed, StringComparison.OrdinalIgnoreCase));
    }

    public static async Task<VoiceCatalogResult> LoadPrebuiltVoicesAsync(
        string wsEndpoint,
        IEnumerable<string> apiKeys,
        string? cachePath = null,
        bool forceRefresh = false,
        Action<string>? onKeyFailed = null,
        CancellationToken ct = default)
    {
        var path = cachePath ?? DefaultCachePath();
        var scopeKey = GeminiEndpoint.CacheScopeKey(wsEndpoint);
        if (!forceRefresh)
        {
            var cached = ReadFreshCache(path, scopeKey);
            if (cached != null)
            {
                return new VoiceCatalogResult(true, cached, FromRemote: true, FromCache: true);
            }
        }

        var cleanedKeys = apiKeys
            .Select(k => k.Trim())
            .Where(k => k.Length > 0)
            .Distinct(StringComparer.Ordinal)
            .ToList();
        if (cleanedKeys.Count == 0)
        {
            return new VoiceCatalogResult(false, FeaturedVoices, FromRemote: false, FromCache: false, "API key is empty");
        }

        var baseUrl = GeminiEndpoint.BuildVoicesListUrl(wsEndpoint);
        var lastError = "Failed to load voices";

        foreach (var key in cleanedKeys)
        {
            ct.ThrowIfCancellationRequested();
            var (ok, voices, error, isKeyFailure) = await FetchAllPagesAsync(baseUrl, key, ct).ConfigureAwait(false);
            if (ok)
            {
                var merged = MergeWithFeatured(voices);
                WriteCache(path, scopeKey, merged);
                return new VoiceCatalogResult(true, merged, FromRemote: true, FromCache: false);
            }
            lastError = error;
            if (isKeyFailure || LiveTranslateClient.IsKeyError(error))
            {
                onKeyFailed?.Invoke(key);
                continue;
            }
            break;
        }

        return new VoiceCatalogResult(false, FeaturedVoices, FromRemote: false, FromCache: false, lastError);
    }

    private static async Task<(bool Ok, List<PrebuiltVoice> Voices, string Error, bool KeyFailure)> FetchAllPagesAsync(
        string baseUrl,
        string apiKey,
        CancellationToken ct)
    {
        var collected = new List<PrebuiltVoice>(256);
        var seenTokens = new HashSet<string>(StringComparer.Ordinal);
        string? pageToken = null;

        try
        {
            for (var page = 0; page < MaxPages; page++)
            {
                var sep = baseUrl.Contains('?') ? '&' : '?';
                var url = $"{baseUrl}{sep}type=prebuilt&page_size={PageSize}";
                if (!string.IsNullOrWhiteSpace(pageToken))
                {
                    url += "&page_token=" + Uri.EscapeDataString(pageToken);
                }

                using var request = new HttpRequestMessage(HttpMethod.Get, url);
                request.Headers.TryAddWithoutValidation("x-goog-api-key", apiKey);
                using var response = await SharedHttp.SendAsync(request, ct).ConfigureAwait(false);
                var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
                if (!response.IsSuccessStatusCode)
                {
                    var code = (int)response.StatusCode;
                    var detail = ExtractErrorMessage(body);
                    var formatted = string.IsNullOrEmpty(detail) ? $"HTTP {code}" : $"HTTP {code}: {detail}";
                    var keyFail = response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden or HttpStatusCode.TooManyRequests
                                  || LiveTranslateClient.IsKeyError(body);
                    return (false, collected, formatted, keyFail);
                }

                var parsed = ParseVoicesPage(body);
                collected.AddRange(parsed.Voices);
                var next = parsed.NextPageToken?.Trim();
                if (string.IsNullOrEmpty(next) || !seenTokens.Add(next))
                {
                    return (true, collected, "", false);
                }
                pageToken = next;
            }
            return (true, collected, "", false);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            return (false, collected, ex.Message, false);
        }
    }

    public static VoicesPage ParseVoicesPage(string body)
    {
        if (string.IsNullOrWhiteSpace(body)) return new VoicesPage(Array.Empty<PrebuiltVoice>(), null);
        try
        {
            using var doc = JsonDocument.Parse(body);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) return new VoicesPage(Array.Empty<PrebuiltVoice>(), null);

            var nextToken = StringOf(root, "next_page_token", "nextPageToken");
            if (!root.TryGetProperty("voices", out var arr) || arr.ValueKind != JsonValueKind.Array)
                return new VoicesPage(Array.Empty<PrebuiltVoice>(), nextToken);

            var list = new List<PrebuiltVoice>(arr.GetArrayLength());
            foreach (var el in arr.EnumerateArray())
            {
                if (el.ValueKind != JsonValueKind.Object) continue;
                var type = StringOf(el, "type")?.ToLowerInvariant() ?? "";
                if (type.Length > 0 && type != "prebuilt") continue;

                var rawId = StringOf(el, "id");
                if (string.IsNullOrWhiteSpace(rawId))
                {
                    var fullName = StringOf(el, "name");
                    if (!string.IsNullOrWhiteSpace(fullName))
                    {
                        var slash = fullName.LastIndexOf('/');
                        rawId = slash >= 0 ? fullName[(slash + 1)..] : fullName;
                    }
                }
                var id = rawId?.Trim() ?? "";
                if (id.Length == 0 || UserSettings.IsUnsupportedCustomVoiceId(id)) continue;

                var displayName = StringOf(el, "display_name", "displayName")?.Trim();
                if (string.IsNullOrEmpty(displayName)) displayName = id;

                FeaturedById.TryGetValue(id, out var studio);
                var persona = StringOf(el, "persona")?.Trim() ?? "";
                if (persona.Length == 0 && studio != null) persona = studio.Persona;

                list.Add(new PrebuiltVoice(
                    Id: id,
                    DisplayName: displayName,
                    LanguageCode: StringOf(el, "language_code", "languageCode")?.Trim() ?? "",
                    RegionCode: StringOf(el, "region_code", "regionCode")?.Trim() ?? "",
                    Accent: StringOf(el, "accent")?.Trim() ?? "",
                    Gender: (StringOf(el, "gender")?.Trim() ?? "").ToLowerInvariant(),
                    Pitch: (StringOf(el, "pitch")?.Trim() ?? "").ToLowerInvariant(),
                    Persona: persona,
                    Context: StringOf(el, "context")?.Trim() ?? "",
                    Description: StringOf(el, "description")?.Trim() ?? "",
                    Featured: studio != null));
            }
            return new VoicesPage(list, nextToken);
        }
        catch (JsonException)
        {
            return new VoicesPage(Array.Empty<PrebuiltVoice>(), null);
        }
    }

    public static IReadOnlyList<PrebuiltVoice> MergeWithFeatured(IEnumerable<PrebuiltVoice> remote)
    {
        var byKey = new Dictionary<string, PrebuiltVoice>(StringComparer.OrdinalIgnoreCase);
        foreach (var voice in remote)
        {
            if (string.IsNullOrWhiteSpace(voice.Id) || UserSettings.IsUnsupportedCustomVoiceId(voice.Id)) continue;
            if (FeaturedById.TryGetValue(voice.Id, out var studio))
            {
                byKey[voice.Id] = voice with
                {
                    Featured = true,
                    Persona = string.IsNullOrWhiteSpace(voice.Persona) ? studio.Persona : voice.Persona,
                };
            }
            else
            {
                byKey[voice.Id] = voice;
            }
        }
        foreach (var studio in FeaturedVoices)
        {
            byKey.TryAdd(studio.Id, studio);
        }

        return byKey.Values
            .OrderByDescending(v => v.Featured)
            .ThenBy(v => FeaturedOrder.TryGetValue(v.Id, out var idx) ? idx : int.MaxValue)
            .ThenBy(v => v.DisplayName, StringComparer.OrdinalIgnoreCase)
            .ThenBy(v => v.Id, StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    public static IReadOnlyList<PrebuiltVoice> FilterVoices(
        IReadOnlyList<PrebuiltVoice> voices,
        string? query,
        VoiceScopeFilter scope,
        VoiceGenderFilter gender,
        string targetLanguageCode)
    {
        var tokens = (query ?? "").Trim().ToLowerInvariant()
            .Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        var wantedGender = gender switch
        {
            VoiceGenderFilter.Female => "female",
            VoiceGenderFilter.Male => "male",
            VoiceGenderFilter.Neutral => "neutral",
            _ => null,
        };

        var result = new List<PrebuiltVoice>(voices.Count);
        foreach (var voice in voices)
        {
            var scopeOk = scope switch
            {
                VoiceScopeFilter.All => true,
                VoiceScopeFilter.Featured => voice.Featured,
                VoiceScopeFilter.TargetLanguage => MatchesTargetLanguage(voice.LanguageCode, targetLanguageCode),
                _ => true,
            };
            if (!scopeOk) continue;

            if (wantedGender != null && !voice.Gender.Equals(wantedGender, StringComparison.OrdinalIgnoreCase))
                continue;

            if (tokens.Length > 0)
            {
                var haystack = $"{voice.Id} {voice.DisplayName} {voice.LanguageCode} {voice.RegionCode} {voice.Accent} {voice.Gender} {voice.Pitch} {voice.Persona} {voice.Context} {voice.Description}"
                    .ToLowerInvariant();
                var allMatched = true;
                foreach (var token in tokens)
                {
                    if (!haystack.Contains(token, StringComparison.Ordinal))
                    {
                        allMatched = false;
                        break;
                    }
                }
                if (!allMatched) continue;
            }

            result.Add(voice);
        }
        return result;
    }

    /// <summary>
    /// Matches catalog BCP-47 tags (e.g. <c>en-US</c>, <c>cmn-CN</c>, <c>zh-TW</c>, <c>nb-NO</c>)
    /// against Live Translate target language codes (e.g. <c>en</c>, <c>zh-Hans</c>, <c>zh-Hant</c>, <c>no</c>).
    /// </summary>
    public static bool MatchesTargetLanguage(string? voiceLanguageCode, string? targetLanguageCode)
    {
        var voice = (voiceLanguageCode ?? "").Trim().Replace('_', '-').ToLowerInvariant();
        var target = (targetLanguageCode ?? "").Trim().Replace('_', '-').ToLowerInvariant();
        if (voice.Length == 0 || target.Length == 0) return false;
        if (voice == target) return true;

        var voiceParts = voice.Split('-');
        var voicePrimary = voiceParts[0];

        return target switch
        {
            "zh-hans" => (voicePrimary is "zh" or "cmn")
                         && (voiceParts.Length == 1 || voiceParts.Any(p => p is "hans" or "cn" or "sg")),
            "zh-hant" => (voicePrimary is "zh" or "cmn" or "yue")
                         && (voicePrimary == "yue" || voiceParts.Any(p => p is "hant" or "tw" or "hk" or "mo")),
            "pt-br" => voice is "pt" or "pt-br" || voice.StartsWith("pt-br-", StringComparison.Ordinal),
            "pt-pt" => voice is "pt" or "pt-pt" || voice.StartsWith("pt-pt-", StringComparison.Ordinal),
            "no" => voicePrimary is "no" or "nb" or "nn",
            "fil" => voicePrimary is "fil" or "tl",
            "he" => voicePrimary is "he" or "iw",
            "id" => voicePrimary is "id" or "in",
            "jv" => voicePrimary is "jv" or "jw",
            _ => voicePrimary == target.Split('-')[0],
        };
    }

    private static IReadOnlyList<PrebuiltVoice>? ReadFreshCache(string path, string scopeKey)
    {
        try
        {
            if (!File.Exists(path)) return null;
            var payload = JsonSerializer.Deserialize<DiskCache>(File.ReadAllText(path), CacheJsonOptions);
            if (payload is null || !string.Equals(payload.ScopeKey, scopeKey, StringComparison.Ordinal))
                return null;
            var ageMs = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() - payload.FetchedAtMs;
            if (ageMs < 0 || ageMs > (long)CacheTtl.TotalMilliseconds || payload.Voices.Count == 0)
                return null;
            return payload.Voices.Where(v => !UserSettings.IsUnsupportedCustomVoiceId(v.Id)).ToList();
        }
        catch
        {
            return null;
        }
    }

    private static void WriteCache(string path, string scopeKey, IReadOnlyList<PrebuiltVoice> voices)
    {
        try
        {
            var dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            var tmp = path + ".tmp";
            var json = JsonSerializer.Serialize(
                new DiskCache(scopeKey, DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(), voices.ToList()),
                CacheJsonOptions);
            File.WriteAllText(tmp, json);
            File.Move(tmp, path, overwrite: true);
        }
        catch
        {
        }
    }

    private static string ExtractErrorMessage(string body)
    {
        if (string.IsNullOrWhiteSpace(body)) return "";
        try
        {
            using var doc = JsonDocument.Parse(body);
            if (!doc.RootElement.TryGetProperty("error", out var err) || err.ValueKind != JsonValueKind.Object)
                return "";
            var status = StringOf(err, "status");
            var msg = StringOf(err, "message");
            return string.Join(": ", new[] { status, msg }.Where(s => !string.IsNullOrWhiteSpace(s)));
        }
        catch
        {
            return "";
        }
    }

    private static string? StringOf(JsonElement obj, params string[] keys)
    {
        foreach (var key in keys)
        {
            if (obj.TryGetProperty(key, out var prop) && prop.ValueKind == JsonValueKind.String)
            {
                var value = prop.GetString();
                if (!string.IsNullOrWhiteSpace(value)) return value;
            }
        }
        return null;
    }
}
