import { common } from '@kit.AbilityKit';
import { LengthMetrics, SubHeader } from '@kit.ArkUI';
import {
  HdsNavigation,
  HdsNavigationTitleMode,
  ScrollEffectType,
  hdsMaterial
} from '@kit.UIDesignKit';
import { AudioSourceMode } from '../model/AudioSourceMode';
import { PromptPreset } from '../model/PromptPreset';
import { LanguageOption, SupportedLanguages } from '../model/SupportedLanguages';
import { UserSettings, UserSettingsDefaults } from '../model/UserSettings';
import { SessionStatus, SessionUiState } from '../service/SubtitleSessionManager';
import { AppStrings } from '../util/AppStrings';
import { ExportTranslator } from '../util/ExportTranslator';

@Component
export struct SubtitleView {
  @Prop settings: UserSettings = new UserSettings();
  @Prop session: SessionUiState = new SessionUiState();
  @Prop widthBreakpoint: WidthBreakpoint = WidthBreakpoint.WIDTH_SM;
  @Prop bottomClearanceVp: number = 108;

  onTargetLanguage: (code: string) => void = () => {};
  onSystemInstruction: (text: string) => void = () => {};
  onSavePromptPreset: (name: string, text: string) => boolean = () => false;
  onDeletePromptPreset: (id: string) => void = () => {};
  onAudioSource: (mode: AudioSourceMode) => void = () => {};
  onStart: () => void = () => {};
  onStop: () => void = () => {};
  onOpenSettings: () => void = () => {};

  @State private showLanguageSheet: boolean = false;
  @State private searchQuery: string = '';
  @State private showGlossarySheet: boolean = false;
  @State private promptDraft: string = '';
  @State private showSavePresetBox: boolean = false;
  @State private presetNameDraft: string = '';
  @State private exportMessage: string = '';
  @State private exporting: boolean = false;

  private readonly scroller: Scroller = new Scroller();
  private readonly allLanguages: Array<LanguageOption> = SupportedLanguages.getTargetOptions();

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

  private isRunning(): boolean {
    return this.session.status === SessionStatus.RUNNING || this.session.status === SessionStatus.STARTING;
  }

  private statusLabel(): string {
    switch (this.session.status) {
      case SessionStatus.RUNNING:
        return AppStrings.get('status_running');
      case SessionStatus.STARTING:
        return AppStrings.get('status_connecting');
      case SessionStatus.ERROR:
        return AppStrings.get('status_error');
      default:
        return AppStrings.get('status_stopped');
    }
  }

  private statusTextColor(): ResourceColor {
    switch (this.session.status) {
      case SessionStatus.RUNNING:
        return $r('sys.color.confirm');
      case SessionStatus.STARTING:
        return $r('sys.color.brand');
      case SessionStatus.ERROR:
        return $r('sys.color.warning');
      default:
        return $r('sys.color.font_secondary');
    }
  }

  private statusBgColor(): ResourceColor {
    switch (this.session.status) {
      case SessionStatus.RUNNING:
        return $r('app.color.status_ok_surface');
      case SessionStatus.STARTING:
        return $r('app.color.accent_surface');
      case SessionStatus.ERROR:
        return $r('app.color.status_danger_surface');
      default:
        return $r('sys.color.comp_background_tertiary');
    }
  }

  private shouldShowStatusBanner(): boolean {
    if (this.session.message.trim().length === 0) {
      return false;
    }
    return this.session.status === SessionStatus.ERROR || this.session.status === SessionStatus.STARTING;
  }

  private filteredLanguages(): Array<LanguageOption> {
    const q = this.searchQuery.trim().toLowerCase();
    if (q.length === 0) {
      return this.allLanguages;
    }
    const result: Array<LanguageOption> = [];
    for (let i = 0; i < this.allLanguages.length; i++) {
      const opt = this.allLanguages[i];
      const label = AppStrings.get(opt.labelKey).toLowerCase();
      if (label.indexOf(q) >= 0 || opt.code.toLowerCase().indexOf(q) >= 0) {
        result.push(opt);
      }
    }
    return result;
  }

  private async handleExport(): Promise<void> {
    if (this.exporting) {
      return;
    }
    const inText = this.session.lastInputFull;
    const outText = this.session.lastOutputFull;
    if (inText.trim().length === 0 && outText.trim().length === 0) {
      this.exportMessage = AppStrings.get('subtitle_export_empty');
      return;
    }
    this.exporting = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const md = ExportTranslator.buildMarkdown(inText, outText);
      const name = ExportTranslator.fileName();
      const result = await ExportTranslator.saveWithPicker(context, name, md);
      if (result.ok) {
        this.exportMessage = AppStrings.format('subtitle_export_ok', result.detail);
        try {
          this.getUIContext().getPromptAction().openToast({ message: this.exportMessage }).catch(() => {});
        } catch (_err) {
        }
      } else if (result.cancelled) {
        this.exportMessage = result.detail;
      } else {
        this.exportMessage = AppStrings.format('subtitle_export_fail', result.detail);
      }
    } finally {
      this.exporting = false;
    }
  }

  @Styles
  private interactiveRowStyles() {
    .stateStyles({
      normal: {
        .backgroundColor(Color.Transparent)
      },
      pressed: {
        .backgroundColor($r('sys.color.interactive_pressed'))
      }
    })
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

  @Builder
  private buildAudioSourceRow(
    mode: AudioSourceMode,
    icon: Resource,
    title: ResourceStr,
    summary: ResourceStr
  ) {
    Row({ space: 14 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(icon)
          .fontSize(20)
          .fontColor([
            this.settings.audioSourceMode === mode ? $r('sys.color.brand') : $r('sys.color.font_secondary')
          ])
      }
      .width(38)
      .height(38)
      .borderRadius($r('sys.float.corner_radius_level6'))
      .backgroundColor(
        this.settings.audioSourceMode === mode ? $r('app.color.accent_surface') : $r('sys.color.comp_background_tertiary')
      )

      Column({ space: 2 }) {
        Text(title)
          .fontSize($r('sys.float.Body_L'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary'))
        Text(summary)
          .fontSize($r('sys.float.Body_S'))
          .lineHeight(17)
          .fontColor($r('sys.color.font_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Radio({
        value: mode,
        group: 'audio_source_mode',
        indicatorType: RadioIndicatorType.TICK
      })
        .checked(this.settings.audioSourceMode === mode)
        .enabled(!this.isRunning())
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .constraintSize({ minHeight: 60 })
    .padding({
      left: $r('sys.float.padding_level8'),
      right: $r('sys.float.padding_level8'),
      top: $r('sys.float.padding_level6'),
      bottom: $r('sys.float.padding_level6')
    })
    .opacity(this.isRunning() && this.settings.audioSourceMode !== mode ? 0.45 : 1.0)
    .interactiveRowStyles()
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      if (!this.isRunning()) {
        this.onAudioSource(mode);
      }
    })
  }

  private isWideLayout(): boolean {
    return this.widthBreakpoint >= WidthBreakpoint.WIDTH_MD;
  }

  private hasActiveInstruction(): boolean {
    return this.settings.systemInstruction.trim().length > 0;
  }

  private singleLineInstructionSummary(): string {
    const collapsed = this.settings.systemInstruction.trim().replace(/\s+/g, ' ');
    return collapsed.length > 0 ? collapsed : AppStrings.get('subtitle_glossary_empty');
  }

  private matchedPresetLabel(): string {
    const matched = PromptPreset.findMatching(this.settings.promptPresets, this.settings.systemInstruction);
    return matched !== null ? matched.name : AppStrings.get('subtitle_glossary_active');
  }

  private isPresetActive(preset: PromptPreset): boolean {
    const current = UserSettings.normalizeSystemInstruction(this.settings.systemInstruction);
    if (current.length === 0) {
      return false;
    }
    return UserSettings.normalizeSystemInstruction(preset.text) === current;
  }

  private isPresetMatchingDraft(preset: PromptPreset): boolean {
    const current = UserSettings.normalizeSystemInstruction(this.promptDraft);
    if (current.length === 0) {
      return false;
    }
    return UserSettings.normalizeSystemInstruction(preset.text) === current;
  }

  private openGlossarySheet(): void {
    this.promptDraft = this.settings.systemInstruction;
    this.showSavePresetBox = false;
    const matched = PromptPreset.findMatching(this.settings.promptPresets, this.settings.systemInstruction);
    this.presetNameDraft = matched !== null ? matched.name : '';
    this.showGlossarySheet = true;
  }

  private normalizedPresetNameDraft(): string {
    return PromptPreset.normalizeName(this.presetNameDraft);
  }

  private isPresetOverwrite(): boolean {
    return PromptPreset.hasName(this.settings.promptPresets, this.presetNameDraft);
  }

  private isPresetLimitBlocked(): boolean {
    return this.settings.promptPresets.length >= PromptPreset.MAX_PRESETS && !this.isPresetOverwrite();
  }

  private canCommitPreset(): boolean {
    return this.promptDraft.trim().length > 0 &&
      this.normalizedPresetNameDraft().length > 0 &&
      !this.isPresetLimitBlocked();
  }

  private confirmDeletePreset(preset: PromptPreset): void {
    try {
      this.getUIContext().showAlertDialog({
        title: AppStrings.get('prompt_preset_delete_title'),
        message: AppStrings.format('prompt_preset_delete_summary', preset.name),
        autoCancel: true,
        primaryButton: {
          value: AppStrings.get('action_cancel'),
          action: () => {}
        },
        secondaryButton: {
          value: AppStrings.get('action_delete'),
          fontColor: $r('sys.color.warning'),
          action: () => {
            this.onDeletePromptPreset(preset.id);
          }
        }
      });
    } catch (_err) {
      this.onDeletePromptPreset(preset.id);
    }
  }

  private glossarySheetOptions(): SheetOptions {
    if (this.isWideLayout()) {
      return {
        preferType: SheetType.CENTER,
        width: 500,
        height: 600,
        dragBar: false,
        showClose: true,
        blurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
        title: {
          title: $r('app.string.subtitle_glossary_sheet_title')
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
        title: $r('app.string.subtitle_glossary_sheet_title')
      }
    };
  }

  @Builder
  private buildGlossarySheet() {
    Column({ space: 12 }) {
      Scroll() {
        Column({ space: 12 }) {
          Text($r('app.string.subtitle_glossary_desc'))
            .width('100%')
            .fontSize($r('sys.float.Body_S'))
            .lineHeight(19)
            .fontColor($r('sys.color.font_secondary'))

          if (this.isRunning()) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.info_circle'))
                .fontSize(15)
                .fontColor([$r('sys.color.brand')])
              Text($r('app.string.setup_change_next_session_hint'))
                .layoutWeight(1)
                .fontSize($r('sys.float.Body_S'))
                .lineHeight(18)
                .fontColor($r('sys.color.font_secondary'))
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius($r('sys.float.corner_radius_level6'))
            .backgroundColor($r('app.color.accent_surface'))
          }

          if (this.settings.promptPresets.length > 0) {
            Column({ space: 8 }) {
              Row() {
                Text(AppStrings.format(
                  'prompt_presets_header',
                  this.settings.promptPresets.length,
                  PromptPreset.MAX_PRESETS
                ))
                  .fontSize($r('sys.float.Body_S'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_secondary'))
                Blank()
                Text($r('app.string.prompt_presets_tap_hint'))
                  .fontSize($r('sys.float.Caption_M'))
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .width('100%')

              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.settings.promptPresets, (preset: PromptPreset) => {
                  Row({ space: 6 }) {
                    Text(preset.name)
                      .fontSize($r('sys.float.Caption_M'))
                      .fontWeight(this.isPresetMatchingDraft(preset) ? FontWeight.Medium : FontWeight.Regular)
                      .fontColor(
                        this.isPresetMatchingDraft(preset) ? $r('sys.color.brand') : $r('sys.color.font_primary')
                      )
                      .constraintSize({ maxWidth: 160 })
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(11)
                      .fontColor([
                        this.isPresetMatchingDraft(preset) ? $r('sys.color.brand') : $r('sys.color.font_tertiary')
                      ])
                      .padding(3)
                      .onClick(() => {
                        this.confirmDeletePreset(preset);
                      })
                  }
                  .height(32)
                  .padding({ left: 12, right: 8 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(99)
                  .backgroundColor(
                    this.isPresetMatchingDraft(preset)
                      ? $r('app.color.accent_surface')
                      : $r('sys.color.comp_background_tertiary')
                  )
                  .onClick(() => {
                    this.promptDraft = preset.text;
                    this.presetNameDraft = preset.name;
                  })
                }, (preset: PromptPreset) => `${preset.id}_${preset.name}`)
              }
              .width('100%')
            }
            .width('100%')
          }

          Column({ space: 6 }) {
            TextArea({
              text: this.promptDraft,
              placeholder: $r('app.string.subtitle_glossary_placeholder')
            })
              .width('100%')
              .height(168)
              .maxLength(UserSettingsDefaults.MAX_SYSTEM_INSTRUCTION_CHARS)
              .fontSize($r('sys.float.Body_M'))
              .borderRadius($r('sys.float.corner_radius_level8'))
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .onChange((val: string) => {
                this.promptDraft = val.length > UserSettingsDefaults.MAX_SYSTEM_INSTRUCTION_CHARS
                  ? val.substring(0, UserSettingsDefaults.MAX_SYSTEM_INSTRUCTION_CHARS)
                  : val;
              })

            Row({ space: 8 }) {
              Text($r('app.string.subtitle_glossary_length_hint'))
                .layoutWeight(1)
                .fontSize($r('sys.float.Caption_M'))
                .fontColor($r('sys.color.font_tertiary'))
              Text(`${this.promptDraft.trim().length} / ${UserSettingsDefaults.MAX_SYSTEM_INSTRUCTION_CHARS}`)
                .fontSize($r('sys.float.Caption_M'))
                .fontColor(
                  this.promptDraft.trim().length >= UserSettingsDefaults.MAX_SYSTEM_INSTRUCTION_CHARS
                    ? $r('sys.color.warning')
                    : $r('sys.color.font_tertiary')
                )
            }
            .width('100%')
          }
          .width('100%')

          if (this.showSavePresetBox) {
            Column({ space: 8 }) {
              Text($r('app.string.prompt_preset_save_title'))
                .fontSize($r('sys.float.Body_M'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))
              Text($r('app.string.prompt_preset_save_summary'))
                .fontSize($r('sys.float.Caption_M'))
                .fontColor($r('sys.color.font_secondary'))
              TextInput({
                text: this.presetNameDraft,
                placeholder: $r('app.string.prompt_preset_name_hint')
              })
                .width('100%')
                .height(40)
                .maxLength(PromptPreset.MAX_NAME_CHARS)
                .fontSize($r('sys.float.Body_M'))
                .borderRadius($r('sys.float.corner_radius_level8'))
                .backgroundColor($r('sys.color.comp_background_list_card'))
                .onChange((val: string) => {
                  this.presetNameDraft = val.length > PromptPreset.MAX_NAME_CHARS
                    ? val.substring(0, PromptPreset.MAX_NAME_CHARS)
                    : val;
                })
              if (this.isPresetOverwrite()) {
                Text(AppStrings.format('prompt_preset_overwrite_hint', this.normalizedPresetNameDraft()))
                  .fontSize($r('sys.float.Caption_M'))
                  .fontColor($r('sys.color.brand'))
              } else if (this.isPresetLimitBlocked()) {
                Text(AppStrings.format('prompt_preset_limit_hint', PromptPreset.MAX_PRESETS))
                  .fontSize($r('sys.float.Caption_M'))
                  .fontColor($r('sys.color.warning'))
              }
              Row({ space: 8 }) {
                Button($r('app.string.action_cancel'), { type: ButtonType.Capsule, stateEffect: true })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize($r('sys.float.Body_S'))
                  .buttonStyle(ButtonStyleMode.NORMAL)
                  .onClick(() => {
                    this.showSavePresetBox = false;
                  })
                Button(
                  this.isPresetOverwrite()
                    ? $r('app.string.prompt_preset_update_action')
                    : $r('app.string.action_save'),
                  { type: ButtonType.Capsule, stateEffect: true }
                )
                  .layoutWeight(1)
                  .height(36)
                  .fontSize($r('sys.float.Body_S'))
                  .buttonStyle(ButtonStyleMode.EMPHASIZED)
                  .enabled(this.canCommitPreset())
                  .onClick(() => {
                    if (this.onSavePromptPreset(this.presetNameDraft, this.promptDraft)) {
                      this.showSavePresetBox = false;
                    }
                  })
              }
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(12)
            .borderRadius($r('sys.float.corner_radius_level8'))
            .backgroundColor($r('sys.color.comp_background_tertiary'))
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 8 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Row({ space: 8 }) {
        Button($r('app.string.action_clear'), { type: ButtonType.Capsule, stateEffect: true })
          .height(40)
          .padding({ left: 14, right: 14 })
          .fontSize($r('sys.float.Body_M'))
          .buttonStyle(ButtonStyleMode.NORMAL)
          .enabled(this.promptDraft.length > 0)
          .onClick(() => {
            this.promptDraft = '';
            this.showSavePresetBox = false;
          })

        Button($r('app.string.prompt_preset_save_btn'), { type: ButtonType.Capsule, stateEffect: true })
          .height(40)
          .padding({ left: 14, right: 14 })
          .fontSize($r('sys.float.Body_M'))
          .buttonStyle(ButtonStyleMode.NORMAL)
          .enabled(this.promptDraft.trim().length > 0)
          .onClick(() => {
            const matched = PromptPreset.findMatching(this.settings.promptPresets, this.promptDraft);
            if (matched !== null && this.presetNameDraft.trim().length === 0) {
              this.presetNameDraft = matched.name;
            }
            this.showSavePresetBox = !this.showSavePresetBox;
          })

        Button($r('app.string.action_save'), { type: ButtonType.Capsule, stateEffect: true })
          .layoutWeight(1)
          .height(40)
          .fontSize($r('sys.float.Body_M'))
          .fontWeight(FontWeight.Medium)
          .buttonStyle(ButtonStyleMode.EMPHASIZED)
          .onClick(() => {
            this.onSystemInstruction(this.promptDraft);
            this.showGlossarySheet = false;
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 16, top: 4 })
    }
    .width('100%')
    .height('100%')
  }

  private languageSheetOptions(): SheetOptions {
    if (this.isWideLayout()) {
      return {
        preferType: SheetType.CENTER,
        width: 480,
        height: 560,
        dragBar: false,
        showClose: true,
        blurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
        title: {
          title: $r('app.string.subtitle_pick_target')
        }
      };
    }
    return {
      preferType: SheetType.BOTTOM,
      detents: [SheetSize.MEDIUM, SheetSize.LARGE],
      dragBar: true,
      showClose: true,
      blurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
      title: {
        title: $r('app.string.subtitle_pick_target')
      }
    };
  }

  @Builder
  private buildLanguageSheet() {
    Column({ space: 10 }) {
      Row() {
        Search({ value: this.searchQuery, placeholder: $r('app.string.subtitle_search_lang') })
          .width('100%')
          .height(40)
          .onChange((val: string) => {
            this.searchQuery = val;
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 4, bottom: 2 })

      List({ space: 2 }) {
        ForEach(this.filteredLanguages(), (item: LanguageOption) => {
          ListItem() {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(AppStrings.get(item.labelKey))
                  .fontSize($r('sys.float.Body_L'))
                  .fontWeight(item.code === this.settings.targetLanguageCode ? FontWeight.Medium : FontWeight.Regular)
                  .fontColor(
                    item.code === this.settings.targetLanguageCode
                      ? $r('sys.color.brand')
                      : $r('sys.color.font_primary')
                  )
                Text(item.code)
                  .fontSize($r('sys.float.Body_S'))
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (item.code === this.settings.targetLanguageCode) {
                Row({ space: 4 }) {
                  Text($r('app.string.subtitle_selected'))
                    .fontSize($r('sys.float.Body_M'))
                    .fontColor($r('sys.color.brand'))
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(16)
                    .fontColor([$r('sys.color.brand')])
                }
              }
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .borderRadius($r('sys.float.corner_radius_level8'))
            .backgroundColor(
              item.code === this.settings.targetLanguageCode ? $r('app.color.accent_surface') : Color.Transparent
            )
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => {
              this.onTargetLanguage(item.code);
              this.showLanguageSheet = false;
              this.searchQuery = '';
            })
          }
        }, (item: LanguageOption) => item.code)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 16 })
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
  }

  build() {
    HdsNavigation() {
      List({ scroller: this.scroller, space: 8 }) {
        // ---- Primary Live Captions Control Card ----
        ListItem() {
          Column({ space: 14 }) {
            Row({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.translate'))
                  .fontSize(22)
                  .fontColor([this.isRunning() ? $r('sys.color.confirm') : $r('sys.color.brand')])
              }
              .width(44)
              .height(44)
              .borderRadius($r('sys.float.corner_radius_level6'))
              .backgroundColor(this.isRunning() ? $r('app.color.status_ok_surface') : $r('app.color.accent_surface'))

              Column({ space: 2 }) {
                Text($r('app.string.subtitle_hero_title'))
                  .fontSize($r('sys.float.Subtitle_M'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text(this.isRunning() ? $r('app.string.subtitle_hero_running') : $r('app.string.subtitle_hero_idle'))
                  .fontSize($r('sys.float.Body_M'))
                  .fontColor($r('sys.color.font_secondary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text(this.statusLabel())
                .fontSize($r('sys.float.Caption_M'))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.statusTextColor())
                .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                .borderRadius(99)
                .backgroundColor(this.statusBgColor())
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.shouldShowStatusBanner()) {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.info_circle'))
                  .fontSize(16)
                  .fontColor([
                    this.session.status === SessionStatus.ERROR
                      ? $r('sys.color.warning')
                      : $r('sys.color.brand')
                  ])
                Text(this.session.message)
                  .layoutWeight(1)
                  .fontSize($r('sys.float.Body_M'))
                  .lineHeight(19)
                  .fontColor(
                    this.session.status === SessionStatus.ERROR
                      ? $r('sys.color.warning')
                      : $r('sys.color.font_secondary')
                  )
                  .maxLines(3)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .padding({
                left: $r('sys.float.padding_level6'),
                right: $r('sys.float.padding_level6'),
                top: 10,
                bottom: 10
              })
              .borderRadius($r('sys.float.corner_radius_level6'))
              .backgroundColor(
                this.session.status === SessionStatus.ERROR
                  ? $r('app.color.status_danger_surface')
                  : $r('sys.color.comp_background_tertiary')
              )
              .hoverEffect(this.session.status === SessionStatus.ERROR ? HoverEffect.Highlight : HoverEffect.None)
              .onClick(() => {
                if (this.session.status === SessionStatus.ERROR) {
                  this.onOpenSettings();
                }
              })
            }

            Button({ type: ButtonType.Capsule, stateEffect: true }) {
              Row({ space: 8 }) {
                SymbolGlyph(this.isRunning() ? $r('sys.symbol.stop_circle_fill') : $r('sys.symbol.play_fill'))
                  .fontSize(18)
                  .fontColor([$r('sys.color.font_on_primary')])
                Text(this.isRunning() ? $r('app.string.subtitle_stop') : $r('app.string.subtitle_start'))
                  .fontSize($r('sys.float.Body_L'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_on_primary'))
              }
            }
            .width('100%')
            .constraintSize({ maxWidth: 448 })
            .height(44)
            .buttonStyle(ButtonStyleMode.EMPHASIZED)
            .role(this.isRunning() ? ButtonRole.ERROR : ButtonRole.NORMAL)
            .controlSize(ControlSize.NORMAL)
            .onClick(() => {
              if (this.isRunning()) {
                this.onStop();
              } else {
                this.onStart();
              }
            })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.info_circle'))
                .fontSize(14)
                .fontColor([$r('sys.color.font_tertiary')])
                .margin({ top: 2 })
              Text($r('app.string.subtitle_tips_body'))
                .fontSize($r('sys.float.Body_S'))
                .lineHeight(18)
                .fontColor($r('sys.color.font_tertiary'))
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .padding($r('sys.float.padding_level8'))
          .borderRadius($r('sys.float.corner_radius_level10'))
          .backgroundColor($r('sys.color.comp_background_list_card'))
        }
        .width('100%')
        .constraintSize({ maxWidth: this.contentMaxWidth() })

        // ---- Target Language Group ----
        ListItemGroup({
          header: this.buildSubHeader($r('app.string.subtitle_language')),
          footer: this.buildFooterHint($r('app.string.subtitle_target_hint'))
        }) {
          ListItem() {
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text($r('app.string.subtitle_target'))
                  .fontSize($r('sys.float.Body_S'))
                  .fontColor($r('sys.color.font_secondary'))
                Text(AppStrings.get(SupportedLanguages.labelKeyOf(this.settings.targetLanguageCode)))
                  .fontSize($r('sys.float.Body_L'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text(this.settings.targetLanguageCode)
                .fontSize($r('sys.float.Caption_M'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.brand'))
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(99)
                .backgroundColor($r('app.color.accent_surface'))

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(16)
                .fontColor([$r('sys.color.font_tertiary')])
            }
            .width('100%')
            .constraintSize({ minHeight: 56 })
            .padding({
              left: $r('sys.float.padding_level8'),
              right: $r('sys.float.padding_level8'),
              top: $r('sys.float.padding_level6'),
              bottom: $r('sys.float.padding_level6')
            })
            .interactiveRowStyles()
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => {
              this.searchQuery = '';
              this.showLanguageSheet = true;
            })
            .bindSheet($$this.showLanguageSheet, this.buildLanguageSheet(), this.languageSheetOptions())
          }
          .width('100%')
          .borderRadius($r('sys.float.corner_radius_level10'))
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .clip(true)
        }
        .width('100%')
        .constraintSize({ maxWidth: this.contentMaxWidth() })

        // ---- Translation Context / Prompt & Glossary Group ----
        ListItemGroup({
          header: this.buildSubHeader($r('app.string.subtitle_glossary'))
        }) {
          ListItem() {
            Column() {
              Row({ space: 12 }) {
                Column({ space: 2 }) {
                  Text($r('app.string.subtitle_glossary_row_title'))
                    .fontSize($r('sys.float.Body_S'))
                    .fontColor($r('sys.color.font_secondary'))
                  Text(this.singleLineInstructionSummary())
                    .width('100%')
                    .fontSize($r('sys.float.Body_M'))
                    .fontWeight(this.hasActiveInstruction() ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor(
                      this.hasActiveInstruction() ? $r('sys.color.font_primary') : $r('sys.color.font_tertiary')
                    )
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.hasActiveInstruction()) {
                  Text(this.matchedPresetLabel())
                    .fontSize($r('sys.float.Caption_M'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.brand'))
                    .constraintSize({ maxWidth: 112 })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .borderRadius(99)
                    .backgroundColor($r('app.color.accent_surface'))
                }

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.font_tertiary')])
              }
              .width('100%')
              .constraintSize({ minHeight: 56 })
              .padding({
                left: $r('sys.float.padding_level8'),
                right: $r('sys.float.padding_level8'),
                top: $r('sys.float.padding_level6'),
                bottom: $r('sys.float.padding_level6')
              })
              .interactiveRowStyles()
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                this.openGlossarySheet();
              })
              .bindSheet($$this.showGlossarySheet, this.buildGlossarySheet(), this.glossarySheetOptions())

              if (this.settings.promptPresets.length > 0) {
                Divider()
                  .margin({ left: 16, right: 16 })
                  .strokeWidth(0.5)
                  .color($r('sys.color.comp_divider'))

                Scroll() {
                  Row({ space: 8 }) {
                    Text($r('app.string.prompt_preset_none'))
                      .fontSize($r('sys.float.Caption_M'))
                      .fontWeight(!this.hasActiveInstruction() ? FontWeight.Medium : FontWeight.Regular)
                      .fontColor(
                        !this.hasActiveInstruction() ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary')
                      )
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                      .borderRadius(99)
                      .backgroundColor(
                        !this.hasActiveInstruction() ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary')
                      )
                      .onClick(() => {
                        this.onSystemInstruction('');
                      })

                    ForEach(this.settings.promptPresets, (preset: PromptPreset) => {
                      Text(preset.name)
                        .fontSize($r('sys.float.Caption_M'))
                        .fontWeight(this.isPresetActive(preset) ? FontWeight.Medium : FontWeight.Regular)
                        .fontColor(
                          this.isPresetActive(preset) ? $r('sys.color.font_on_primary') : $r('sys.color.font_primary')
                        )
                        .constraintSize({ maxWidth: 180 })
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                        .borderRadius(99)
                        .backgroundColor(
                          this.isPresetActive(preset) ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary')
                        )
                        .onClick(() => {
                          this.onSystemInstruction(preset.text);
                        })
                    }, (preset: PromptPreset) => `${preset.id}_${preset.name}`)
                  }
                  .padding({ left: 16, right: 16, top: 10, bottom: 12 })
                }
                .width('100%')
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .edgeEffect(EdgeEffect.Spring)
              }
            }
            .width('100%')
            .borderRadius($r('sys.float.corner_radius_level10'))
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .clip(true)
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: this.contentMaxWidth() })

        // ---- Audio Source Group ----
        ListItemGroup({
          header: this.buildSubHeader($r('app.string.subtitle_audio_source'))
        }) {
          ListItem() {
            Column() {
              this.buildAudioSourceRow(
                AudioSourceMode.MEDIA,
                $r('sys.symbol.speaker_wave_2_fill'),
                $r('app.string.audio_source_media'),
                $r('app.string.audio_source_media_desc')
              )
              Divider()
                .margin({ left: 68, right: 16 })
                .strokeWidth(0.5)
                .color($r('sys.color.comp_divider'))
              this.buildAudioSourceRow(
                AudioSourceMode.MIC,
                $r('sys.symbol.mic_fill'),
                $r('app.string.audio_source_mic'),
                $r('app.string.audio_source_mic_desc')
              )
              Divider()
                .margin({ left: 68, right: 16 })
                .strokeWidth(0.5)
                .color($r('sys.color.comp_divider'))
              this.buildAudioSourceRow(
                AudioSourceMode.MEDIA_AND_MIC,
                $r('sys.symbol.waveform_circle'),
                $r('app.string.audio_source_both'),
                $r('app.string.audio_source_both_desc')
              )
            }
            .width('100%')
            .borderRadius($r('sys.float.corner_radius_level10'))
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .clip(true)
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: this.contentMaxWidth() })

        // ---- Live Preview Group ----
        if (this.session.outputPreview.trim().length > 0 || this.session.inputPreview.trim().length > 0) {
          ListItemGroup({
            header: this.buildSubHeader($r('app.string.subtitle_preview'))
          }) {
            ListItem() {
              Column({ space: 10 }) {
                if (this.session.inputPreview.trim().length > 0) {
                  Column({ space: 4 }) {
                    if (this.session.outputPreview.trim().length > 0) {
                      Text($r('app.string.preview_source_label'))
                        .fontSize($r('sys.float.Caption_M'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('sys.color.font_tertiary'))
                    }
                    Text(this.session.inputPreview)
                      .width('100%')
                      .fontSize($r('sys.float.Body_M'))
                      .lineHeight(21)
                      .fontColor($r('sys.color.font_secondary'))
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                }
                if (this.session.inputPreview.trim().length > 0 && this.session.outputPreview.trim().length > 0) {
                  Divider()
                    .strokeWidth(0.5)
                    .color($r('sys.color.comp_divider'))
                }
                if (this.session.outputPreview.trim().length > 0) {
                  Column({ space: 4 }) {
                    if (this.session.inputPreview.trim().length > 0) {
                      Text($r('app.string.preview_translation_label'))
                        .fontSize($r('sys.float.Caption_M'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('sys.color.brand'))
                    }
                    Text(this.session.outputPreview)
                      .width('100%')
                      .fontSize($r('sys.float.Body_L'))
                      .fontWeight(FontWeight.Medium)
                      .lineHeight(25)
                      .fontColor($r('sys.color.font_primary'))
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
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
        }

        // ---- Export Markdown Action ----
        if (this.session.canExport && !this.isRunning()) {
          ListItem() {
            Column({ space: 10 }) {
              Button({ type: ButtonType.Capsule, stateEffect: true }) {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.square_and_arrow_down_1'))
                    .fontSize(18)
                    .fontColor([$r('sys.color.font_on_primary')])
                  Text($r('app.string.subtitle_export_md'))
                    .fontSize($r('sys.float.Body_L'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_on_primary'))
                }
              }
              .width('100%')
              .constraintSize({ maxWidth: 448 })
              .height(44)
              .buttonStyle(ButtonStyleMode.EMPHASIZED)
              .controlSize(ControlSize.NORMAL)
              .enabled(!this.exporting)
              .onClick(() => {
                this.handleExport();
              })

              if (this.exportMessage.length > 0) {
                Text(this.exportMessage)
                  .width('100%')
                  .fontSize($r('sys.float.Body_S'))
                  .fontColor($r('sys.color.font_secondary'))
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding($r('sys.float.padding_level8'))
            .borderRadius($r('sys.float.corner_radius_level10'))
            .backgroundColor($r('sys.color.comp_background_list_card'))
          }
          .width('100%')
          .constraintSize({ maxWidth: this.contentMaxWidth() })
        }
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
          mainTitle: $r('app.string.subtitle_title')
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
