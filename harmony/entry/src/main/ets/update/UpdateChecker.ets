import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'UpdateChecker';

export class AvailableUpdate {
  readonly version: string;
  readonly url: string;

  constructor(version: string, url: string) {
    this.version = version;
    this.url = url;
  }
}

interface GithubReleasePayload {
  tag_name?: string;
  html_url?: string;
}

export class UpdateChecker {
  static readonly RELEASES_PAGE: string = 'https://github.com/luoxiaoxin123/live-translate/releases/latest';
  private static readonly LATEST_RELEASE_API: string =
    'https://api.github.com/repos/luoxiaoxin123/live-translate/releases/latest';

  static async check(currentVersion: string): Promise<AvailableUpdate | null> {
    const client = http.createHttp();
    try {
      const response = await client.request(UpdateChecker.LATEST_RELEASE_API, {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: 10000,
        expectDataType: http.HttpDataType.STRING,
        header: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'LiveTranslate-HarmonyOS'
        }
      });
      if (response.responseCode < 200 || response.responseCode >= 300) {
        return null;
      }
      const raw = typeof response.result === 'string' ? response.result : '';
      if (raw.length === 0) {
        return null;
      }
      const parsed = JSON.parse(raw) as GithubReleasePayload;
      const tagName = parsed.tag_name ?? '';
      if (tagName.length === 0 || !UpdateChecker.isNewer(tagName, currentVersion)) {
        return null;
      }
      const cleanVersion = tagName.replace(/^[vV]+/, '');
      const htmlUrl = parsed.html_url !== undefined && parsed.html_url.trim().length > 0
        ? parsed.html_url
        : UpdateChecker.RELEASES_PAGE;
      return new AvailableUpdate(cleanVersion, htmlUrl);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'update check failed: %{public}s', String(err));
      return null;
    } finally {
      client.destroy();
    }
  }

  static isNewer(latest: string, current: string): boolean {
    const a = UpdateChecker.numericParts(latest);
    const b = UpdateChecker.numericParts(current);
    if (a === null || b === null) {
      return false;
    }
    const maxLen = Math.max(a.length, b.length);
    for (let i = 0; i < maxLen; i++) {
      const av = i < a.length ? a[i] : 0;
      const bv = i < b.length ? b[i] : 0;
      if (av !== bv) {
        return av > bv;
      }
    }
    return false;
  }

  private static numericParts(version: string): Array<number> | null {
    const trimmed = version.trim().replace(/^[vV]+/, '');
    let coreEnd = 0;
    while (coreEnd < trimmed.length) {
      const ch = trimmed.charAt(coreEnd);
      if ((ch >= '0' && ch <= '9') || ch === '.') {
        coreEnd++;
      } else {
        break;
      }
    }
    const core = trimmed.substring(0, coreEnd);
    if (core.length === 0) {
      return null;
    }
    const segments = core.split('.');
    const parts: Array<number> = [];
    for (let i = 0; i < segments.length; i++) {
      if (segments[i].length === 0) {
        continue;
      }
      const num = Number.parseInt(segments[i], 10);
      if (Number.isNaN(num)) {
        return null;
      }
      parts.push(num);
    }
    return parts.length > 0 ? parts : null;
  }
}
