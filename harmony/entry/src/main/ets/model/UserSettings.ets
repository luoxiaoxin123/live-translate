import { AudioSourceMode } from './AudioSourceMode';

export class UserSettingsDefaults {
  static readonly ENDPOINT: string =
    'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent';
  static readonly MODEL_ID: string = 'gemini-3.5-live-translate-preview';
  static readonly TARGET_LANGUAGE: string = 'zh-Hans';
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
}
