import { LanguageCodes } from './LanguageCodes';

/**
 * Session-scoped switch: when input is already the target language, collapse
 * bilingual display to one line and mute echoed translation audio.
 */
export class SameLanguageCaptionMode {
  private _enabled: boolean = false;
  private matchStreak: number = 0;
  private mismatchStreak: number = 0;

  get enabled(): boolean {
    return this._enabled;
  }

  shouldPlayTranslatedAudio(userEnabled: boolean): boolean {
    return userEnabled && !this._enabled;
  }

  reset(): void {
    this._enabled = false;
    this.matchStreak = 0;
    this.mismatchStreak = 0;
  }

  onDetectedInputLanguage(detected: string | null | undefined, target: string): boolean | null {
    if (detected === null || detected === undefined || detected.trim().length === 0) {
      return null;
    }
    if (LanguageCodes.matchesTarget(detected, target)) {
      this.matchStreak++;
      this.mismatchStreak = 0;
      if (!this._enabled) {
        this._enabled = true;
        return true;
      }
      return null;
    } else {
      this.mismatchStreak++;
      this.matchStreak = 0;
      if (this._enabled && this.mismatchStreak >= 2) {
        this._enabled = false;
        return false;
      }
      return null;
    }
  }

  onInputTextFallback(text: string, target: string, outputEmpty: boolean): boolean | null {
    if (this._enabled || !outputEmpty) {
      return null;
    }
    if (!LanguageCodes.textLooksLikeTarget(text, target)) {
      return null;
    }
    this._enabled = true;
    this.matchStreak = 1;
    this.mismatchStreak = 0;
    return true;
  }
}
