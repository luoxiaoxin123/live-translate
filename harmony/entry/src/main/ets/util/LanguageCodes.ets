export class ParsedLanguageCode {
  readonly language: string;
  readonly script: string | null;
  readonly region: string | null;

  constructor(language: string, script: string | null, region: string | null) {
    this.language = language;
    this.script = script;
    this.region = region;
  }
}

export class LanguageCodes {
  private static readonly LANG_ALIASES: Map<string, string> = new Map<string, string>([
    ['nb', 'no'],
    ['nn', 'no'],
    ['iw', 'he'],
    ['in', 'id'],
    ['jw', 'jv'],
    ['tl', 'fil'],
    ['cmn', 'zh'],
    ['yue', 'zh'],
    ['wuu', 'zh']
  ]);

  static matchesTarget(detected: string | null | undefined, target: string): boolean {
    const d = LanguageCodes.parse(detected);
    const t = LanguageCodes.parse(target);
    if (d === null || t === null) {
      return false;
    }
    if (d.language !== t.language) {
      return false;
    }
    const ds = LanguageCodes.effectiveScript(d);
    const ts = LanguageCodes.effectiveScript(t);
    if (ds !== null && ts !== null && ds !== ts) {
      return false;
    }
    if (d.region !== null && t.region !== null && d.region !== t.region) {
      return false;
    }
    return true;
  }

  static textLooksLikeTarget(text: string, target: string): boolean {
    const t = LanguageCodes.parse(target);
    if (t === null) {
      return false;
    }
    const sample = text.trim();
    if (sample.length < 8) {
      return false;
    }
    let han = 0;
    let hangul = 0;
    let kana = 0;
    let latin = 0;
    let letters = 0;

    for (let i = 0; i < sample.length; i++) {
      const code = sample.charCodeAt(i);
      if (LanguageCodes.isLetterCode(code)) {
        letters++;
      }
      if ((code >= 0x4E00 && code <= 0x9FFF) || (code >= 0x3400 && code <= 0x4DBF)) {
        han++;
      } else if ((code >= 0x3040 && code <= 0x30FF) || (code >= 0x31F0 && code <= 0x31FF)) {
        kana++;
      } else if (code >= 0xAC00 && code <= 0xD7AF) {
        hangul++;
      } else if ((code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A)) {
        latin++;
      }
    }
    if (letters === 0) {
      return false;
    }
    if (t.language === 'zh') {
      return han >= 6 && han * 2 >= letters && kana === 0 && hangul === 0;
    }
    if (t.language === 'ja') {
      return kana >= 2 && hangul === 0;
    }
    if (t.language === 'ko') {
      return hangul >= 6;
    }
    if (t.language === 'en') {
      return latin >= 8 && han === 0 && hangul === 0 && kana === 0;
    }
    return false;
  }

  static parse(code: string | null | undefined): ParsedLanguageCode | null {
    if (code === null || code === undefined) {
      return null;
    }
    const trimmed = code.trim();
    if (trimmed.length === 0) {
      return null;
    }
    const rawParts = trimmed.replace(/_/g, '-').split('-');
    const parts: Array<string> = [];
    for (let i = 0; i < rawParts.length; i++) {
      if (rawParts[i].length > 0) {
        parts.push(rawParts[i]);
      }
    }
    if (parts.length === 0) {
      return null;
    }
    const firstLower = parts[0].toLowerCase();
    const alias = LanguageCodes.LANG_ALIASES.get(firstLower);
    const lang = alias !== undefined ? alias : firstLower;
    let script: string | null = null;
    let region: string | null = null;

    for (let i = 1; i < parts.length; i++) {
      const p = parts[i];
      if (p.length === 4 && LanguageCodes.isAllAsciiLetters(p)) {
        const lower = p.toLowerCase();
        script = lower.charAt(0).toUpperCase() + lower.substring(1);
      } else if (p.length === 2 && LanguageCodes.isAllAsciiLetters(p)) {
        region = p.toUpperCase();
      } else if (p.length === 3 && LanguageCodes.isAllAsciiDigits(p)) {
        region = p;
      }
    }
    return new ParsedLanguageCode(lang, script, region);
  }

  private static effectiveScript(p: ParsedLanguageCode): string | null {
    if (p.script !== null) {
      return p.script.toLowerCase();
    }
    if (p.language === 'zh') {
      if (p.region === 'TW' || p.region === 'HK' || p.region === 'MO') {
        return 'hant';
      }
      if (p.region === 'CN' || p.region === 'SG') {
        return 'hans';
      }
    }
    return null;
  }

  private static isAllAsciiLetters(s: string): boolean {
    for (let i = 0; i < s.length; i++) {
      const c = s.charCodeAt(i);
      const isUpper = c >= 0x41 && c <= 0x5A;
      const isLower = c >= 0x61 && c <= 0x7A;
      if (!isUpper && !isLower) {
        return false;
      }
    }
    return s.length > 0;
  }

  private static isAllAsciiDigits(s: string): boolean {
    for (let i = 0; i < s.length; i++) {
      const c = s.charCodeAt(i);
      if (c < 0x30 || c > 0x39) {
        return false;
      }
    }
    return s.length > 0;
  }

  private static isLetterCode(code: number): boolean {
    if ((code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A)) {
      return true;
    }
    if ((code >= 0x4E00 && code <= 0x9FFF) || (code >= 0x3400 && code <= 0x4DBF)) {
      return true;
    }
    if ((code >= 0x3040 && code <= 0x30FF) || (code >= 0x31F0 && code <= 0x31FF)) {
      return true;
    }
    if (code >= 0xAC00 && code <= 0xD7AF) {
      return true;
    }
    if (code >= 0x00C0 && code <= 0x024F) {
      return true;
    }
    if (code >= 0x0400 && code <= 0x04FF) {
      return true;
    }
    if (code >= 0x0600 && code <= 0x06FF) {
      return true;
    }
    return false;
  }
}
