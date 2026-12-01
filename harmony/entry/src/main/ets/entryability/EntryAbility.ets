import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppStrings } from '../util/AppStrings';
import { UserSettingsRepository } from '../data/UserSettingsRepository';
import { ApiKeyStore } from '../data/ApiKeyStore';
import { initOverlaySharedStorage } from '../overlay/OverlaySharedState';
import { SubtitleSessionManager } from '../service/SubtitleSessionManager';

const DOMAIN: number = 0x0001;
const TAG: string = 'EntryAbility';

export class LayoutStorageKeys {
  static readonly TOP_AVOID_VP: string = 'lt_top_avoid_vp';
  static readonly BOTTOM_AVOID_VP: string = 'lt_bottom_avoid_vp';
  static readonly WINDOW_WIDTH_VP: string = 'lt_window_width_vp';
  static readonly WIDTH_BREAKPOINT: string = 'lt_width_breakpoint';
}

export default class EntryAbility extends UIAbility {
  private mainWin: window.Window | null = null;

  onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Ability onCreate');
    AppStrings.init(this.context);
    initOverlaySharedStorage();
    AppStorage.setOrCreate<number>(LayoutStorageKeys.TOP_AVOID_VP, 0);
    AppStorage.setOrCreate<number>(LayoutStorageKeys.BOTTOM_AVOID_VP, 0);
    AppStorage.setOrCreate<number>(LayoutStorageKeys.WINDOW_WIDTH_VP, 400);
    AppStorage.setOrCreate<WidthBreakpoint>(LayoutStorageKeys.WIDTH_BREAKPOINT, WidthBreakpoint.WIDTH_SM);
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (_err) {
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageCreate');

    const initPromise = Promise.all([
      UserSettingsRepository.getInstance().init(this.context),
      ApiKeyStore.getInstance().init(this.context)
    ]);

    initPromise.then(() => {
      windowStage.loadContent('pages/Index', (err) => {
        if (err.code) {
          hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
          return;
        }
        this.configureMainWindow(windowStage);
      });
    }).catch((err: Error) => {
      hilog.error(DOMAIN, TAG, 'init stores failed: %{public}s', String(err));
      windowStage.loadContent('pages/Index', () => {
        this.configureMainWindow(windowStage);
      });
    });
  }

  private configureMainWindow(windowStage: window.WindowStage): void {
    try {
      const mainWindow = windowStage.getMainWindowSync();
      this.mainWin = mainWindow;
      const uiContext = mainWindow.getUIContext();

      // Keep standard system safe-area bounds so the HDS title bar never collides
      // with the status bar or tablet/PC window handle; the root container uses
      // expandSafeArea() to extend the solid system canvas edge-to-edge.
      const updateAvoidAreas = (): void => {
        try {
          const sysArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
          const navArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
          AppStorage.setOrCreate<number>(LayoutStorageKeys.TOP_AVOID_VP, uiContext.px2vp(sysArea.topRect.height));
          AppStorage.setOrCreate<number>(LayoutStorageKeys.BOTTOM_AVOID_VP, uiContext.px2vp(navArea.bottomRect.height));
        } catch (_err) {
        }
      };

      const updateWindowMetrics = (widthPx: number): void => {
        if (widthPx > 0) {
          AppStorage.setOrCreate<number>(LayoutStorageKeys.WINDOW_WIDTH_VP, uiContext.px2vp(widthPx));
        }
        try {
          const bp: WidthBreakpoint = uiContext.getWindowWidthBreakpoint();
          AppStorage.setOrCreate<WidthBreakpoint>(LayoutStorageKeys.WIDTH_BREAKPOINT, bp);
        } catch (_err) {
        }
      };

      updateAvoidAreas();
      const props = mainWindow.getWindowProperties();
      updateWindowMetrics(props.windowRect.width);

      mainWindow.on('avoidAreaChange', () => {
        updateAvoidAreas();
      });
      mainWindow.on('windowSizeChange', (size: window.Size) => {
        updateWindowMetrics(size.width);
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'configureMainWindow failed: %{public}s', String(err));
    }
  }

  onWindowStageDestroy(): void {
    if (this.mainWin !== null) {
      try {
        this.mainWin.off('avoidAreaChange');
        this.mainWin.off('windowSizeChange');
      } catch (_err) {
      }
      this.mainWin = null;
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onDestroy');
    SubtitleSessionManager.getInstance().stopSession();
  }
}
