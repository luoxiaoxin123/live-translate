import { UserSettingsDefaults } from '../model/UserSettings';

export class OverlayStorageKeys {
  static readonly INPUT_TEXT: string = 'lt_overlay_input_text';
  static readonly OUTPUT_TEXT: string = 'lt_overlay_output_text';
  static readonly BILINGUAL: string = 'lt_overlay_bilingual';
  static readonly FONT_SIZE_FP: string = 'lt_overlay_font_size_fp';
  static readonly BG_ALPHA: string = 'lt_overlay_bg_alpha';
  static readonly IMMERSIVE_GLASS: string = 'lt_overlay_immersive_glass';
  static readonly LOCKED: string = 'lt_overlay_locked';
  static readonly CONTROLS_VISIBLE: string = 'lt_overlay_controls_visible';
  static readonly UNLOCK_DIMMED: string = 'lt_overlay_unlock_dimmed';
  static readonly UNLOCK_BACKDROP_ALPHA: string = 'lt_overlay_unlock_backdrop_alpha';
}

export function initOverlaySharedStorage(): void {
  AppStorage.setOrCreate<string>(OverlayStorageKeys.INPUT_TEXT, '');
  AppStorage.setOrCreate<string>(OverlayStorageKeys.OUTPUT_TEXT, '');
  AppStorage.setOrCreate<boolean>(OverlayStorageKeys.BILINGUAL, UserSettingsDefaults.BILINGUAL);
  AppStorage.setOrCreate<number>(OverlayStorageKeys.FONT_SIZE_FP, UserSettingsDefaults.FONT_SIZE_FP);
  AppStorage.setOrCreate<number>(OverlayStorageKeys.BG_ALPHA, UserSettingsDefaults.BACKGROUND_ALPHA);
  AppStorage.setOrCreate<boolean>(OverlayStorageKeys.IMMERSIVE_GLASS, UserSettingsDefaults.IMMERSIVE_OVERLAY);
  AppStorage.setOrCreate<boolean>(OverlayStorageKeys.LOCKED, false);
  AppStorage.setOrCreate<boolean>(OverlayStorageKeys.CONTROLS_VISIBLE, true);
  AppStorage.setOrCreate<boolean>(OverlayStorageKeys.UNLOCK_DIMMED, false);
  AppStorage.setOrCreate<number>(OverlayStorageKeys.UNLOCK_BACKDROP_ALPHA, 0);
}
