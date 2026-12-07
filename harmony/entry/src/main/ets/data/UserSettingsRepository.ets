import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AudioSourceMode, audioSourceFromStorage } from '../model/AudioSourceMode';
import { PromptPreset } from '../model/PromptPreset';
import { UserSettings, UserSettingsDefaults } from '../model/UserSettings';
import { SupportedLanguages } from '../model/SupportedLanguages';

const DOMAIN: number = 0x0001;
const TAG: string = 'UserSettingsRepo';
const STORE_NAME: string = 'live_translate_user_settings';

export type SettingsListener = (settings: UserSettings) => void;

export class UserSettingsRepository {
  private static instance: UserSettingsRepository | null = null;
  private prefs: preferences.Preferences | null = null;
  private current: UserSettings = new UserSettings();
  private listeners: Array<SettingsListener> = [];

  static getInstance(): UserSettingsRepository {
    if (UserSettingsRepository.instance === null) {
      UserSettingsRepository.instance = new UserSettingsRepository();
    }
    return UserSettingsRepository.instance;
  }

  async init(context: common.Context): Promise<void> {
    if (this.prefs !== null) {
      return;
    }
    try {
      this.prefs = await preferences.getPreferences(context, STORE_NAME);
      const needsMigration = !Boolean(this.prefs.getSync('modelMigratedToG4', false));
      this.current = this.readFromPrefs();
      if (needsMigration) {
        this.prefs.putSync('modelId', this.current.modelId);
        this.prefs.putSync('modelMigratedToG4', true);
        await this.prefs.flush();
      }
      this.notifyListeners();
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'init preferences failed: %{public}s', String(err));
    }
  }

  getSettings(): UserSettings {
    return this.current.clone();
  }

  subscribe(listener: SettingsListener): () => void {
    this.listeners.push(listener);
    listener(this.current.clone());
    return (): void => {
      const idx = this.listeners.indexOf(listener);
      if (idx >= 0) {
        this.listeners.splice(idx, 1);
      }
    };
  }

  async update(mutator: (draft: UserSettings) => void): Promise<UserSettings> {
    const next = this.current.clone();
    mutator(next);
    next.endpoint = next.endpoint.trim().length > 0 ? next.endpoint.trim() : UserSettingsDefaults.ENDPOINT;
    next.modelId = next.modelId.trim().length > 0 ? next.modelId.trim() : UserSettingsDefaults.MODEL_ID;
    next.targetLanguageCode = SupportedLanguages.canonicalOrDefault(next.targetLanguageCode);
    next.systemInstruction = UserSettings.normalizeSystemInstruction(next.systemInstruction);
    if (next.promptPresets.length > PromptPreset.MAX_PRESETS) {
      next.promptPresets = next.promptPresets.slice(0, PromptPreset.MAX_PRESETS);
    }
    const cleanVoice = next.voiceName.trim();
    next.voiceName = UserSettings.isUnsupportedCustomVoiceId(cleanVoice) ? '' : cleanVoice;
    next.fontSizeFp = Math.max(12, Math.min(32, Math.round(next.fontSizeFp)));
    next.backgroundAlpha = Math.max(0, Math.min(1.0, next.backgroundAlpha));
    next.translatedVolume = Math.max(0, Math.min(2.0, next.translatedVolume));
    this.current = next;
    await this.writeToPrefs(next);
    this.notifyListeners();
    return next.clone();
  }

  async resetSubtitleAppearance(): Promise<UserSettings> {
    return this.update((draft: UserSettings) => {
      draft.fontSizeFp = UserSettingsDefaults.FONT_SIZE_FP;
      draft.backgroundAlpha = UserSettingsDefaults.BACKGROUND_ALPHA;
      draft.immersiveOverlay = UserSettingsDefaults.IMMERSIVE_OVERLAY;
      draft.bilingual = UserSettingsDefaults.BILINGUAL;
      draft.overlayX = UserSettingsDefaults.OVERLAY_X;
      draft.overlayY = UserSettingsDefaults.OVERLAY_Y;
      draft.overlayWidthVp = UserSettingsDefaults.OVERLAY_WIDTH_VP;
      draft.overlayHeightVp = UserSettingsDefaults.OVERLAY_HEIGHT_VP;
    });
  }

  private readFromPrefs(): UserSettings {
    const s = new UserSettings();
    const p = this.prefs;
    if (p === null) {
      return s;
    }
    try {
      const migratedToG4 = Boolean(p.getSync('modelMigratedToG4', false));
      s.endpoint = String(p.getSync('endpoint', UserSettingsDefaults.ENDPOINT));
      s.modelId = UserSettings.resolveModelId(
        String(p.getSync('modelId', UserSettingsDefaults.MODEL_ID)),
        migratedToG4
      );
      s.targetLanguageCode = SupportedLanguages.canonicalOrDefault(
        String(p.getSync('targetLanguageCode', UserSettingsDefaults.TARGET_LANGUAGE))
      );
      s.systemInstruction = UserSettings.normalizeSystemInstruction(
        String(p.getSync('systemInstruction', UserSettingsDefaults.SYSTEM_INSTRUCTION))
      );
      s.promptPresets = PromptPreset.decodeList(String(p.getSync('promptPresets', '')));
      const storedVoice = String(p.getSync('voiceName', UserSettingsDefaults.VOICE_NAME)).trim();
      s.voiceName = UserSettings.isUnsupportedCustomVoiceId(storedVoice) ? '' : storedVoice;
      s.fontSizeFp = Number(p.getSync('fontSizeFp', UserSettingsDefaults.FONT_SIZE_FP));
      s.backgroundAlpha = Math.max(
        0,
        Math.min(1.0, Number(p.getSync('backgroundAlpha', UserSettingsDefaults.BACKGROUND_ALPHA)))
      );
      s.immersiveOverlay = Boolean(p.getSync('immersiveOverlay', UserSettingsDefaults.IMMERSIVE_OVERLAY));
      s.bilingual = Boolean(p.getSync('bilingual', UserSettingsDefaults.BILINGUAL));
      s.playTranslatedAudio = Boolean(p.getSync('playTranslatedAudio', UserSettingsDefaults.PLAY_TRANSLATED_AUDIO));
      s.translatedVolume = Number(p.getSync('translatedVolume', UserSettingsDefaults.TRANSLATED_VOLUME));
      s.overlayX = Number(p.getSync('overlayX', UserSettingsDefaults.OVERLAY_X));
      s.overlayY = Number(p.getSync('overlayY', UserSettingsDefaults.OVERLAY_Y));
      s.overlayWidthVp = Number(p.getSync('overlayWidthVp', UserSettingsDefaults.OVERLAY_WIDTH_VP));
      s.overlayHeightVp = Number(p.getSync('overlayHeightVp', UserSettingsDefaults.OVERLAY_HEIGHT_VP));
      s.audioSourceMode = audioSourceFromStorage(
        String(p.getSync('audioSourceMode', AudioSourceMode.MEDIA))
      );
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'readFromPrefs fallback to defaults: %{public}s', String(err));
    }
    return s;
  }

  private async writeToPrefs(s: UserSettings): Promise<void> {
    const p = this.prefs;
    if (p === null) {
      return;
    }
    try {
      p.putSync('endpoint', s.endpoint);
      p.putSync('modelId', s.modelId);
      p.putSync('modelMigratedToG4', true);
      p.putSync('targetLanguageCode', s.targetLanguageCode);
      p.putSync('systemInstruction', s.systemInstruction);
      p.putSync('promptPresets', PromptPreset.encodeList(s.promptPresets));
      p.putSync('voiceName', s.voiceName);
      p.putSync('fontSizeFp', s.fontSizeFp);
      p.putSync('backgroundAlpha', s.backgroundAlpha);
      p.putSync('immersiveOverlay', s.immersiveOverlay);
      p.putSync('bilingual', s.bilingual);
      p.putSync('playTranslatedAudio', s.playTranslatedAudio);
      p.putSync('translatedVolume', s.translatedVolume);
      p.putSync('overlayX', s.overlayX);
      p.putSync('overlayY', s.overlayY);
      p.putSync('overlayWidthVp', s.overlayWidthVp);
      p.putSync('overlayHeightVp', s.overlayHeightVp);
      p.putSync('audioSourceMode', s.audioSourceMode);
      await p.flush();
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'writeToPrefs failed: %{public}s', String(err));
    }
  }

  private notifyListeners(): void {
    const snapshot = this.current.clone();
    for (let i = 0; i < this.listeners.length; i++) {
      try {
        this.listeners[i](snapshot.clone());
      } catch (_err) {
      }
    }
  }
}
