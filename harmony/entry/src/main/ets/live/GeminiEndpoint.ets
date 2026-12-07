/**
 * URL derivation helpers shared between the Live Translate WebSocket client,
 * the GET /v1beta/voices catalog client, and the gemini-4-live preview client.
 */
export class GeminiEndpoint {
  static readonly DEFAULT_VOICES_URL: string = 'https://generativelanguage.googleapis.com/v1beta/voices';

  static cleanEndpoint(endpoint: string): string {
    let base = endpoint.trim();
    while (base.startsWith('"') || base.startsWith('\'')) {
      base = base.substring(1);
    }
    while (base.endsWith('"') || base.endsWith('\'')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  static buildWebSocketUrl(endpoint: string, apiKey: string): string {
    const base = GeminiEndpoint.cleanEndpoint(endpoint);
    if (base.indexOf('key=') >= 0) {
      return base.replace(/([?&]key=)[^&]*/, `$1${apiKey}`);
    }
    const sep = base.indexOf('?') >= 0 ? '&' : '?';
    return `${base}${sep}key=${apiKey}`;
  }

  static redactUrl(url: string): string {
    return url.replace(/([?&]key=)[^&]+/, '$1***');
  }

  /**
   * Derives the REST /v1beta/voices URL from a configured Live WebSocket
   * endpoint so custom reverse proxies with host/path prefixes keep working.
   */
  static buildVoicesListUrl(wsEndpoint: string): string {
    let cleaned = GeminiEndpoint.cleanEndpoint(wsEndpoint);
    const qIdx = cleaned.indexOf('?');
    if (qIdx >= 0) {
      cleaned = cleaned.substring(0, qIdx);
    }
    const hIdx = cleaned.indexOf('#');
    if (hIdx >= 0) {
      cleaned = cleaned.substring(0, hIdx);
    }
    if (cleaned.length === 0) {
      return GeminiEndpoint.DEFAULT_VOICES_URL;
    }

    const lower = cleaned.toLowerCase();
    let scheme = '';
    let rest = '';
    if (lower.startsWith('wss://')) {
      scheme = 'https';
      rest = cleaned.substring(6);
    } else if (lower.startsWith('ws://')) {
      scheme = 'http';
      rest = cleaned.substring(5);
    } else if (lower.startsWith('https://')) {
      scheme = 'https';
      rest = cleaned.substring(8);
    } else if (lower.startsWith('http://')) {
      scheme = 'http';
      rest = cleaned.substring(7);
    } else {
      return GeminiEndpoint.DEFAULT_VOICES_URL;
    }

    const slashIdx = rest.indexOf('/');
    const authority = slashIdx >= 0 ? rest.substring(0, slashIdx) : rest;
    const rawPath = slashIdx >= 0 ? rest.substring(slashIdx) : '';
    if (authority.trim().length === 0) {
      return GeminiEndpoint.DEFAULT_VOICES_URL;
    }

    let prefix = '';
    const wsIdx = rawPath.indexOf('/ws/');
    if (wsIdx >= 0) {
      prefix = rawPath.substring(0, wsIdx);
    } else if (rawPath.endsWith('/ws')) {
      prefix = rawPath.substring(0, rawPath.length - 3);
    } else {
      const v1Idx = rawPath.indexOf('/v1beta');
      if (v1Idx >= 0) {
        prefix = rawPath.substring(0, v1Idx);
      }
    }
    while (prefix.endsWith('/')) {
      prefix = prefix.substring(0, prefix.length - 1);
    }

    return `${scheme}://${authority}${prefix}/v1beta/voices`;
  }

  static cacheScopeKey(wsEndpoint: string): string {
    return GeminiEndpoint.buildVoicesListUrl(wsEndpoint).toLowerCase();
  }
}
