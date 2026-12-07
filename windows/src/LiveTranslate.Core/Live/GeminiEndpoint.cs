using System.Text.RegularExpressions;

namespace LiveTranslate.Core.Live;

/// <summary>
/// URL derivation helpers shared between the Live Translate WebSocket client,
/// the <c>GET /v1beta/voices</c> catalog client, and the <c>gemini-4-live</c> preview client.
/// </summary>
public static partial class GeminiEndpoint
{
    public const string DefaultVoicesUrl = "https://generativelanguage.googleapis.com/v1beta/voices";

    public static string CleanEndpoint(string? endpoint) =>
        (endpoint ?? "").Trim().Trim('"', '\'');

    /// <summary>Appends or replaces the <c>key=</c> query parameter; strips stray quotes/whitespace.</summary>
    public static string BuildWebSocketUrl(string endpoint, string apiKey)
    {
        var cleaned = CleanEndpoint(endpoint);
        var key = apiKey.Trim();
        if (KeyQueryParamRegex().IsMatch(cleaned))
        {
            // $ in the key would otherwise be interpreted as a regex substitution sequence.
            var safeKey = key.Replace("$", "$$");
            return KeyQueryValueRegex().Replace(cleaned, "${1}" + safeKey);
        }
        return cleaned + (cleaned.Contains('?') ? "&" : "?") + "key=" + key;
    }

    public static string RedactKey(string url) =>
        KeyQueryValueRegex().Replace(url, "${1}***");

    /// <summary>
    /// Derives the REST <c>/v1beta/voices</c> URL from a configured Live WebSocket endpoint
    /// so custom reverse proxies with host/path prefixes keep working.
    /// </summary>
    public static string BuildVoicesListUrl(string? wsEndpoint)
    {
        var cleaned = CleanEndpoint(wsEndpoint);
        var q = cleaned.IndexOf('?');
        if (q >= 0) cleaned = cleaned[..q];
        var hash = cleaned.IndexOf('#');
        if (hash >= 0) cleaned = cleaned[..hash];
        if (cleaned.Length == 0) return DefaultVoicesUrl;

        string httpUrl;
        if (cleaned.StartsWith("wss://", StringComparison.OrdinalIgnoreCase))
            httpUrl = "https://" + cleaned[6..];
        else if (cleaned.StartsWith("ws://", StringComparison.OrdinalIgnoreCase))
            httpUrl = "http://" + cleaned[5..];
        else if (cleaned.StartsWith("https://", StringComparison.OrdinalIgnoreCase)
                 || cleaned.StartsWith("http://", StringComparison.OrdinalIgnoreCase))
            httpUrl = cleaned;
        else
            return DefaultVoicesUrl;

        if (!Uri.TryCreate(httpUrl, UriKind.Absolute, out var uri) || string.IsNullOrWhiteSpace(uri.Authority))
            return DefaultVoicesUrl;

        var rawPath = uri.AbsolutePath;
        var wsIdx = rawPath.IndexOf("/ws/", StringComparison.Ordinal);
        string prefix;
        if (wsIdx >= 0)
            prefix = rawPath[..wsIdx];
        else if (rawPath.EndsWith("/ws", StringComparison.Ordinal))
            prefix = rawPath[..^3];
        else
        {
            var v1Idx = rawPath.IndexOf("/v1beta", StringComparison.Ordinal);
            prefix = v1Idx >= 0 ? rawPath[..v1Idx] : "";
        }
        prefix = prefix.TrimEnd('/');
        return $"{uri.Scheme}://{uri.Authority}{prefix}/v1beta/voices";
    }

    public static string CacheScopeKey(string? wsEndpoint) =>
        BuildVoicesListUrl(wsEndpoint).ToLowerInvariant();

    [GeneratedRegex(@"[?&]key=", RegexOptions.IgnoreCase)]
    private static partial Regex KeyQueryParamRegex();

    [GeneratedRegex(@"([?&]key=)[^&]*", RegexOptions.IgnoreCase)]
    private static partial Regex KeyQueryValueRegex();
}
