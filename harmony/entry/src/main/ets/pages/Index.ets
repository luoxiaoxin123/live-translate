import { bundleManager, common } from '@kit.AbilityKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import {
  HdsTabs,
  HdsTabsController,
  hdsMaterial
} from '@kit.UIDesignKit';
import { LayoutStorageKeys } from '../entryability/EntryAbility';
import { AudioSourceMode } from '../model/AudioSourceMode';
import { PromptPreset } from '../model/PromptPreset';
import { UserSettings } from '../model/UserSettings';
import { ApiKeyStore } from '../data/ApiKeyStore';
import { UserSettingsRepository } from '../data/UserSettingsRepository';
import { SessionStatus, SessionUiState, SubtitleSessionManager } from '../service/SubtitleSessionManager';
import { AvailableUpdate, UpdateChecker } from '../update/UpdateChecker';
import { AppStrings } from '../util/AppStrings';
import { SubtitleView } from '../views/SubtitleView';
import { SettingsView } from '../views/SettingsView';

@Entry
@Component
struct Index {
  @StorageProp(LayoutStorageKeys.WIDTH_BREAKPOINT) widthBreakpoint: WidthBreakpoint = WidthBreakpoint.WIDTH_SM;

  @State private currentTab: number = 0;
  @State private settings: UserSettings = new UserSettings();
  @State private session: SessionUiState = new SessionUiState();
  @State private appVersion: string = '0.1.0';
  @State private availableUpdate: AvailableUpdate | null = null;
  @State private stopPreviewTick: number = 0;

  private readonly tabsController: HdsTabsController = new HdsTabsController();
  private readonly settingsRepo: UserSettingsRepository = UserSettingsRepository.getInstance();
  private readonly apiKeyStore: ApiKeyStore = ApiKeyStore.getInstance();
  private readonly sessionManager: SubtitleSessionManager = SubtitleSessionManager.getInstance();

  private readonly subtitleIconNormal: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.message'));
  private readonly subtitleIconSelected: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.message_fill'));
  private readonly settingsIconNormal: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.gearshape'));
  private readonly settingsIconSelected: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.gearshape_fill'));

  private unsubscribeSettings: (() => void) | null = null;
  private unsubscribeSession: (() => void) | null = null;
  private updateChecked: boolean = false;

  aboutToAppear(): void {
    this.appVersion = this.resolveVersionName();
    this.unsubscribeSettings = this.settingsRepo.subscribe((next: UserSettings) => {
      this.settings = next;
    });
    this.unsubscribeSession = this.sessionManager.subscribe((next: SessionUiState) => {
      this.session = next;
    });
    if (!this.updateChecked) {
      this.updateChecked = true;
      UpdateChecker.check(this.appVersion).then((update: AvailableUpdate | null) => {
        if (update !== null) {
          this.availableUpdate = update;
          this.showUpdateAlert(update);
        }
      });
    }
  }

  aboutToDisappear(): void {
    if (this.unsubscribeSettings !== null) {
      this.unsubscribeSettings();
      this.unsubscribeSettings = null;
    }
    if (this.unsubscribeSession !== null) {
      this.unsubscribeSession();
      this.unsubscribeSession = null;
    }
  }

  private resolveVersionName(): string {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      return info.versionName.length > 0 ? info.versionName : '0.1.0';
    } catch (_err) {
      return '0.1.0';
    }
  }

  private switchToTab(index: number): void {
    if (this.currentTab === 1 && index !== 1) {
      this.stopPreviewTick++;
    }
    this.currentTab = index;
    this.tabsController.changeIndex(index);
  }

  private isSessionRunning(): boolean {
    return this.session.status === SessionStatus.RUNNING || this.session.status === SessionStatus.STARTING;
  }

  private async handleStartSession(): Promise<void> {
    if (!this.apiKeyStore.hasApiKey()) {
      this.switchToTab(1);
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await this.sessionManager.startSession(context);
  }

  private async handleStopSession(): Promise<void> {
    await this.sessionManager.stopSession(AppStrings.get('status_stopped'), false);
  }

  private showUpdateAlert(update: AvailableUpdate): void {
    try {
      this.getUIContext().showAlertDialog({
        title: AppStrings.get('update_title'),
        message: AppStrings.format('update_summary', update.version, this.appVersion),
        autoCancel: true,
        primaryButton: {
          value: AppStrings.get('update_cancel'),
          action: () => {
            this.availableUpdate = null;
          }
        },
        secondaryButton: {
          value: AppStrings.get('update_download'),
          fontColor: $r('sys.color.brand'),
          action: () => {
            const url = update.url;
            this.availableUpdate = null;
            try {
              const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
              ctx.openLink(url, { appLinkingOnly: false }).catch((_err: Error) => {
              });
            } catch (_err) {
            }
          }
        }
      });
    } catch (_err) {
    }
  }

  build() {
    Column() {
      HdsTabs({
        barPosition: BarPosition.End,
        index: this.currentTab,
        controller: this.tabsController
      }) {
        TabContent() {
          SubtitleView({
            settings: this.settings,
            session: this.session,
            widthBreakpoint: this.widthBreakpoint,
            bottomClearanceVp: 108,
            onTargetLanguage: (code: string) => {
              this.settingsRepo.update((draft: UserSettings) => {
                draft.targetLanguageCode = code;
              });
            },
            onSystemInstruction: (text: string) => {
              this.settingsRepo.update((draft: UserSettings) => {
                draft.systemInstruction = UserSettings.normalizeSystemInstruction(text);
              });
            },
            onSavePromptPreset: (name: string, text: string): boolean => {
              const updated = PromptPreset.upsert(this.settings.promptPresets, name, text);
              if (updated === null) {
                return false;
              }
              this.settingsRepo.update((draft: UserSettings) => {
                draft.promptPresets = updated;
                draft.systemInstruction = UserSettings.normalizeSystemInstruction(text);
              });
              return true;
            },
            onDeletePromptPreset: (id: string) => {
              this.settingsRepo.update((draft: UserSettings) => {
                draft.promptPresets = PromptPreset.remove(draft.promptPresets, id);
              });
            },
            onAudioSource: (mode: AudioSourceMode) => {
              this.settingsRepo.update((draft: UserSettings) => {
                draft.audioSourceMode = mode;
              });
            },
            onStart: () => {
              this.handleStartSession();
            },
            onStop: () => {
              this.handleStopSession();
            },
            onOpenSettings: () => {
              this.switchToTab(1);
            }
          })
        }
        .tabBar(
          BottomTabBarStyle.of(
            {
              normal: this.subtitleIconNormal,
              selected: this.subtitleIconSelected
            },
            $r('app.string.tab_subtitle')
          )
        )

        TabContent() {
          SettingsView({
            settings: this.settings,
            sessionRunning: this.isSessionRunning(),
            stopPreviewTick: this.stopPreviewTick,
            appVersion: this.appVersion,
            widthBreakpoint: this.widthBreakpoint,
            bottomClearanceVp: 108,
            onUpdateSettings: (mutator: (draft: UserSettings) => void) => {
              this.settingsRepo.update(mutator);
            },
            onResetAppearance: () => {
              this.settingsRepo.resetSubtitleAppearance();
            }
          })
        }
        .tabBar(
          BottomTabBarStyle.of(
            {
              normal: this.settingsIconNormal,
              selected: this.settingsIconSelected
            },
            $r('app.string.tab_settings')
          )
        )
      }
      .vertical(false)
      .barOverlap(true)
      .scrollable(false)
      .divider(undefined)
      .barFloatingStyle({
        adaptToHandedness: true,
        barWidth: {
          smallWidth: 204,
          mediumWidth: 224,
          largeWidth: 244
        },
        barSideMargin: 16,
        barBottomMargin: 12,
        gradientMask: {
          maskColor: $r('sys.color.background_secondary')
        },
        systemMaterialEffect: {
          materialType: hdsMaterial.MaterialType.IMMERSIVE,
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        }
      })
      .onChange((index: number) => {
        if (this.currentTab === 1 && index !== 1) {
          this.stopPreviewTick++;
        }
        this.currentTab = index;
      })
      .width('100%')
      .height('100%')
      .backgroundColor($r('sys.color.background_secondary'))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
