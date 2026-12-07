interface RawPromptPresetPayload {
  id?: string;
  name?: string;
  text?: string;
}

interface SerializedPromptPreset {
  id: string;
  name: string;
  text: string;
}

/**
 * Reusable translation prompt / glossary preset for quick one-tap switching
 * between scenarios (e.g. tech talk, meeting, gaming).
 */
export class PromptPreset {
  static readonly MAX_PRESETS: number = 20;
  static readonly MAX_NAME_CHARS: number = 40;
  static readonly MAX_TEXT_CHARS: number = 2000;

  readonly id: string;
  readonly name: string;
  readonly text: string;

  constructor(id: string, name: string, text: string) {
    this.id = id;
    this.name = name;
    this.text = text;
  }

  clone(): PromptPreset {
    return new PromptPreset(this.id, this.name, this.text);
  }

  static normalizeText(raw: string): string {
    const trimmed = raw.trim();
    if (trimmed.length <= PromptPreset.MAX_TEXT_CHARS) {
      return trimmed;
    }
    return trimmed.substring(0, PromptPreset.MAX_TEXT_CHARS);
  }

  static normalizeName(raw: string): string {
    const collapsed = raw.trim().replace(/\s+/g, ' ');
    if (collapsed.length <= PromptPreset.MAX_NAME_CHARS) {
      return collapsed;
    }
    return collapsed.substring(0, PromptPreset.MAX_NAME_CHARS);
  }

  static generateId(): string {
    const rand = Math.floor(Math.random() * 0xFFFFFF).toString(16);
    return `preset_${Date.now().toString(36)}_${rand}`;
  }

  static cloneList(presets: Array<PromptPreset>): Array<PromptPreset> {
    const out: Array<PromptPreset> = [];
    for (let i = 0; i < presets.length; i++) {
      out.push(presets[i].clone());
    }
    return out;
  }

  static encodeList(presets: Array<PromptPreset>): string {
    const out: Array<SerializedPromptPreset> = [];
    const limit = Math.min(presets.length, PromptPreset.MAX_PRESETS);
    for (let i = 0; i < limit; i++) {
      const p = presets[i];
      out.push({ id: p.id, name: p.name, text: p.text });
    }
    return JSON.stringify(out);
  }

  static decodeList(raw: string): Array<PromptPreset> {
    if (raw.trim().length === 0) {
      return [];
    }
    try {
      const parsed = JSON.parse(raw) as Array<RawPromptPresetPayload>;
      if (!Array.isArray(parsed)) {
        return [];
      }
      const seenIds: Set<string> = new Set<string>();
      const out: Array<PromptPreset> = [];
      for (let i = 0; i < parsed.length && out.length < PromptPreset.MAX_PRESETS; i++) {
        const item = parsed[i];
        if (item === null || item === undefined) {
          continue;
        }
        const id = item.id !== undefined ? String(item.id).trim() : '';
        const name = item.name !== undefined ? PromptPreset.normalizeName(String(item.name)) : '';
        const text = item.text !== undefined ? PromptPreset.normalizeText(String(item.text)) : '';
        if (id.length > 0 && name.length > 0 && text.length > 0 && !seenIds.has(id)) {
          seenIds.add(id);
          out.push(new PromptPreset(id, name, text));
        }
      }
      return out;
    } catch (_err) {
      return [];
    }
  }

  static findMatching(presets: Array<PromptPreset>, currentInstruction: string): PromptPreset | null {
    const normalized = PromptPreset.normalizeText(currentInstruction);
    if (normalized.length === 0) {
      return null;
    }
    for (let i = 0; i < presets.length; i++) {
      if (PromptPreset.normalizeText(presets[i].text) === normalized) {
        return presets[i];
      }
    }
    return null;
  }

  static hasName(presets: Array<PromptPreset>, name: string): boolean {
    const norm = PromptPreset.normalizeName(name);
    if (norm.length === 0) {
      return false;
    }
    const lower = norm.toLowerCase();
    for (let i = 0; i < presets.length; i++) {
      if (presets[i].name.toLowerCase() === lower) {
        return true;
      }
    }
    return false;
  }

  /**
   * Saves or overwrites a preset (matched case-insensitively by name).
   * Returns null when name/text is blank or adding a new preset exceeds MAX_PRESETS.
   */
  static upsert(
    presets: Array<PromptPreset>,
    name: string,
    text: string
  ): Array<PromptPreset> | null {
    const normName = PromptPreset.normalizeName(name);
    const normText = PromptPreset.normalizeText(text);
    if (normName.length === 0 || normText.length === 0) {
      return null;
    }
    const lower = normName.toLowerCase();
    const out = PromptPreset.cloneList(presets);
    for (let i = 0; i < out.length; i++) {
      if (out[i].name.toLowerCase() === lower) {
        out[i] = new PromptPreset(out[i].id, normName, normText);
        return out;
      }
    }
    if (out.length >= PromptPreset.MAX_PRESETS) {
      return null;
    }
    out.push(new PromptPreset(PromptPreset.generateId(), normName, normText));
    return out;
  }

  static remove(presets: Array<PromptPreset>, id: string): Array<PromptPreset> {
    const out: Array<PromptPreset> = [];
    for (let i = 0; i < presets.length; i++) {
      if (presets[i].id !== id) {
        out.push(presets[i].clone());
      }
    }
    return out;
  }
}
