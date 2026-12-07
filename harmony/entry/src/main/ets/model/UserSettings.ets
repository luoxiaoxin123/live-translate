import { AudioSourceMode } from './AudioSourceMode';
import { PromptPreset } from './PromptPreset';

export class UserSettingsDefaults {
  static readonly ENDPOINT: string =
    'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent';
  static readonly MODEL_ID: string = 'gemini-4-live-translate';
  static readonly LEGACY_PREVIEW_MODEL_ID: string = 'gemini-3.5-live-translate-preview';
  static readonly TARGET_LANGUAGE: string = 'zh-Hans';
  static readonly SYSTEM_INSTRUCTION: string = '';
  static readonly VOICE_NAME: string = '';
  static readonly MAX_SYSTEM_INSTRUCTION_CHARS: number = PromptPreset.MAX_TEXT_CHARS;
  static readonly FONT_SIZE_FP: number = 18;
  static readonly BACKGROUND_ALPHA: number = 0.65;
  static readonly IMMERSIVE_OVERLAY: boolean = true;
  static readonly BILINGUAL: boolean = false;
  static readonly PLAY_TRANSLATED_AUDIO: boolean = false;
  static readonly TRANSLATED_VOLUME: number = 0.8;
  static readonly OVERLAY_X: number = -1;
  static readonly OVERLAY_Y: number = -1;
  static readonly OVERLAY_WIDTH_VP: number = 340;
  static readonly OVERLAY_HEIGHT_VP: number = 126;
  static readonly AUDIO_SOURCE: AudioSourceMode = AudioSourceMode.MEDIA;
}

export class UserSettings {
  endpoint: string = UserSettingsDefaults.ENDPOINT;
  modelId: string = UserSettingsDefaults.MODEL_ID;
  targetLanguageCode: string = UserSettingsDefaults.TARGET_LANGUAGE;
  systemInstruction: string = UserSettingsDefaults.SYSTEM_INSTRUCTION;
  promptPresets: Array<PromptPreset> = [];
  voiceName: string = UserSettingsDefaults.VOICE_NAME;
  fontSizeFp: number = UserSettingsDefaults.FONT_SIZE_FP;
  backgroundAlpha: number = UserSettingsDefaults.BACKGROUND_ALPHA;
  immersiveOverlay: boolean = UserSettingsDefaults.IMMERSIVE_OVERLAY;
  bilingual: boolean = UserSettingsDefaults.BILINGUAL;
  playTranslatedAudio: boolean = UserSettingsDefaults.PLAY_TRANSLATED_AUDIO;
  translatedVolume: number = UserSettingsDefaults.TRANSLATED_VOLUME;
  overlayX: number = UserSettingsDefaults.OVERLAY_X;
  overlayY: number = UserSettingsDefaults.OVERLAY_Y;
  overlayWidthVp: number = UserSettingsDefaults.OVERLAY_WIDTH_VP;
  overlayHeightVp: number = UserSettingsDefaults.OVERLAY_HEIGHT_VP;
  audioSourceMode: AudioSourceMode = UserSettingsDefaults.AUDIO_SOURCE;

  clone(): UserSettings {
    const copy = new UserSettings();
    copy.endpoint = this.endpoint;
    copy.modelId = this.modelId;
    copy.targetLanguageCode = this.targetLanguageCode;
    copy.systemInstruction = this.systemInstruction;
    copy.promptPresets = PromptPreset.cloneList(this.promptPresets);
    copy.voiceName = this.voiceName;
    copy.fontSizeFp = this.fontSizeFp;
    copy.backgroundAlpha = this.backgroundAlpha;
    copy.immersiveOverlay = this.immersiveOverlay;
    copy.bilingual = this.bilingual;
    copy.playTranslatedAudio = this.playTranslatedAudio;
    copy.translatedVolume = this.translatedVolume;
    copy.overlayX = this.overlayX;
    copy.overlayY = this.overlayY;
    copy.overlayWidthVp = this.overlayWidthVp;
    copy.overlayHeightVp = this.overlayHeightVp;
    copy.audioSourceMode = this.audioSourceMode;
    return copy;
  }

  /**
   * Migrates users who still have the legacy preview default saved to
   * UserSettingsDefaults.MODEL_ID once, while preserving custom model IDs and
   * allowing intentional manual rollback afterwards.
   */
  static resolveModelId(stored: string, migratedToG4: boolean): string {
    const trimmed = stored.trim();
    if (trimmed.length === 0) {
      return UserSettingsDefaults.MODEL_ID;
    }
    const bare = trimmed.startsWith('models/') ? trimmed.substring('models/'.length) : trimmed;
    if (!migratedToG4 && bare === UserSettingsDefaults.LEGACY_PREVIEW_MODEL_ID) {
      return UserSettingsDefaults.MODEL_ID;
    }
    return trimmed;
  }

  /**
   * gemini-4-live-translate only supports preset (prebuilt) voices.
   * Custom Voices API IDs (voice_..., voicekey_...) fail setup with 400 INVALID_ARGUMENT.
   */
  static isUnsupportedCustomVoiceId(voiceName: string): boolean {
    const normalized = voiceName.trim().toLowerCase();
    return normalized.startsWith('voice_') || normalized.startsWith('voicekey_');
  }

  static normalizeSystemInstruction(raw: string): string {
    return PromptPreset.normalizeText(raw);
  }
}
