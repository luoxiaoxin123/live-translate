import { common, Want } from '@kit.AbilityKit';
import { LengthMetrics, SubHeader } from '@kit.ArkUI';
import {
  HdsNavigation,
  HdsNavigationTitleMode,
  ScrollEffectType,
  hdsMaterial
} from '@kit.UIDesignKit';
import { ApiKeyStore } from '../data/ApiKeyStore';
import { SupportedLanguages } from '../model/SupportedLanguages';
import { UserSettings, UserSettingsDefaults } from '../model/UserSettings';
import { LiveTranslateClient, SessionConfig } from '../live/LiveTranslateClient';
import {
  PrebuiltVoice,
  VoiceCatalogClient,
  VoiceGenderFilter,
  VoiceScopeFilter
} from '../live/VoiceCatalogClient';
import {
  VoicePreviewPlayer,
  VoicePreviewState,
  VoicePreviewStatus
} from '../live/VoicePreviewPlayer';
import { AppStrings } from '../util/AppStrings';

class KeyDraftItem {
  id: number;
  value: string;

  constructor(id: number, value: string) {
    this.id = id;
    this.value = value;
  }
}

class VoiceListDataSource implements IDataSource {
  private items: Array<PrebuiltVoice> = [];
  private listeners: Array<DataChangeListener> = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): PrebuiltVoice {
    return this.items[index];
  }

  replaceAll(next: Array<PrebuiltVoice>): void {
    this.items = next;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }
}

@Component
export struct SettingsView {
  @Prop settings: UserSettings = new UserSettings();
  @Prop sessionRunning: boolean = false;
  @Prop @Watch('onStopPreviewTick') stopPreviewTick: number = 0;
  @Prop appVersion: string = '0.1.0';
  @Prop widthBreakpoint: WidthBreakpoint = WidthBreakpoint.WIDTH_SM;
  @Prop bottomClearanceVp: number = 108;

  onUpdateSettings: (mutator: (draft: UserSettings) => void) => void = () => {};
  onResetAppearance: () => void = () => {};

  @State private endpointText: string = UserSettingsDefaults.ENDPOINT;
  @State private modelText: string = UserSettingsDefaults.MODEL_ID;
  @State private keyItems: Array<KeyDraftItem> = [];
  @State private revealKeys: boolean = false;
  @State private testing: boolean = false;
  @State private testResult: string = '';

  @State @Watch('onVoiceSheetVisibilityChanged') private showVoiceSheet: boolean = false;
  @State private catalogVoices: Array<PrebuiltVoice> = VoiceCatalogClient.FEATURED_VOICES;
  @State private catalogFromRemote: boolean = false;
  @State private catalogLoading: boolean = false;
  @State private catalogError: string = '';
  @State private voiceSearchQuery: string = '';
  @State private voiceScope: VoiceScopeFilter = VoiceScopeFilter.ALL;
  @State private voiceGender: VoiceGenderFilter = VoiceGenderFilter.ANY;
  @State private filteredVoiceCount: number = VoiceCatalogClient.FEATURED_VOICES.length;
  @State private previewState: VoicePreviewState = VoicePreviewState.idle();
  @State private previewCacheTick: number = 0;

  private readonly scroller: Scroller = new Scroller();
  private readonly apiKeyStore: ApiKeyStore = ApiKeyStore.getInstance();
  private readonly voiceDataSource: VoiceListDataSource = new VoiceListDataSource();
  private previewPlayer: VoicePreviewPlayer | null = null;
  private nextKeyId: number = 1;

  private horizontalMargin(): number {
    if (this.widthBreakpoint >= WidthBreakpoint.WIDTH_LG) {
      return 32;
    }
    if (this.widthBreakpoint === WidthBreakpoint.WIDTH_MD) {
      return 24;
    }
    return 16;
  }

  private contentMaxWidth(): number {
    if (this.widthBreakpoint >= WidthBreakpoint.WIDTH_LG) {
      return 720;
    }
    return 640;
  }

  aboutToAppear(): void {
    this.endpointText = this.settings.endpoint;
    this.modelText = this.settings.modelId;
    this.loadKeyDrafts();
    this.rebuildFilteredVoices();
  }

  aboutToDisappear(): void {
    if (this.previewPlayer !== null) {
      this.previewPlayer.release();
      this.previewPlayer = null;
    }
  }

  private onStopPreviewTick(): void {
    this.previewPlayer?.stop();
  }

  private onVoiceSheetVisibilityChanged(): void {
    if (!this.showVoiceSheet) {
      this.previewPlayer?.stop();
    }
  }

  private getCacheDir(): string {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      return ctx.cacheDir;
    } catch (_err) {
      return '/data/storage/el2/base/haps/entry/cache';
    }
  }

  private ensurePreviewPlayer(): VoicePreviewPlayer {
    if (this.previewPlayer === null) {
      this.previewPlayer = new VoicePreviewPlayer(
        `${this.getCacheDir()}/voice_previews`,
        (next: VoicePreviewState) => {
          this.previewState = next;
        }
      );
    }
    return this.previewPlayer;
  }

  private effectiveEndpoint(): string {
    const trimmed = this.endpointText.trim();
    return trimmed.length > 0 ? trimmed : this.settings.endpoint;
  }

  private effectiveApiKeys(): Array<string> {
    const saved = this.apiKeyStore.keysFromActive();
    const draft = this.collectCleanedKeys();
    const out: Array<string> = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < saved.length; i++) {
      if (!seen.has(saved[i])) {
        seen.add(saved[i]);
        out.push(saved[i]);
      }
    }
    for (let i = 0; i < draft.length; i++) {
      if (!seen.has(draft[i])) {
        seen.add(draft[i]);
        out.push(draft[i]);
      }
    }
    return out;
  }

  private openVoiceSheet(): void {
    this.previewState = VoicePreviewState.idle();
    this.voiceSearchQuery = '';
    this.rebuildFilteredVoices();
    this.showVoiceSheet = true;
    this.loadVoiceCatalog(false);
  }

  private async loadVoiceCatalog(forceRefresh: boolean): Promise<void> {
    if (this.catalogLoading) {
      return;
    }
    const keys = this.effectiveApiKeys();
    if (keys.length === 0) {
      this.catalogError = AppStrings.get('voice_need_api_key');
      return;
    }
    this.catalogLoading = true;
    this.catalogError = '';
    try {
      const cachePath = `${this.getCacheDir()}/voices_prebuilt_cache.json`;
      const result = await VoiceCatalogClient.loadPrebuiltVoices(
        this.effectiveEndpoint(),
        keys,
        cachePath,
        forceRefresh,
        (failedKey: string) => {
          this.apiKeyStore.failoverFrom(failedKey);
        }
      );
      if (result.ok) {
        this.catalogVoices = result.voices;
        this.catalogFromRemote = result.fromRemote;
        this.catalogError = '';
      } else {
        this.catalogError = result.errorMessage.length > 0
          ? result.errorMessage
          : AppStrings.get('voice_catalog_error_generic');
      }
      this.rebuildFilteredVoices();
    } finally {
      this.catalogLoading = false;
    }
  }

  private rebuildFilteredVoices(): void {
    const filtered = VoiceCatalogClient.filterVoices(
      this.catalogVoices,
      this.voiceSearchQuery,
      this.voiceScope,
      this.voiceGender,
      this.settings.targetLanguageCode
    );
    this.filteredVoiceCount = filtered.length;
    this.voiceDataSource.replaceAll(filtered);
  }

  private toggleVoicePreview(voiceId: string): void {
    const player = this.ensurePreviewPlayer();
    player.togglePreview(
      voiceId,
      this.settings.targetLanguageCode,
      this.effectiveEndpoint(),
      this.effectiveApiKeys(),
      this.settings.translatedVolume,
      AppStrings.get('voice_need_api_key'),
      AppStrings.get('voice_custom_id_unsupported'),
      (failedKey: string) => {
        this.apiKeyStore.failoverFrom(failedKey);
      },
      () => {
        this.previewCacheTick++;
      }
    );
  }

  private isVoicePreviewCached(voiceId: string): boolean {
    if (this.previewCacheTick < 0) {
      return false;
    }
    return this.ensurePreviewPlayer().isCached(voiceId, this.settings.targetLanguageCode);
  }

  private isVoiceLoading(voiceId: string): boolean {
    return this.previewState.status === VoicePreviewStatus.LOADING &&
      this.previewState.voiceId.toLowerCase() === voiceId.trim().toLowerCase();
  }

  private isVoicePlaying(voiceId: string): boolean {
    return this.previewState.status === VoicePreviewStatus.PLAYING &&
      this.previewState.voiceId.toLowerCase() === voiceId.trim().toLowerCase();
  }

  private formatVoiceSubtitle(voice: PrebuiltVoice): string {
    const parts: Array<string> = [];
    if (voice.languageCode.length > 0) {
      parts.push(voice.languageCode);
    }
    if (voice.accent.length > 0) {
      parts.push(voice.accent);
    }
    if (voice.gender === 'female') {
      parts.push(AppStrings.get('voice_gender_female'));
    } else if (voice.gender === 'male') {
      parts.push(AppStrings.get('voice_gender_male'));
    } else if (voice.gender === 'neutral') {
      parts.push(AppStrings.get('voice_gender_neutral'));
    } else if (voice.gender.length > 0) {
      parts.push(voice.gender);
    }
    if (voice.pitch === 'low') {
      parts.push(AppStrings.get('voice_pitch_low'));
    } else if (voice.pitch === 'medium') {
      parts.push(AppStrings.get('voice_pitch_medium'));
    } else if (voice.pitch === 'high') {
      parts.push(AppStrings.get('voice_pitch_high'));
    } else if (voice.pitch.length > 0) {
      parts.push(voice.pitch);
    }
    if (voice.persona.length > 0) {
      parts.push(voice.persona);
    }
    if (voice.context.length > 0) {
      parts.push(voice.context);
    }
    return parts.join(' · ');
  }

  private selectedVoiceTitle(): string {
    const current = this.settings.voiceName.trim();
    if (current.length === 0) {
      return AppStrings.get('voice_default_label');
    }
    const found = VoiceCatalogClient.findById(this.catalogVoices, current);
    return found !== null ? found.displayName : current;
  }

  private selectedVoiceSummary(): string {
    if (!this.settings.playTranslatedAudio) {
      return AppStrings.get('settings_voice_preset_when_off');
    }
    const current = this.settings.voiceName.trim();
    if (current.length === 0) {
      return AppStrings.get('voice_default_summary');
    }
    const found = VoiceCatalogClient.findById(this.catalogVoices, current);
    if (found !== null) {
      const meta = this.formatVoiceSubtitle(found);
      if (meta.length > 0) {
        return meta;
      }
    }
    return AppStrings.get('settings_voice_preset_summary');
  }

  private targetLanguageLabel(): string {
    return AppStrings.get(SupportedLanguages.labelKeyOf(this.settings.targetLanguageCode));
  }

  private shouldShowManualVoiceRow(): boolean {
    const q = this.voiceSearchQuery.trim();
    if (q.length === 0 || q.indexOf(' ') >= 0) {
      return false;
    }
    return VoiceCatalogClient.findById(this.catalogVoices, q) === null;
  }

  private isWideLayout(): boolean {
    return this.widthBreakpoint >= WidthBreakpoint.WIDTH_MD;
  }

  private voiceSheetOptions(): SheetOptions {
    if (this.isWideLayout()) {
      return {
        preferType: SheetType.CENTER,
        width: 520,
        height: 640,
        dragBar: false,
        showClose: true,
        blurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
        title: {
          title: $r('app.string.voice_picker_title')
        }
      };
    }
    return {
      preferType: SheetType.BOTTOM,
      detents: [SheetSize.LARGE, SheetSize.MEDIUM],
      dragBar: true,
      showClose: true,
      blurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
      title: {
        title: $r('app.string.voice_picker_title')
      }
    };
  }

  @Builder
  private buildPreviewButton(voiceId: string) {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      if (this.isVoiceLoading(voiceId)) {
        LoadingProgress()
          .width(16)
          .height(16)
          .color($r('sys.color.brand'))
      } else if (this.isVoicePlaying(voiceId)) {
        SymbolGlyph($r('sys.symbol.stop_circle_fill'))
          .fontSize(18)
          .fontColor([$r('sys.color.brand')])
      } else {
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(14)
          .fontColor([$r('sys.color.brand')])
      }
    }
    .width(34)
    .height(34)
    .backgroundColor($r('app.color.accent_surface'))
    .onClick(() => {
      this.toggleVoicePreview(voiceId);
    })
  }

  @Builder
  private buildScopePill(label: string, scope: VoiceScopeFilter) {
    Text(label)
      .fontSize($r('sys.float.Caption_M'))
      .fontWeight(this.voiceScope === scope ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.voiceScope === scope ? $r('sys.color.font_on_primary') : $r('sys.color.font_primary'))
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(99)
      .backgroundColor(
        this.voiceScope === scope ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary')
      )
      .onClick(() => {
        this.voiceScope = scope;
        this.rebuildFilteredVoices();
      })
  }

  @Builder
  private buildGenderPill(label: ResourceStr, gender: VoiceGenderFilter) {
    Text(label)
      .fontSize($r('sys.float.Caption_M'))
      .fontWeight(this.voiceGender === gender ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.voiceGender === gender ? $r('sys.color.brand') : $r('sys.color.font_secondary'))
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(99)
      .backgroundColor(
        this.voiceGender === gender ? $r('app.color.accent_surface') : $r('sys.color.comp_background_tertiary')
      )
      .onClick(() => {
        this.voiceGender = gender;
        this.rebuildFilteredVoices();
      })
  }

  @Builder
  private buildVoicePickerSheet() {
    Column({ space: 8 }) {
      Column({ space: 8 }) {
        Search({
          value: this.voiceSearchQuery,
          placeholder: $r('app.string.voice_picker_search_hint')
        })
          .width('100%')
          .height(40)
          .onChange((val: string) => {
            this.voiceSearchQuery = val;
            this.rebuildFilteredVoices();
          })

        Scroll() {
          Row({ space: 8 }) {
            this.buildScopePill(AppStrings.get('voice_filter_all'), VoiceScopeFilter.ALL)
            this.buildScopePill(
              AppStrings.format('voice_filter_target_lang', this.targetLanguageLabel()),
              VoiceScopeFilter.TARGET_LANGUAGE
            )
            this.buildScopePill(AppStrings.get('voice_filter_featured'), VoiceScopeFilter.FEATURED)
          }
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        Scroll() {
          Row({ space: 6 }) {
            this.buildGenderPill($r('app.string.voice_gender_any'), VoiceGenderFilter.ANY)
            this.buildGenderPill($r('app.string.voice_gender_female'), VoiceGenderFilter.FEMALE)
            this.buildGenderPill($r('app.string.voice_gender_male'), VoiceGenderFilter.MALE)
            this.buildGenderPill($r('app.string.voice_gender_neutral'), VoiceGenderFilter.NEUTRAL)
          }
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        Row({ space: 8 }) {
          if (this.catalogLoading) {
            LoadingProgress()
              .width(14)
              .height(14)
              .color($r('sys.color.brand'))
            Text($r('app.string.voice_catalog_loading'))
              .fontSize($r('sys.float.Caption_M'))
              .fontColor($r('sys.color.font_secondary'))
              .layoutWeight(1)
          } else {
            Text(
              this.catalogFromRemote
                ? AppStrings.format('voice_catalog_count_online', this.catalogVoices.length)
                : AppStrings.format('voice_catalog_count_offline', this.catalogVoices.length)
            )
              .fontSize($r('sys.float.Caption_M'))
              .fontColor($r('sys.color.font_secondary'))
              .layoutWeight(1)
          }

          Button({ type: ButtonType.Circle, stateEffect: true }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(14)
              .fontColor([$r('sys.color.brand')])
          }
          .width(28)
          .height(28)
          .buttonStyle(ButtonStyleMode.NORMAL)
          .enabled(!this.catalogLoading)
          .onClick(() => {
            this.loadVoiceCatalog(true);
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(AppStrings.format('voice_preview_hint', this.targetLanguageLabel()))
          .width('100%')
          .fontSize($r('sys.float.Caption_M'))
          .fontColor($r('sys.color.font_tertiary'))

        if (this.sessionRunning) {
          Text($r('app.string.setup_change_next_session_hint'))
            .width('100%')
            .fontSize($r('sys.float.Caption_M'))
            .fontColor($r('sys.color.brand'))
        }

        if (this.catalogError.length > 0 && !this.catalogLoading) {
          Row({ space: 8 }) {
            Text(AppStrings.format('voice_catalog_error_banner', this.catalogError))
              .layoutWeight(1)
              .fontSize($r('sys.float.Caption_M'))
              .fontColor($r('app.color.status_warn'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Button($r('app.string.action_retry'), { type: ButtonType.Capsule, stateEffect: true })
              .height(26)
              .padding({ left: 10, right: 10 })
              .fontSize($r('sys.float.Caption_M'))
              .buttonStyle(ButtonStyleMode.NORMAL)
              .onClick(() => {
                this.loadVoiceCatalog(true);
              })
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius($r('sys.float.corner_radius_level6'))
          .backgroundColor($r('app.color.status_warn_surface'))
        }

        if (this.previewState.status === VoicePreviewStatus.ERROR) {
          Row({ space: 8 }) {
            Text(AppStrings.format(
              'voice_preview_failed',
              this.previewState.voiceId,
              this.previewState.message
            ))
              .layoutWeight(1)
              .fontSize($r('sys.float.Caption_M'))
              .fontColor($r('sys.color.warning'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(13)
              .fontColor([$r('sys.color.warning')])
              .padding(4)
              .onClick(() => {
                this.previewPlayer?.clearError();
              })
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius($r('sys.float.corner_radius_level6'))
          .backgroundColor($r('app.color.status_danger_surface'))
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 4 })

      List({ space: 2 }) {
        // Default: Match original speaker
        ListItem() {
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text($r('app.string.voice_default_label'))
                .fontSize($r('sys.float.Body_M'))
                .fontWeight(this.settings.voiceName.trim().length === 0 ? FontWeight.Medium : FontWeight.Regular)
                .fontColor(
                  this.settings.voiceName.trim().length === 0 ? $r('sys.color.brand') : $r('sys.color.font_primary')
                )
              Text($r('app.string.voice_default_summary'))
                .fontSize($r('sys.float.Caption_M'))
                .lineHeight(16)
                .fontColor($r('sys.color.font_secondary'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (this.settings.voiceName.trim().length === 0) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(16)
                .fontColor([$r('sys.color.brand')])
            }
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius($r('sys.float.corner_radius_level8'))
          .backgroundColor(
            this.settings.voiceName.trim().length === 0 ? $r('app.color.accent_surface') : Color.Transparent
          )
          .onClick(() => {
            this.onUpdateSettings((draft: UserSettings) => {
              draft.voiceName = '';
            });
            this.showVoiceSheet = false;
          })
        }

        // Manual custom preset voice fallback row
        if (this.shouldShowManualVoiceRow()) {
          ListItem() {
            if (UserSettings.isUnsupportedCustomVoiceId(this.voiceSearchQuery)) {
              Text($r('app.string.voice_custom_id_unsupported'))
                .width('100%')
                .fontSize($r('sys.float.Caption_M'))
                .fontColor($r('sys.color.warning'))
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                .borderRadius($r('sys.float.corner_radius_level8'))
                .backgroundColor($r('app.color.status_danger_surface'))
            } else {
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(AppStrings.format('voice_use_manual', this.voiceSearchQuery.trim()))
                    .fontSize($r('sys.float.Body_M'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.brand'))
                  Text($r('app.string.voice_use_manual_hint'))
                    .fontSize($r('sys.float.Caption_M'))
                    .fontColor($r('sys.color.font_secondary'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                this.buildPreviewButton(this.voiceSearchQuery.trim())
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .borderRadius($r('sys.float.corner_radius_level8'))
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .onClick(() => {
                const chosen = this.voiceSearchQuery.trim();
                this.onUpdateSettings((draft: UserSettings) => {
                  draft.voiceName = chosen;
                });
                this.showVoiceSheet = false;
              })
            }
          }
        }

        if (this.filteredVoiceCount === 0) {
          ListItem() {
            Column({ space: 8 }) {
              Text($r('app.string.voice_picker_empty'))
                .fontSize($r('sys.float.Body_M'))
                .fontColor($r('sys.color.font_secondary'))
              if (this.voiceScope !== VoiceScopeFilter.ALL ||
                this.voiceGender !== VoiceGenderFilter.ANY ||
                this.voiceSearchQuery.trim().length > 0) {
                Button($r('app.string.voice_filter_reset'), { type: ButtonType.Capsule, stateEffect: true })
                  .height(32)
                  .padding({ left: 14, right: 14 })
                  .fontSize($r('sys.float.Caption_M'))
                  .buttonStyle(ButtonStyleMode.NORMAL)
                  .onClick(() => {
                    this.voiceSearchQuery = '';
                    this.voiceScope = VoiceScopeFilter.ALL;
                    this.voiceGender = VoiceGenderFilter.ANY;
                    this.rebuildFilteredVoices();
                  })
              }
            }
            .width('100%')
            .padding({ top: 28, bottom: 28 })
            .alignItems(HorizontalAlign.Center)
          }
        } else {
          LazyForEach(this.voiceDataSource, (item: PrebuiltVoice) => {
            ListItem() {
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Row({ space: 6 }) {
                    Text(item.displayName)
                      .fontSize($r('sys.float.Body_M'))
                      .fontWeight(
                        this.settings.voiceName.trim().toLowerCase() === item.id.toLowerCase()
                          ? FontWeight.Medium
                          : FontWeight.Regular
                      )
                      .fontColor(
                        this.settings.voiceName.trim().toLowerCase() === item.id.toLowerCase()
                          ? $r('sys.color.brand')
                          : $r('sys.color.font_primary')
                      )
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })

                    if (item.featured) {
                      Text($r('app.string.voice_badge_featured'))
                        .fontSize(10)
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('sys.color.brand'))
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(99)
                        .backgroundColor($r('app.color.accent_surface'))
                    }

                    if (this.isVoicePreviewCached(item.id)) {
                      Text($r('app.string.voice_badge_cached'))
                        .fontSize(10)
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('sys.color.confirm'))
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(99)
                        .backgroundColor($r('app.color.status_ok_surface'))
                    }
                  }
                  .alignItems(VerticalAlign.Center)

                  if (this.formatVoiceSubtitle(item).length > 0) {
                    Text(this.formatVoiceSubtitle(item))
                      .fontSize($r('sys.float.Caption_M'))
                      .fontColor($r('sys.color.font_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.settings.voiceName.trim().toLowerCase() === item.id.toLowerCase()) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(15)
                    .fontColor([$r('sys.color.brand')])
                }

                this.buildPreviewButton(item.id)
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .padding({ left: 14, right: 12, top: 8, bottom: 8 })
              .borderRadius($r('sys.float.corner_radius_level8'))
              .backgroundColor(
                this.settings.voiceName.trim().toLowerCase() === item.id.toLowerCase()
                  ? $r('app.color.accent_surface')
                  : Color.Transparent
              )
              .onClick(() => {
                this.onUpdateSettings((draft: UserSettings) => {
                  draft.voiceName = item.id;
                });
                this.showVoiceSheet = false;
              })
            }
          }, (item: PrebuiltVoice) => item.id)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .cachedCount(8)
      .padding({ left: 12, right: 12, bottom: 16 })
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
  }

  private loadKeyDrafts(): void {
    const saved = this.apiKeyStore.getApiKeys();
    const list: Array<KeyDraftItem> = [];
    if (saved.length === 0) {
      list.push(new KeyDraftItem(this.nextKeyId++, ''));
    } else {
      for (let i = 0; i < saved.length; i++) {
        list.push(new KeyDraftItem(this.nextKeyId++, saved[i]));
      }
    }
    this.keyItems = list;
  }

  private addKeyField(): void {
    if (this.keyItems.length >= ApiKeyStore.MAX_KEYS) {
      return;
    }
    const copy: Array<KeyDraftItem> = [];
    for (let i = 0; i < this.keyItems.length; i++) {
      copy.push(this.keyItems[i]);
    }
    copy.push(new KeyDraftItem(this.nextKeyId++, ''));
    this.keyItems = copy;
  }

  private removeKeyField(index: number): void {
    if (this.keyItems.length <= 1 || index <= 0 || index >= this.keyItems.length) {
      return;
    }
    const copy: Array<KeyDraftItem> = [];
    for (let i = 0; i < this.keyItems.length; i++) {
      if (i !== index) {
        copy.push(this.keyItems[i]);
      }
    }
    this.keyItems = copy;
  }

  private updateKeyValue(index: number, value: string): void {
    if (index < 0 || index >= this.keyItems.length) {
      return;
    }
    this.keyItems[index].value = value;
  }

  private collectCleanedKeys(): Array<string> {
    const out: Array<string> = [];
    for (let i = 0; i < this.keyItems.length; i++) {
      const k = this.keyItems[i].value.trim();
      if (k.length > 0 && out.length < ApiKeyStore.MAX_KEYS) {
        out.push(k);
      }
    }
    return out;
  }

  private saveKeysOnly(): void {
    const cleaned = this.collectCleanedKeys();
    this.apiKeyStore.setApiKeys(cleaned);
    const rebuilt: Array<KeyDraftItem> = [];
    if (cleaned.length === 0) {
      rebuilt.push(new KeyDraftItem(this.nextKeyId++, ''));
    } else {
      for (let i = 0; i < cleaned.length; i++) {
        rebuilt.push(new KeyDraftItem(this.nextKeyId++, cleaned[i]));
      }
    }
    this.keyItems = rebuilt;
    this.setTestResult(`✅ ${AppStrings.get('msg_key_saved')}`);
    this.showToast(AppStrings.get('msg_key_saved'));
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().openToast({ message: message }).catch(() => {});
    } catch (_err) {
    }
  }

  private setTestResult(msg: string): void {
    this.testResult = msg;
  }

  private async saveAndTestConnection(): Promise<void> {
    if (this.testing) {
      return;
    }
    const keys = this.collectCleanedKeys();
    if (keys.length === 0) {
      this.setTestResult(AppStrings.get('settings_test_key_empty_fail'));
      return;
    }

    this.testing = true;
    this.setTestResult(AppStrings.get('settings_test_running'));
    this.apiKeyStore.setApiKeys(keys);

    const endpoint = this.endpointText.trim().length > 0
      ? this.endpointText.trim()
      : UserSettingsDefaults.ENDPOINT;
    const modelId = this.modelText.trim().length > 0
      ? this.modelText.trim()
      : UserSettingsDefaults.MODEL_ID;
    const targetLang = SupportedLanguages.canonicalOrDefault(this.settings.targetLanguageCode);

    const lines: Array<string> = [];
    let okCount = 0;

    for (let i = 0; i < keys.length; i++) {
      const n = i + 1;
      const key = keys[i];
      this.setTestResult(AppStrings.format('settings_test_running_key', n, keys.length));
      if (key.length < 16) {
        lines.push(AppStrings.format('settings_test_key_too_short', n));
        continue;
      }
      const client = new LiveTranslateClient();
      const rawVoice = this.settings.voiceName.trim();
      const safeVoice = UserSettings.isUnsupportedCustomVoiceId(rawVoice) ? '' : rawVoice;
      const safePrompt = UserSettings.normalizeSystemInstruction(this.settings.systemInstruction);
      const result = await client.testConnection(
        new SessionConfig(endpoint, key, modelId, targetLang, true, null, safePrompt, safeVoice)
      );
      if (result.ok) {
        okCount++;
        lines.push(AppStrings.format('settings_test_key_ok', n, result.message));
      } else {
        lines.push(AppStrings.format('settings_test_key_fail', n, result.message));
      }
    }

    let summary = '';
    if (okCount === keys.length) {
      summary = AppStrings.format('settings_test_all_ok', keys.length);
    } else if (okCount > 0) {
      summary = AppStrings.format('settings_test_some_ok', okCount, keys.length);
    } else {
      summary = AppStrings.get('settings_test_hint');
    }
    lines.push(summary);
    this.setTestResult(lines.join('\n'));
    this.testing = false;
  }

  private openAppPermissionSettings(): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const want: Want = {
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'application_info_entry',
        parameters: {
          pushParams: context.abilityInfo.bundleName
        }
      };
      context.startAbility(want).catch((_err: Error) => {
      });
    } catch (_err) {
    }
  }

  private openGithubRepo(): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const url = AppStrings.get('github_url');
      context.openLink(url, { appLinkingOnly: false }).catch((_err: Error) => {
      });
    } catch (_err) {
    }
  }

  private testResultColor(): ResourceColor {
    const hasOk = this.testResult.indexOf('✅') >= 0;
    const hasFail = this.testResult.indexOf('❌') >= 0;
    if (hasOk && !hasFail) {
      return $r('sys.color.confirm');
    }
    if (hasFail && !hasOk) {
      return $r('sys.color.warning');
    }
    return $r('sys.color.font_primary');
  }

  private isPreviewGlassActive(): boolean {
    return this.settings.immersiveOverlay && this.settings.backgroundAlpha >= 0.05 && this.settings.backgroundAlpha < 0.995;
  }

  private previewBackdropColor(): string {
    const clamped = Math.max(0, Math.min(1.0, this.settings.backgroundAlpha));
    const effective = this.isPreviewGlassActive() ? clamped * 0.82 : clamped;
    return `rgba(10, 12, 18, ${effective.toFixed(3)})`;
  }

  @Builder
  private buildSubHeader(title: ResourceStr) {
    SubHeader({
      secondaryTitle: title,
      contentMargin: {
        start: LengthMetrics.vp(0),
        end: LengthMetrics.vp(0)
      },
      contentPadding: {
        start: LengthMetrics.vp(12),
        end: LengthMetrics.vp(12)
      }
    })
      .width('100%')
  }

  @Builder
  private buildFooterHint(text: ResourceStr) {
    Text(text)
      .width('100%')
      .fontSize($r('sys.float.Body_S'))
      .lineHeight(18)
      .fontColor($r('sys.color.font_tertiary'))
      .padding({ left: 12, right: 12, top: 8 })
  }

  build() {
    HdsNavigation() {
      List({ scroller: this.scroller, space: 8 }) {
        // ---- API Connection Group ----
        ListItemGroup({
          header: this.buildSubHeader($r('app.string.settings_api'))
        }) {
          ListItem() {
            Column({ space: 12 }) {
              Text($r('app.string.settings_api_desc'))
                .width('100%')
                .fontSize($r('sys.float.Body_S'))
                .lineHeight(18)
                .fontColor($r('sys.color.font_secondary'))

              Column({ space: 6 }) {
                Text($r('app.string.settings_endpoint'))
                  .fontSize($r('sys.float.Body_S'))
                  .fontColor($r('sys.color.font_secondary'))
                TextInput({ text: this.endpointText, placeholder: UserSettingsDefaults.ENDPOINT })
                  .width('100%')
                  .height(42)
                  .borderRadius($r('sys.float.corner_radius_level8'))
                  .backgroundColor($r('sys.color.comp_background_tertiary'))
                  .fontSize($r('sys.float.Body_M'))
                  .onChange((val: string) => {
                    this.endpointText = val;
                    this.onUpdateSettings((draft: UserSettings) => {
                      draft.endpoint = val.trim();
                    });
                  })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              Row({ space: 8 }) {
                Text($r('app.string.settings_api_keys_hint'))
                  .fontSize($r('sys.float.Body_S'))
                  .lineHeight(17)
                  .fontColor($r('sys.color.font_secondary'))
                  .layoutWeight(1)

                Button({ type: ButtonType.Capsule, stateEffect: true }) {
                  Row({ space: 4 }) {
                    SymbolGlyph(this.revealKeys ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                      .fontSize(14)
                      .fontColor([$r('sys.color.brand')])
                    Text(this.revealKeys ? $r('app.string.settings_hide') : $r('app.string.settings_show'))
                      .fontSize($r('sys.float.Caption_M'))
                      .fontColor($r('sys.color.brand'))
                  }
                }
                .height(28)
                .padding({ left: 10, right: 10 })
                .buttonStyle(ButtonStyleMode.NORMAL)
                .controlSize(ControlSize.SMALL)
                .onClick(() => {
                  this.revealKeys = !this.revealKeys;
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              ForEach(this.keyItems, (item: KeyDraftItem, idx: number) => {
                Row({ space: 6 }) {
                  if (idx === this.keyItems.length - 1 && this.keyItems.length < ApiKeyStore.MAX_KEYS) {
                    Button({ type: ButtonType.Circle, stateEffect: true }) {
                      SymbolGlyph($r('sys.symbol.plus_circle'))
                        .fontSize(20)
                        .fontColor([$r('sys.color.brand')])
                    }
                    .width(36)
                    .height(36)
                    .buttonStyle(ButtonStyleMode.TEXTUAL)
                    .onClick(() => {
                      this.addKeyField();
                    })
                  } else {
                    Blank().width(36)
                  }

                  TextInput({
                    text: item.value,
                    placeholder: AppStrings.format('settings_api_key_n', idx + 1)
                  })
                    .layoutWeight(1)
                    .height(42)
                    .borderRadius($r('sys.float.corner_radius_level8'))
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .fontSize($r('sys.float.Body_M'))
                    .type(this.revealKeys ? InputType.Normal : InputType.Password)
                    .showPasswordIcon(false)
                    .onChange((val: string) => {
                      this.updateKeyValue(idx, val);
                    })

                  if (idx > 0) {
                    Button({ type: ButtonType.Circle, stateEffect: true }) {
                      SymbolGlyph($r('sys.symbol.minus_circle'))
                        .fontSize(20)
                        .fontColor([$r('sys.color.warning')])
                    }
                    .width(36)
                    .height(36)
                    .buttonStyle(ButtonStyleMode.TEXTUAL)
                    .onClick(() => {
                      this.removeKeyField(idx);
                    })
                  } else {
                    Blank().width(36)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }, (item: KeyDraftItem) => `${item.id}_${this.revealKeys ? '1' : '0'}`)

              Column({ space: 6 }) {
                Text($r('app.string.settings_model_id'))
                  .fontSize($r('sys.float.Body_S'))
                  .fontColor($r('sys.color.font_secondary'))
                TextInput({ text: this.modelText, placeholder: UserSettingsDefaults.MODEL_ID })
                  .width('100%')
                  .height(42)
                  .borderRadius($r('sys.float.corner_radius_level8'))
                  .backgroundColor($r('sys.color.comp_background_tertiary'))
                  .fontSize($r('sys.float.Body_M'))
                  .onChange((val: string) => {
                    this.modelText = val;
                    this.onUpdateSettings((draft: UserSettings) => {
                      draft.modelId = val.trim();
                    });
                  })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              Button({ type: ButtonType.Capsule, stateEffect: true }) {
                Text(this.testing ? $r('app.string.settings_testing') : $r('app.string.settings_save_and_test'))
                  .fontSize($r('sys.float.Body_L'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_on_primary'))
              }
              .width('100%')
              .constraintSize({ maxWidth: 448 })
              .height(44)
              .buttonStyle(ButtonStyleMode.EMPHASIZED)
              .controlSize(ControlSize.NORMAL)
              .enabled(!this.testing)
              .onClick(() => {
                this.saveAndTestConnection();
              })

              Button({ type: ButtonType.Capsule, stateEffect: true }) {
                Text($r('app.string.settings_save_key_only'))
                  .fontSize($r('sys.float.Body_M'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.brand'))
              }
              .width('100%')
              .constraintSize({ maxWidth: 448 })
              .height(40)
              .buttonStyle(ButtonStyleMode.NORMAL)
              .controlSize(ControlSize.NORMAL)
              .onClick(() => {
                this.saveKeysOnly();
              })

              if (this.testResult.length > 0) {
                Text(this.testResult)
                  .width('100%')
                  .fontSize($r('sys.float.Body_S'))
                  .lineHeight(20)
                  .fontColor(this.testResultColor())
                  .padding($r('sys.float.padding_level6'))
                  .borderRadius($r('sys.float.corner_radius_level6'))
                  .backgroundColor($r('sys.color.comp_background_tertiary'))
              }
            }
            .width('100%')
            .padding($r('sys.float.padding_level8'))
            .borderRadius($r('sys.float.corner_radius_level10'))
            .backgroundColor($r('sys.color.comp_background_list_card'))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: this.contentMaxWidth() })

        // ---- Subtitle Appearance Group ----
        ListItemGroup({
          header: this.buildSubHeader($r('app.string.settings_appearance'))
        }) {
          ListItem() {
            Column({ space: 14 }) {
              // Neutral dark backdrop simulating video playback underneath the floating subtitle card
              Stack({ alignContent: Alignment.Center }) {
                Column({ space: 4 }) {
                  if (this.settings.bilingual) {
                    Text('Real-time captions powered by HarmonyOS 7.')
                      .width('100%')
                      .fontSize(Math.max(10, Math.round(this.settings.fontSizeFp * 0.85)))
                      .fontColor('rgba(255, 255, 255, 0.80)')
                    Divider()
                      .width('100%')
                      .strokeWidth(0.5)
                      .color('rgba(255, 255, 255, 0.25)')
                  }
                  Text('鸿蒙 7 沉浸光感实时悬浮字幕预览')
                    .width('100%')
                    .fontSize(this.settings.fontSizeFp)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Color.White)
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .borderRadius($r('sys.float.corner_radius_level8'))
                .backgroundColor(this.previewBackdropColor())
                .backdropBlur(this.isPreviewGlassActive() ? 20 : 0)
                .border({
                  width: 0.5,
                  color: this.isPreviewGlassActive() ? 'rgba(255, 255, 255, 0.26)' : 'rgba(255, 255, 255, 0.12)'
                })
              }
              .width('100%')
              .padding($r('sys.float.padding_level6'))
              .borderRadius($r('sys.float.corner_radius_level8'))
              .backgroundColor('#232730')

              Column({ space: 4 }) {
                Text(AppStrings.format('settings_font_size', Math.round(this.settings.fontSizeFp)))
                  .width('100%')
                  .fontSize($r('sys.float.Body_M'))
                  .fontColor($r('sys.color.font_primary'))
                Slider({
                  value: this.settings.fontSizeFp,
                  min: 12,
                  max: 32,
                  step: 1,
                  style: SliderStyle.OutSet
                })
                  .width('100%')
                  .selectedColor($r('sys.color.brand'))
                  .onChange((val: number) => {
                    this.onUpdateSettings((draft: UserSettings) => {
                      draft.fontSizeFp = Math.round(val);
                    });
                  })
              }
              .width('100%')

              Column({ space: 4 }) {
                Text(AppStrings.format('settings_bg_alpha', Math.round(this.settings.backgroundAlpha * 100)))
                  .width('100%')
                  .fontSize($r('sys.float.Body_M'))
                  .fontColor($r('sys.color.font_primary'))
                Slider({
                  value: Math.round(this.settings.backgroundAlpha * 100),
                  min: 0,
                  max: 100,
                  step: 1,
                  style: SliderStyle.OutSet
                })
                  .width('100%')
                  .selectedColor($r('sys.color.brand'))
                  .onChange((val: number) => {
                    this.onUpdateSettings((draft: UserSettings) => {
                      draft.backgroundAlpha = val / 100;
                    });
                  })
              }
              .width('100%')

              Divider().strokeWidth(0.5).color($r('sys.color.comp_divider'))

              Row({ space: 12 }) {
                Column({ space: 2 }) {
                  Text($r('app.string.settings_immersive_overlay'))
                    .fontSize($r('sys.float.Body_L'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text($r('app.string.settings_immersive_overlay_desc'))
                    .fontSize($r('sys.float.Body_S'))
                    .fontColor($r('sys.color.font_secondary'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.settings.immersiveOverlay })
                  .selectedColor($r('sys.color.brand'))
                  .onChange((checked: boolean) => {
                    this.onUpdateSettings((draft: UserSettings) => {
                      draft.immersiveOverlay = checked;
                    });
                  })
              }
              .width('100%')
              .constraintSize({ minHeight: 48 })

              Divider().strokeWidth(0.5).color($r('sys.color.comp_divider'))

              Row({ space: 12 }) {
                Column({ space: 2 }) {
                  Text($r('app.string.settings_bilingual'))
                    .fontSize($r('sys.float.Body_L'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text(this.settings.bilingual ? $r('app.string.settings_bilingual_on') : $r('app.string.settings_bilingual_off'))
                    .fontSize($r('sys.float.Body_S'))
                    .fontColor($r('sys.color.font_secondary'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.settings.bilingual })
                  .selectedColor($r('sys.color.brand'))
                  .onChange((checked: boolean) => {
                    this.onUpdateSettings((draft: UserSettings) => {
                      draft.bilingual = checked;
                    });
                  })
              }
              .width('100%')
              .constraintSize({ minHeight: 48 })

              Button({ type: ButtonType.Capsule, stateEffect: true }) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                    .fontSize(15)
                    .fontColor([$r('sys.color.brand')])
                  Text($r('app.string.settings_reset_appearance'))
                    .fontSize($r('sys.float.Body_M'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.brand'))
                }
              }
              .width('100%')
              .constraintSize({ maxWidth: 448 })
              .height(40)
              .buttonStyle(ButtonStyleMode.NORMAL)
              .controlSize(ControlSize.NORMAL)
              .onClick(() => {
                this.onResetAppearance();
                this.showToast(AppStrings.get('msg_appearance_reset'));
              })
            }
            .width('100%')
            .padding($r('sys.float.padding_level8'))
            .borderRadius($r('sys.float.corner_radius_level10'))
            .backgroundColor($r('sys.color.comp_background_list_card'))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: this.contentMaxWidth() })

        // ---- Translated Voice Group ----
        ListItemGroup({
          header: this.buildSubHeader($r('app.string.settings_voice')),
          footer: this.buildFooterHint($r('app.string.settings_voice_volume_hint'))
        }) {
          ListItem() {
            Column({ space: 12 }) {
              Row({ space: 12 }) {
                Column({ space: 2 }) {
                  Text($r('app.string.settings_play_voice'))
                    .fontSize($r('sys.float.Body_L'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text($r('app.string.settings_play_voice_summary'))
                    .fontSize($r('sys.float.Body_S'))
                    .fontColor($r('sys.color.font_secondary'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.settings.playTranslatedAudio })
                  .selectedColor($r('sys.color.brand'))
                  .onChange((checked: boolean) => {
                    this.onUpdateSettings((draft: UserSettings) => {
                      draft.playTranslatedAudio = checked;
                    });
                  })
              }
              .width('100%')
              .constraintSize({ minHeight: 48 })

              Divider().strokeWidth(0.5).color($r('sys.color.comp_divider'))

              Column({ space: 4 }) {
                Text(
                  AppStrings.format('settings_voice_volume', Math.round(this.settings.translatedVolume * 100)) +
                    (this.settings.translatedVolume > 1.0 ? AppStrings.get('settings_voice_volume_boost') : '')
                )
                  .width('100%')
                  .fontSize($r('sys.float.Body_M'))
                  .fontColor(
                    this.settings.translatedVolume > 1.0 ? $r('app.color.status_warn') : $r('sys.color.font_primary')
                  )

                Slider({
                  value: Math.round(this.settings.translatedVolume * 100),
                  min: 0,
                  max: 200,
                  step: 5,
                  style: SliderStyle.OutSet
                })
                  .width('100%')
                  .selectedColor(
                    this.settings.translatedVolume > 1.0 ? $r('app.color.status_warn') : $r('sys.color.brand')
                  )
                  .onChange((val: number) => {
                    this.onUpdateSettings((draft: UserSettings) => {
                      draft.translatedVolume = val / 100;
                    });
                  })
              }
              .width('100%')

              Divider().strokeWidth(0.5).color($r('sys.color.comp_divider'))

              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text($r('app.string.settings_voice_preset'))
                    .fontSize($r('sys.float.Body_S'))
                    .fontColor($r('sys.color.font_secondary'))
                  Text(this.selectedVoiceTitle())
                    .fontSize($r('sys.float.Body_L'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.selectedVoiceSummary())
                    .fontSize($r('sys.float.Caption_M'))
                    .lineHeight(17)
                    .fontColor($r('sys.color.font_secondary'))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.settings.voiceName.trim().length > 0) {
                  this.buildPreviewButton(this.settings.voiceName.trim())
                }

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.font_tertiary')])
              }
              .width('100%')
              .constraintSize({ minHeight: 54 })
              .borderRadius($r('sys.float.corner_radius_level6'))
              .onClick(() => {
                this.openVoiceSheet();
              })
              .bindSheet($$this.showVoiceSheet, this.buildVoicePickerSheet(), this.voiceSheetOptions())

              if (this.previewState.status === VoicePreviewStatus.ERROR && !this.showVoiceSheet) {
                Text(AppStrings.format(
                  'voice_preview_failed',
                  this.previewState.voiceId,
                  this.previewState.message
                ))
                  .width('100%')
                  .fontSize($r('sys.float.Caption_M'))
                  .fontColor($r('sys.color.warning'))
              }

              if (this.sessionRunning) {
                Text($r('app.string.setup_change_next_session_hint'))
                  .width('100%')
                  .fontSize($r('sys.float.Caption_M'))
                  .fontColor($r('sys.color.font_tertiary'))
              }
            }
            .width('100%')
            .padding($r('sys.float.padding_level8'))
            .borderRadius($r('sys.float.corner_radius_level10'))
            .backgroundColor($r('sys.color.comp_background_list_card'))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: this.contentMaxWidth() })

        // ---- Permissions Group ----
        ListItemGroup({
          header: this.buildSubHeader($r('app.string.settings_permissions')),
          footer: this.buildFooterHint($r('app.string.settings_permissions_hint'))
        }) {
          ListItem() {
            Column() {
              Button({ type: ButtonType.Capsule, stateEffect: true }) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.key_shield_fill'))
                    .fontSize(16)
                    .fontColor([$r('sys.color.brand')])
                  Text($r('app.string.settings_open_app_settings'))
                    .fontSize($r('sys.float.Body_M'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.brand'))
                }
              }
              .width('100%')
              .constraintSize({ maxWidth: 448 })
              .height(40)
              .buttonStyle(ButtonStyleMode.NORMAL)
              .controlSize(ControlSize.NORMAL)
              .onClick(() => {
                this.openAppPermissionSettings();
              })
            }
            .width('100%')
            .padding($r('sys.float.padding_level8'))
            .borderRadius($r('sys.float.corner_radius_level10'))
            .backgroundColor($r('sys.color.comp_background_list_card'))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: this.contentMaxWidth() })

        // ---- About Group ----
        ListItemGroup({
          header: this.buildSubHeader($r('app.string.settings_about'))
        }) {
          ListItem() {
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.info_circle'))
                  .fontSize(18)
                  .fontColor([$r('sys.color.brand')])
                Text(AppStrings.format('settings_version', this.appVersion))
                  .fontSize($r('sys.float.Body_M'))
                  .fontColor($r('sys.color.font_primary'))
              }
              .width('100%')

              Text($r('app.string.settings_github'))
                .width('100%')
                .fontSize($r('sys.float.Body_M'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))

              Text($r('app.string.github_url'))
                .width('100%')
                .fontSize($r('sys.float.Body_S'))
                .fontColor($r('sys.color.brand'))

              Button({ type: ButtonType.Capsule, stateEffect: true }) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.arrow_up_right'))
                    .fontSize(15)
                    .fontColor([$r('sys.color.brand')])
                  Text($r('app.string.settings_github_open'))
                    .fontSize($r('sys.float.Body_M'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.brand'))
                }
              }
              .width('100%')
              .constraintSize({ maxWidth: 448 })
              .height(40)
              .buttonStyle(ButtonStyleMode.NORMAL)
              .controlSize(ControlSize.NORMAL)
              .onClick(() => {
                this.openGithubRepo();
              })
            }
            .width('100%')
            .padding($r('sys.float.padding_level8'))
            .borderRadius($r('sys.float.corner_radius_level10'))
            .backgroundColor($r('sys.color.comp_background_list_card'))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: this.contentMaxWidth() })
      }
      .width('100%')
      .height('100%')
      .padding({
        left: this.horizontalMargin(),
        right: this.horizontalMargin()
      })
      .contentStartOffset(4)
      .contentEndOffset(this.bottomClearanceVp)
      .alignListItem(ListItemAlign.Center)
      .cachedCount(3, true)
      .clip(false)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .hideBackButton(true)
    .bindToScrollable([this.scroller])
    .titleBar({
      avoidLayoutSafeArea: false,
      enableComponentSafeArea: true,
      content: {
        title: {
          mainTitle: $r('app.string.settings_title')
        }
      },
      style: {
        scrollEffectOpts: {
          enableScrollEffect: true,
          scrollEffectType: ScrollEffectType.GRADIENT_BLUR,
          blurEffectiveStartOffset: LengthMetrics.vp(0),
          blurEffectiveEndOffset: LengthMetrics.vp(16)
        },
        originalStyle: {
          contentStyle: {
            titleStyle: {
              mainTitleColor: $r('sys.color.font_primary')
            }
          }
        },
        scrollEffectStyle: {
          contentStyle: {
            titleStyle: {
              mainTitleColor: $r('sys.color.font_primary')
            }
          }
        },
        systemMaterialEffect: {
          materialType: hdsMaterial.MaterialType.IMMERSIVE,
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        }
      }
    })
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
  }
}
