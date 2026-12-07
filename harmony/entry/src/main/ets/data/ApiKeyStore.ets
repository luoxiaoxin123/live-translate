import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'ApiKeyStore';
const PREF_FALLBACK: string = 'live_translate_api_keys_fallback';
const KEY_API_LIST: string = 'api_key_list';
const ASSET_ALIAS: string = 'com.livetranslate.app.gemini_api_keys';

export class ApiKeyStore {
  static readonly MAX_KEYS: number = 10;
  private static instance: ApiKeyStore | null = null;

  private fallbackPrefs: preferences.Preferences | null = null;
  private cachedKeys: Array<string> = [];
  private activeIndex: number = 0;

  static getInstance(): ApiKeyStore {
    if (ApiKeyStore.instance === null) {
      ApiKeyStore.instance = new ApiKeyStore();
    }
    return ApiKeyStore.instance;
  }

  async init(context: common.Context): Promise<void> {
    if (this.fallbackPrefs === null) {
      try {
        this.fallbackPrefs = await preferences.getPreferences(context, PREF_FALLBACK);
      } catch (err) {
        hilog.error(DOMAIN, TAG, 'init fallback prefs failed: %{public}s', String(err));
      }
    }
    this.cachedKeys = this.loadKeys();
    this.clampActiveIndex();
  }

  getApiKeys(): Array<string> {
    const out: Array<string> = [];
    for (let i = 0; i < this.cachedKeys.length; i++) {
      out.push(this.cachedKeys[i]);
    }
    return out;
  }

  setApiKeys(keys: Array<string>): void {
    const cleaned: Array<string> = [];
    for (let i = 0; i < keys.length && cleaned.length < ApiKeyStore.MAX_KEYS; i++) {
      const trimmed = keys[i].trim();
      if (trimmed.length > 0) {
        cleaned.push(trimmed);
      }
    }
    this.cachedKeys = cleaned;
    this.clampActiveIndex();
    this.persistKeys(cleaned);
  }

  hasApiKey(): boolean {
    return this.cachedKeys.length > 0;
  }

  activeKey(): string {
    if (this.cachedKeys.length === 0) {
      return '';
    }
    this.clampActiveIndex();
    return this.cachedKeys[this.activeIndex];
  }

  keysFromActive(): Array<string> {
    if (this.cachedKeys.length === 0) {
      return [];
    }
    this.clampActiveIndex();
    const out: Array<string> = [];
    for (let i = 0; i < this.cachedKeys.length; i++) {
      const idx = (this.activeIndex + i) % this.cachedKeys.length;
      out.push(this.cachedKeys[idx]);
    }
    return out;
  }

  failoverFrom(failed: string): string | null {
    if (this.cachedKeys.length < 2) {
      return null;
    }
    const failedIdx = this.cachedKeys.indexOf(failed);
    let nextIdx: number;
    if (failedIdx >= 0) {
      nextIdx = (failedIdx + 1) % this.cachedKeys.length;
    } else {
      this.clampActiveIndex();
      nextIdx = this.activeIndex;
    }
    this.activeIndex = nextIdx;
    return this.cachedKeys[nextIdx];
  }

  private clampActiveIndex(): void {
    if (this.cachedKeys.length === 0) {
      this.activeIndex = 0;
      return;
    }
    if (this.activeIndex < 0) {
      this.activeIndex = 0;
    } else if (this.activeIndex >= this.cachedKeys.length) {
      this.activeIndex = this.cachedKeys.length - 1;
    }
  }

  private loadKeys(): Array<string> {
    const fromAsset = this.readFromAsset();
    if (fromAsset !== null) {
      return fromAsset;
    }
    return this.readFromFallback();
  }

  private persistKeys(keys: Array<string>): void {
    const serialized = JSON.stringify(keys);
    const savedInAsset = this.writeToAsset(serialized);
    if (savedInAsset) {
      this.clearFallback();
    } else {
      this.writeToFallback(serialized);
    }
  }

  private readFromAsset(): Array<string> | null {
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, this.stringToBytes(ASSET_ALIAS));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const results: Array<asset.AssetMap> = asset.querySync(query);
      if (results.length === 0) {
        return null;
      }
      const secretVal = results[0].get(asset.Tag.SECRET);
      if (secretVal === undefined || !(secretVal instanceof Uint8Array)) {
        return null;
      }
      const raw = this.bytesToString(secretVal);
      return this.parseKeyList(raw);
    } catch (_err) {
      return null;
    }
  }

  private writeToAsset(serialized: string): boolean {
    try {
      const secretBytes = this.stringToBytes(serialized);
      // AssetStoreKit enforces a 1024-byte limit on SECRET.
      if (secretBytes.byteLength === 0 || secretBytes.byteLength > 1000) {
        this.removeFromAsset();
        return false;
      }
      this.removeFromAsset();
      const attrs: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      attrs.set(asset.Tag.ALIAS, this.stringToBytes(ASSET_ALIAS));
      attrs.set(asset.Tag.SECRET, secretBytes);
      attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      asset.addSync(attrs);
      return true;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'AssetStore unavailable, using private preferences: %{public}s', String(err));
      return false;
    }
  }

  private removeFromAsset(): void {
    try {
      const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
      query.set(asset.Tag.ALIAS, this.stringToBytes(ASSET_ALIAS));
      asset.removeSync(query);
    } catch (_err) {
    }
  }

  private readFromFallback(): Array<string> {
    const p = this.fallbackPrefs;
    if (p === null) {
      return [];
    }
    try {
      const raw = String(p.getSync(KEY_API_LIST, ''));
      return this.parseKeyList(raw);
    } catch (_err) {
      return [];
    }
  }

  private writeToFallback(serialized: string): void {
    const p = this.fallbackPrefs;
    if (p === null) {
      return;
    }
    try {
      p.putSync(KEY_API_LIST, serialized);
      p.flush();
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'write fallback prefs failed: %{public}s', String(err));
    }
  }

  private clearFallback(): void {
    const p = this.fallbackPrefs;
    if (p === null) {
      return;
    }
    try {
      p.deleteSync(KEY_API_LIST);
      p.flush();
    } catch (_err) {
    }
  }

  private parseKeyList(raw: string): Array<string> {
    if (raw.trim().length === 0) {
      return [];
    }
    try {
      const parsed = JSON.parse(raw) as Array<string>;
      if (!Array.isArray(parsed)) {
        return [];
      }
      const cleaned: Array<string> = [];
      for (let i = 0; i < parsed.length && cleaned.length < ApiKeyStore.MAX_KEYS; i++) {
        const item = String(parsed[i]).trim();
        if (item.length > 0) {
          cleaned.push(item);
        }
      }
      return cleaned;
    } catch (_err) {
      return [];
    }
  }

  private stringToBytes(value: string): Uint8Array {
    const encoder = util.TextEncoder.create('utf-8');
    return encoder.encodeInto(value);
  }

  private bytesToString(bytes: Uint8Array): string {
    const decoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  }
}
