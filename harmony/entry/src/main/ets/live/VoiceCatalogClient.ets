import { fileIo } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { UserSettings } from '../model/UserSettings';
import { GeminiEndpoint } from './GeminiEndpoint';
import { LiveTranslateClient } from './LiveTranslateClient';

export enum VoiceScopeFilter {
  ALL = 'ALL',
  TARGET_LANGUAGE = 'TARGET_LANGUAGE',
  FEATURED = 'FEATURED'
}

export enum VoiceGenderFilter {
  ANY = '',
  FEMALE = 'female',
  MALE = 'male',
  NEUTRAL = 'neutral'
}

export class PrebuiltVoice {
  readonly id: string;
  readonly displayName: string;
  readonly languageCode: string;
  readonly regionCode: string;
  readonly accent: string;
  readonly gender: string;
  readonly pitch: string;
  readonly persona: string;
  readonly context: string;
  readonly description: string;
  readonly featured: boolean;

  constructor(
    id: string,
    displayName: string,
    languageCode: string = '',
    regionCode: string = '',
    accent: string = '',
    gender: string = '',
    pitch: string = '',
    persona: string = '',
    context: string = '',
    description: string = '',
    featured: boolean = false
  ) {
    this.id = id;
    this.displayName = displayName;
    this.languageCode = languageCode;
    this.regionCode = regionCode;
    this.accent = accent;
    this.gender = gender;
    this.pitch = pitch;
    this.persona = persona;
    this.context = context;
    this.description = description;
    this.featured = featured;
  }

  withFeatured(featured: boolean, fallbackPersona: string): PrebuiltVoice {
    return new PrebuiltVoice(
      this.id,
      this.displayName,
      this.languageCode,
      this.regionCode,
      this.accent,
      this.gender,
      this.pitch,
      this.persona.trim().length > 0 ? this.persona : fallbackPersona,
      this.context,
      this.description,
      featured
    );
  }
}

export class VoiceCatalogResult {
  readonly ok: boolean;
  readonly voices: Array<PrebuiltVoice>;
  readonly fromRemote: boolean;
  readonly fromCache: boolean;
  readonly errorMessage: string;

  constructor(
    ok: boolean,
    voices: Array<PrebuiltVoice>,
    fromRemote: boolean,
    fromCache: boolean,
    errorMessage: string = ''
  ) {
    this.ok = ok;
    this.voices = voices;
    this.fromRemote = fromRemote;
    this.fromCache = fromCache;
    this.errorMessage = errorMessage;
  }
}

export class VoicesPage {
  readonly voices: Array<PrebuiltVoice>;
  readonly nextPageToken: string | null;

  constructor(voices: Array<PrebuiltVoice>, nextPageToken: string | null) {
    this.voices = voices;
    this.nextPageToken = nextPageToken;
  }
}

interface RawVoiceItemPayload {
  type?: string;
  id?: string;
  name?: string;
  display_name?: string;
  displayName?: string;
  language_code?: string;
  languageCode?: string;
  region_code?: string;
  regionCode?: string;
  accent?: string;
  gender?: string;
  pitch?: string;
  persona?: string;
  context?: string;
  description?: string;
  featured?: boolean;
}

interface RawVoicesResponsePayload {
  voices?: Array<RawVoiceItemPayload>;
  next_page_token?: string;
  nextPageToken?: string;
}

interface RawErrorBody {
  status?: string;
  message?: string;
}

interface RawErrorEnvelope {
  error?: RawErrorBody;
}

interface CachedVoiceItem {
  id: string;
  displayName: string;
  languageCode: string;
  regionCode: string;
  accent: string;
  gender: string;
  pitch: string;
  persona: string;
  context: string;
  description: string;
  featured: boolean;
}

interface VoicesDiskCache {
  scopeKey: string;
  fetchedAtMs: number;
  voices: Array<CachedVoiceItem>;
}

interface PageFetchOutcome {
  ok: boolean;
  voices: Array<PrebuiltVoice>;
  errorMessage: string;
  keyFailure: boolean;
}

function makeStudioVoice(name: string, style: string): PrebuiltVoice {
  return new PrebuiltVoice(name, name, '', '', '', '', '', style, '', '', true);
}

/**
 * Fetches and caches prebuilt preset voices from GET /v1beta/voices?type=prebuilt.
 * Defensively excludes non-prebuilt entries and custom voice_/voicekey_ IDs, which
 * gemini-4-live-translate rejects with 400 INVALID_ARGUMENT.
 */
export class VoiceCatalogClient {
  private static readonly PAGE_SIZE: number = 1000;
  private static readonly MAX_PAGES: number = 10;
  private static readonly CACHE_TTL_MS: number = 24 * 60 * 60 * 1000;

  static readonly FEATURED_VOICES: Array<PrebuiltVoice> = [
    makeStudioVoice('Zephyr', 'Bright'),
    makeStudioVoice('Puck', 'Upbeat'),
    makeStudioVoice('Charon', 'Informative'),
    makeStudioVoice('Kore', 'Firm'),
    makeStudioVoice('Fenrir', 'Excitable'),
    makeStudioVoice('Leda', 'Youthful'),
    makeStudioVoice('Orus', 'Firm'),
    makeStudioVoice('Aoede', 'Breezy'),
    makeStudioVoice('Callirrhoe', 'Easy-going'),
    makeStudioVoice('Autonoe', 'Bright'),
    makeStudioVoice('Enceladus', 'Breathy'),
    makeStudioVoice('Iapetus', 'Clear'),
    makeStudioVoice('Umbriel', 'Easy-going'),
    makeStudioVoice('Algieba', 'Smooth'),
    makeStudioVoice('Despina', 'Smooth'),
    makeStudioVoice('Erinome', 'Clear'),
    makeStudioVoice('Algenib', 'Gravelly'),
    makeStudioVoice('Rasalgethi', 'Informative'),
    makeStudioVoice('Laomedeia', 'Upbeat'),
    makeStudioVoice('Achernar', 'Soft'),
    makeStudioVoice('Alnilam', 'Firm'),
    makeStudioVoice('Schedar', 'Even'),
    makeStudioVoice('Gacrux', 'Mature'),
    makeStudioVoice('Pulcherrima', 'Forward'),
    makeStudioVoice('Achird', 'Friendly'),
    makeStudioVoice('Zubenelgenubi', 'Casual'),
    makeStudioVoice('Vindemiatrix', 'Gentle'),
    makeStudioVoice('Sadachbia', 'Lively'),
    makeStudioVoice('Sadaltager', 'Knowledgeable'),
    makeStudioVoice('Sulafat', 'Warm')
  ];

  private static featuredMap: Map<string, PrebuiltVoice> | null = null;
  private static featuredOrderMap: Map<string, number> | null = null;

  private static getFeaturedMap(): Map<string, PrebuiltVoice> {
    if (VoiceCatalogClient.featuredMap === null) {
      const m: Map<string, PrebuiltVoice> = new Map<string, PrebuiltVoice>();
      const order: Map<string, number> = new Map<string, number>();
      for (let i = 0; i < VoiceCatalogClient.FEATURED_VOICES.length; i++) {
        const v = VoiceCatalogClient.FEATURED_VOICES[i];
        const key = v.id.toLowerCase();
        m.set(key, v);
        order.set(key, i);
      }
      VoiceCatalogClient.featuredMap = m;
      VoiceCatalogClient.featuredOrderMap = order;
    }
    return VoiceCatalogClient.featuredMap;
  }

  private static getFeaturedOrder(idLower: string): number {
    VoiceCatalogClient.getFeaturedMap();
    const order = VoiceCatalogClient.featuredOrderMap;
    if (order === null) {
      return 0x7FFFFFFF;
    }
    const val = order.get(idLower);
    return val !== undefined ? val : 0x7FFFFFFF;
  }

  static findById(voices: Array<PrebuiltVoice>, id: string): PrebuiltVoice | null {
    const lower = id.trim().toLowerCase();
    if (lower.length === 0) {
      return null;
    }
    for (let i = 0; i < voices.length; i++) {
      if (voices[i].id.toLowerCase() === lower) {
        return voices[i];
      }
    }
    return null;
  }

  static async loadPrebuiltVoices(
    wsEndpoint: string,
    apiKeys: Array<string>,
    cachePath: string,
    forceRefresh: boolean = false,
    onKeyFailed?: (key: string) => void
  ): Promise<VoiceCatalogResult> {
    const scopeKey = GeminiEndpoint.cacheScopeKey(wsEndpoint);
    if (!forceRefresh) {
      const cached = VoiceCatalogClient.readFreshCache(cachePath, scopeKey);
      if (cached !== null) {
        return new VoiceCatalogResult(true, cached, true, true);
      }
    }

    const cleanedKeys: Array<string> = [];
    const seenKeys: Set<string> = new Set<string>();
    for (let i = 0; i < apiKeys.length; i++) {
      const k = apiKeys[i].trim();
      if (k.length > 0 && !seenKeys.has(k)) {
        seenKeys.add(k);
        cleanedKeys.push(k);
      }
    }
    if (cleanedKeys.length === 0) {
      return new VoiceCatalogResult(false, VoiceCatalogClient.FEATURED_VOICES, false, false, 'API key is empty');
    }

    const baseUrl = GeminiEndpoint.buildVoicesListUrl(wsEndpoint);
    let lastError = 'Failed to load voices';

    for (let i = 0; i < cleanedKeys.length; i++) {
      const key = cleanedKeys[i];
      const attempt = await VoiceCatalogClient.fetchAllPages(baseUrl, key);
      if (attempt.ok) {
        const merged = VoiceCatalogClient.mergeWithFeatured(attempt.voices);
        VoiceCatalogClient.writeCache(cachePath, scopeKey, merged);
        return new VoiceCatalogResult(true, merged, true, false);
      }
      lastError = attempt.errorMessage;
      if (attempt.keyFailure || LiveTranslateClient.isKeyError(lastError)) {
        if (onKeyFailed !== undefined) {
          onKeyFailed(key);
        }
        continue;
      }
      break;
    }

    return new VoiceCatalogResult(false, VoiceCatalogClient.FEATURED_VOICES, false, false, lastError);
  }

  private static async fetchAllPages(baseUrl: string, apiKey: string): Promise<PageFetchOutcome> {
    const collected: Array<PrebuiltVoice> = [];
    const seenTokens: Set<string> = new Set<string>();
    let pageToken: string | null = null;

    for (let page = 0; page < VoiceCatalogClient.MAX_PAGES; page++) {
      const sep = baseUrl.indexOf('?') >= 0 ? '&' : '?';
      let url = `${baseUrl}${sep}type=prebuilt&page_size=${VoiceCatalogClient.PAGE_SIZE}`;
      if (pageToken !== null && pageToken.length > 0) {
        url += `&page_token=${encodeURIComponent(pageToken)}`;
      }

      const client = http.createHttp();
      try {
        const response = await client.request(url, {
          method: http.RequestMethod.GET,
          connectTimeout: 15000,
          readTimeout: 25000,
          expectDataType: http.HttpDataType.STRING,
          header: {
            'x-goog-api-key': apiKey
          }
        });
        const body = typeof response.result === 'string' ? response.result : '';
        const code = response.responseCode;
        if (code < 200 || code >= 300) {
          const detail = VoiceCatalogClient.extractErrorMessage(body);
          const formatted = detail.length > 0 ? `HTTP ${code}: ${detail}` : `HTTP ${code}`;
          const isKeyErr = code === 401 || code === 403 || code === 429 || LiveTranslateClient.isKeyError(body);
          return {
            ok: false,
            voices: [],
            errorMessage: formatted,
            keyFailure: isKeyErr
          };
        }
        const parsed = VoiceCatalogClient.parseVoicesPage(body);
        for (let i = 0; i < parsed.voices.length; i++) {
          collected.push(parsed.voices[i]);
        }
        const next = parsed.nextPageToken !== null ? parsed.nextPageToken.trim() : '';
        if (next.length === 0 || seenTokens.has(next)) {
          return {
            ok: true,
            voices: collected,
            errorMessage: '',
            keyFailure: false
          };
        }
        seenTokens.add(next);
        pageToken = next;
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        return {
          ok: false,
          voices: [],
          errorMessage: msg.length > 0 ? msg : 'Network error',
          keyFailure: false
        };
      } finally {
        client.destroy();
      }
    }

    return {
      ok: true,
      voices: collected,
      errorMessage: '',
      keyFailure: false
    };
  }

  static parseVoicesPage(body: string): VoicesPage {
    if (body.trim().length === 0) {
      return new VoicesPage([], null);
    }
    try {
      const root = JSON.parse(body) as RawVoicesResponsePayload;
      const nextRaw = root.next_page_token ?? root.nextPageToken;
      const nextToken = nextRaw !== undefined && String(nextRaw).trim().length > 0
        ? String(nextRaw).trim()
        : null;
      const arr = root.voices;
      if (arr === undefined || !Array.isArray(arr)) {
        return new VoicesPage([], nextToken);
      }

      const featuredById = VoiceCatalogClient.getFeaturedMap();
      const out: Array<PrebuiltVoice> = [];
      for (let i = 0; i < arr.length; i++) {
        const item = arr[i];
        if (item === null || item === undefined) {
          continue;
        }
        const typeStr = item.type !== undefined ? String(item.type).trim().toLowerCase() : '';
        if (typeStr.length > 0 && typeStr !== 'prebuilt') {
          continue;
        }
        let rawId = item.id !== undefined ? String(item.id).trim() : '';
        if (rawId.length === 0 && item.name !== undefined) {
          const fullName = String(item.name).trim();
          const lastSlash = fullName.lastIndexOf('/');
          rawId = lastSlash >= 0 ? fullName.substring(lastSlash + 1).trim() : fullName;
        }
        if (rawId.length === 0 || UserSettings.isUnsupportedCustomVoiceId(rawId)) {
          continue;
        }

        const rawDisplay = item.display_name ?? item.displayName;
        const displayName = rawDisplay !== undefined && String(rawDisplay).trim().length > 0
          ? String(rawDisplay).trim()
          : rawId;
        const featuredMeta = featuredById.get(rawId.toLowerCase());
        const rawPersona = item.persona !== undefined ? String(item.persona).trim() : '';
        const persona = rawPersona.length > 0
          ? rawPersona
          : (featuredMeta !== undefined ? featuredMeta.persona : '');

        const langCode = VoiceCatalogClient.firstNonBlank(item.language_code, item.languageCode);
        const regionCode = VoiceCatalogClient.firstNonBlank(item.region_code, item.regionCode);
        const accent = item.accent !== undefined ? String(item.accent).trim() : '';
        const gender = item.gender !== undefined ? String(item.gender).trim().toLowerCase() : '';
        const pitch = item.pitch !== undefined ? String(item.pitch).trim().toLowerCase() : '';
        const ctx = item.context !== undefined ? String(item.context).trim() : '';
        const desc = item.description !== undefined ? String(item.description).trim() : '';

        out.push(new PrebuiltVoice(
          rawId,
          displayName,
          langCode,
          regionCode,
          accent,
          gender,
          pitch,
          persona,
          ctx,
          desc,
          featuredMeta !== undefined
        ));
      }
      return new VoicesPage(out, nextToken);
    } catch (_err) {
      return new VoicesPage([], null);
    }
  }

  static mergeWithFeatured(remote: Array<PrebuiltVoice>): Array<PrebuiltVoice> {
    const featuredById = VoiceCatalogClient.getFeaturedMap();
    const byKey: Map<string, PrebuiltVoice> = new Map<string, PrebuiltVoice>();
    for (let i = 0; i < remote.length; i++) {
      const v = remote[i];
      const key = v.id.toLowerCase();
      if (key.length === 0 || UserSettings.isUnsupportedCustomVoiceId(v.id)) {
        continue;
      }
      const studio = featuredById.get(key);
      if (studio !== undefined) {
        byKey.set(key, v.withFeatured(true, studio.persona));
      } else {
        byKey.set(key, v);
      }
    }
    for (let i = 0; i < VoiceCatalogClient.FEATURED_VOICES.length; i++) {
      const studio = VoiceCatalogClient.FEATURED_VOICES[i];
      const key = studio.id.toLowerCase();
      if (!byKey.has(key)) {
        byKey.set(key, studio);
      }
    }

    const list: Array<PrebuiltVoice> = [];
    byKey.forEach((value: PrebuiltVoice) => {
      list.push(value);
    });
    list.sort((a: PrebuiltVoice, b: PrebuiltVoice): number => {
      if (a.featured !== b.featured) {
        return a.featured ? -1 : 1;
      }
      const aOrder = VoiceCatalogClient.getFeaturedOrder(a.id.toLowerCase());
      const bOrder = VoiceCatalogClient.getFeaturedOrder(b.id.toLowerCase());
      if (aOrder !== bOrder) {
        return aOrder - bOrder;
      }
      const aName = a.displayName.toLowerCase();
      const bName = b.displayName.toLowerCase();
      if (aName !== bName) {
        return aName < bName ? -1 : 1;
      }
      const aId = a.id.toLowerCase();
      const bId = b.id.toLowerCase();
      if (aId !== bId) {
        return aId < bId ? -1 : 1;
      }
      return 0;
    });
    return list;
  }

  static filterVoices(
    voices: Array<PrebuiltVoice>,
    query: string,
    scope: VoiceScopeFilter,
    gender: VoiceGenderFilter,
    targetLanguageCode: string
  ): Array<PrebuiltVoice> {
    const rawTokens = query.trim().toLowerCase().split(/\s+/);
    const tokens: Array<string> = [];
    for (let i = 0; i < rawTokens.length; i++) {
      if (rawTokens[i].length > 0) {
        tokens.push(rawTokens[i]);
      }
    }
    const wantedGender: string = gender;
    const out: Array<PrebuiltVoice> = [];
    for (let i = 0; i < voices.length; i++) {
      const v = voices[i];
      if (scope === VoiceScopeFilter.FEATURED && !v.featured) {
        continue;
      }
      if (scope === VoiceScopeFilter.TARGET_LANGUAGE &&
        !VoiceCatalogClient.matchesTargetLanguage(v.languageCode, targetLanguageCode)) {
        continue;
      }
      if (wantedGender.length > 0 && v.gender.toLowerCase() !== wantedGender) {
        continue;
      }
      if (tokens.length > 0) {
        const haystack = `${v.id} ${v.displayName} ${v.languageCode} ${v.regionCode} ${v.accent} ${v.gender} ${v.pitch} ${v.persona} ${v.context} ${v.description}`.toLowerCase();
        let allMatched = true;
        for (let t = 0; t < tokens.length; t++) {
          if (haystack.indexOf(tokens[t]) < 0) {
            allMatched = false;
            break;
          }
        }
        if (!allMatched) {
          continue;
        }
      }
      out.push(v);
    }
    return out;
  }

  static matchesTargetLanguage(voiceLanguageCode: string, targetLanguageCode: string): boolean {
    const voice = voiceLanguageCode.trim().replace(/_/g, '-').toLowerCase();
    const target = targetLanguageCode.trim().replace(/_/g, '-').toLowerCase();
    if (voice.length === 0 || target.length === 0) {
      return false;
    }
    if (voice === target) {
      return true;
    }
    const voiceParts = voice.split('-');
    const voicePrimary = voiceParts[0];

    if (target === 'zh-hans') {
      if (voicePrimary !== 'zh' && voicePrimary !== 'cmn') {
        return false;
      }
      if (voiceParts.length === 1) {
        return true;
      }
      return VoiceCatalogClient.hasAnyPart(voiceParts, ['hans', 'cn', 'sg']);
    }
    if (target === 'zh-hant') {
      if (voicePrimary !== 'zh' && voicePrimary !== 'cmn' && voicePrimary !== 'yue') {
        return false;
      }
      return voicePrimary === 'yue' || VoiceCatalogClient.hasAnyPart(voiceParts, ['hant', 'tw', 'hk', 'mo']);
    }
    if (target === 'pt-br') {
      return voice === 'pt' || voice === 'pt-br' || voice.startsWith('pt-br-');
    }
    if (target === 'pt-pt') {
      return voice === 'pt' || voice === 'pt-pt' || voice.startsWith('pt-pt-');
    }
    if (target === 'no') {
      return voicePrimary === 'no' || voicePrimary === 'nb' || voicePrimary === 'nn';
    }
    if (target === 'fil') {
      return voicePrimary === 'fil' || voicePrimary === 'tl';
    }
    if (target === 'he') {
      return voicePrimary === 'he' || voicePrimary === 'iw';
    }
    if (target === 'id') {
      return voicePrimary === 'id' || voicePrimary === 'in';
    }
    if (target === 'jv') {
      return voicePrimary === 'jv' || voicePrimary === 'jw';
    }
    const dashIdx = target.indexOf('-');
    const targetPrimary = dashIdx >= 0 ? target.substring(0, dashIdx) : target;
    return voicePrimary === targetPrimary;
  }

  private static hasAnyPart(parts: Array<string>, wanted: Array<string>): boolean {
    for (let i = 0; i < parts.length; i++) {
      for (let j = 0; j < wanted.length; j++) {
        if (parts[i] === wanted[j]) {
          return true;
        }
      }
    }
    return false;
  }

  private static firstNonBlank(a?: string, b?: string): string {
    if (a !== undefined && String(a).trim().length > 0) {
      return String(a).trim();
    }
    if (b !== undefined && String(b).trim().length > 0) {
      return String(b).trim();
    }
    return '';
  }

  private static extractErrorMessage(body: string): string {
    if (body.trim().length === 0) {
      return '';
    }
    try {
      const root = JSON.parse(body) as RawErrorEnvelope;
      if (root.error === undefined) {
        return '';
      }
      const status = root.error.status !== undefined ? root.error.status.trim() : '';
      const msg = root.error.message !== undefined ? root.error.message.trim() : '';
      if (status.length > 0 && msg.length > 0) {
        return `${status}: ${msg}`;
      }
      return status.length > 0 ? status : msg;
    } catch (_err) {
      return '';
    }
  }

  private static readFreshCache(cachePath: string, scopeKey: string): Array<PrebuiltVoice> | null {
    try {
      if (!fileIo.accessSync(cachePath)) {
        return null;
      }
      const stat = fileIo.statSync(cachePath);
      if (stat.size <= 0 || stat.size > 12 * 1024 * 1024) {
        return null;
      }
      const file = fileIo.openSync(cachePath, fileIo.OpenMode.READ_ONLY);
      let rawText = '';
      try {
        const buf = new ArrayBuffer(stat.size);
        const readLen = fileIo.readSync(file.fd, buf);
        const decoder = util.TextDecoder.create('utf-8');
        rawText = decoder.decodeToString(new Uint8Array(buf, 0, readLen));
      } finally {
        fileIo.closeSync(file.fd);
      }
      const parsed = JSON.parse(rawText) as VoicesDiskCache;
      const age = Date.now() - parsed.fetchedAtMs;
      if (parsed.scopeKey !== scopeKey || age < 0 || age > VoiceCatalogClient.CACHE_TTL_MS) {
        return null;
      }
      if (!Array.isArray(parsed.voices) || parsed.voices.length === 0) {
        return null;
      }
      const out: Array<PrebuiltVoice> = [];
      for (let i = 0; i < parsed.voices.length; i++) {
        const item = parsed.voices[i];
        if (item.id.length === 0 || UserSettings.isUnsupportedCustomVoiceId(item.id)) {
          continue;
        }
        out.push(new PrebuiltVoice(
          item.id,
          item.displayName,
          item.languageCode,
          item.regionCode,
          item.accent,
          item.gender,
          item.pitch,
          item.persona,
          item.context,
          item.description,
          item.featured
        ));
      }
      return out.length > 0 ? out : null;
    } catch (_err) {
      return null;
    }
  }

  private static writeCache(cachePath: string, scopeKey: string, voices: Array<PrebuiltVoice>): void {
    try {
      const items: Array<CachedVoiceItem> = [];
      for (let i = 0; i < voices.length; i++) {
        const v = voices[i];
        items.push({
          id: v.id,
          displayName: v.displayName,
          languageCode: v.languageCode,
          regionCode: v.regionCode,
          accent: v.accent,
          gender: v.gender,
          pitch: v.pitch,
          persona: v.persona,
          context: v.context,
          description: v.description,
          featured: v.featured
        });
      }
      const payload: VoicesDiskCache = {
        scopeKey: scopeKey,
        fetchedAtMs: Date.now(),
        voices: items
      };
      const encoder = util.TextEncoder.create('utf-8');
      const bytes = encoder.encodeInto(JSON.stringify(payload));
      const tmpPath = `${cachePath}.tmp`;
      const file = fileIo.openSync(
        tmpPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      try {
        fileIo.writeSync(file.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
      } finally {
        fileIo.closeSync(file.fd);
      }
      try {
        fileIo.renameSync(tmpPath, cachePath);
      } catch (_renameErr) {
        const direct = fileIo.openSync(
          cachePath,
          fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
        );
        try {
          fileIo.writeSync(direct.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
        } finally {
          fileIo.closeSync(direct.fd);
        }
        try {
          fileIo.unlinkSync(tmpPath);
        } catch (_uErr) {
        }
      }
    } catch (_err) {
    }
  }
}
