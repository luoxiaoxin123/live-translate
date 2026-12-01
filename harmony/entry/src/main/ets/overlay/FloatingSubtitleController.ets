import { common } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { UserSettings } from '../model/UserSettings';
import { initOverlaySharedStorage, OverlayStorageKeys } from './OverlaySharedState';

const DOMAIN: number = 0x0001;
const TAG: string = 'FloatingSubtitleCtrl';

const MAIN_OVERLAY_NAME: string = 'live_translate_subtitle_overlay';
const UNLOCK_OVERLAY_NAME: string = 'live_translate_unlock_badge';

export type GeometryChangeCallback = (x: number, y: number, widthVp: number, heightVp: number) => void;

class ScreenMetrics {
  readonly widthPx: number;
  readonly heightPx: number;
  readonly density: number;

  constructor(widthPx: number, heightPx: number, density: number) {
    this.widthPx = widthPx;
    this.heightPx = heightPx;
    this.density = density;
  }
}

class LockAnchorPx {
  readonly centerX: number;
  readonly centerY: number;
  readonly sizePx: number;

  constructor(centerX: number, centerY: number, sizePx: number) {
    this.centerX = centerX;
    this.centerY = centerY;
    this.sizePx = sizePx;
  }
}

/**
 * Manages the global floating subtitle window (WindowType.TYPE_FLOAT) and its
 * companion touchable unlock badge window when click-through lock is active.
 */
export class FloatingSubtitleController {
  private static readonly MIN_WIDTH_VP: number = 200;
  private static readonly MIN_HEIGHT_VP: number = 84;
  private static readonly EDGE_MARGIN_VP: number = 8;
  private static readonly CONTROLS_AUTO_HIDE_MS: number = 5000;
  private static readonly LOCK_IDLE_DIM_DELAY_MS: number = 2500;
  private static readonly LOCK_BTN_SIZE_VP: number = 28;
  private static readonly LOCK_BTN_RADIUS_VP: number = 14;
  private static readonly PAD_H_VP: number = 12;
  private static readonly PAD_V_VP: number = 6;
  private static readonly BORDER_VP: number = 0.5;
  private static readonly CLOSE_BTN_W_VP: number = 28;
  private static readonly BTN_GAP_VP: number = 6;
  private static readonly UNLOCK_BACKDROP_THRESHOLD: number = 0.25;
  private static readonly UNLOCK_BACKDROP_MAX_ALPHA: number = 0.48;
  private static readonly LOCK_BTN_ID: string = 'overlay_lock_btn';

  private static instance: FloatingSubtitleController | null = null;

  private context: common.UIAbilityContext | null = null;
  private subtitleWin: window.Window | null = null;
  private unlockWin: window.Window | null = null;
  private onGeometryChanged: GeometryChangeCallback | null = null;
  private onCloseRequested: (() => void) | null = null;

  private settings: UserSettings = new UserSettings();
  private sameLanguageMode: boolean = false;
  private isLocked: boolean = false;
  private controlsVisible: boolean = false;

  private winX: number = 0;
  private winY: number = 0;
  private winW: number = 600;
  private winH: number = 240;
  private dragStartX: number = 0;
  private dragStartY: number = 0;
  private resizeStartW: number = 0;
  private resizeStartH: number = 0;
  private lockOffsetFromRightCenterPx: number = -1;
  private lockOffsetFromTopCenterPx: number = -1;
  private lockSizePx: number = -1;
  private unlockActualW: number = 0;
  private unlockActualH: number = 0;

  private hideControlsTimer: number = -1;
  private dimUnlockTimer: number = -1;
  private displayListenerRegistered: boolean = false;

  private readonly displayChangeCallback: (displayId: number) => void = (_displayId: number) => {
    this.clampAndApply(true);
  };

  static getInstance(): FloatingSubtitleController {
    if (FloatingSubtitleController.instance === null) {
      FloatingSubtitleController.instance = new FloatingSubtitleController();
    }
    return FloatingSubtitleController.instance;
  }

  async show(
    context: common.UIAbilityContext,
    initial: UserSettings,
    onGeometryChanged: GeometryChangeCallback,
    onCloseRequested: () => void
  ): Promise<void> {
    initOverlaySharedStorage();
    this.context = context;
    this.onGeometryChanged = onGeometryChanged;
    this.onCloseRequested = onCloseRequested;
    this.settings = initial.clone();

    if (this.subtitleWin !== null) {
      this.syncSettingsToStorage();
      await this.clampAndApply(true);
      await this.subtitleWin.showWindow();
      this.revealControlsTemporarily();
      return;
    }

    const metrics = this.getScreenMetrics();
    const desiredW = Math.round(initial.overlayWidthVp * metrics.density);
    const desiredH = Math.round(initial.overlayHeightVp * metrics.density);
    this.winW = this.clampWidthPx(desiredW, metrics);
    this.winH = this.clampHeightPx(desiredH, metrics);
    this.winX = initial.overlayX < 0
      ? Math.max(0, Math.round((metrics.widthPx - this.winW) / 2))
      : this.clampRange(initial.overlayX, 0, Math.max(0, metrics.widthPx - this.winW));
    this.winY = initial.overlayY < 0
      ? this.clampRange(Math.round(metrics.heightPx * 0.72), 0, Math.max(0, metrics.heightPx - this.winH))
      : this.clampRange(initial.overlayY, 0, Math.max(0, metrics.heightPx - this.winH));

    this.isLocked = false;
    this.sameLanguageMode = false;
    AppStorage.setOrCreate<string>(OverlayStorageKeys.INPUT_TEXT, '');
    AppStorage.setOrCreate<string>(OverlayStorageKeys.OUTPUT_TEXT, '');
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.LOCKED, false);
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.UNLOCK_DIMMED, false);
    this.syncSettingsToStorage();

    await this.destroyStaleWindow(MAIN_OVERLAY_NAME);
    await this.destroyStaleWindow(UNLOCK_OVERLAY_NAME);

    const config: window.Configuration = {
      name: MAIN_OVERLAY_NAME,
      windowType: window.WindowType.TYPE_FLOAT,
      ctx: context
    };

    const win = await window.createWindow(config);
    this.subtitleWin = win;

    await win.resize(this.winW, this.winH);
    await win.moveWindowTo(this.winX, this.winY);
    await win.setUIContent('pages/SubtitleOverlayPage');
    await this.applyFloatWindowChrome(win, 16, this.settings.backgroundAlpha >= 0.05);
    try {
      await win.setWindowFocusable(false);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setWindowFocusable(false) failed: %{public}s', String(err));
    }
    await win.showWindow();
    // Re-apply corner radius & shadow after showWindow() on devices that finalize
    // float window surface bounds on first show.
    await this.applyFloatWindowChrome(win, 16, this.settings.backgroundAlpha >= 0.05);

    this.registerDisplayListener();
    this.persistGeometry();
    this.revealControlsTemporarily();
    hilog.info(DOMAIN, TAG, 'Floating subtitle window shown %{public}dx%{public}d @ %{public}d,%{public}d',
      this.winW, this.winH, this.winX, this.winY);
  }

  private async applyFloatWindowChrome(
    win: window.Window,
    cornerRadiusVp: number,
    enableShadow: boolean
  ): Promise<void> {
    try {
      win.setWindowBackgroundColor('#00000000');
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setWindowBackgroundColor failed: %{public}s', String(err));
    }
    try {
      await win.setWindowCornerRadius(cornerRadiusVp);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setWindowCornerRadius failed: %{public}s', String(err));
    }
    try {
      win.setWindowShadowRadius(enableShadow ? 24 : 0);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setWindowShadowRadius failed: %{public}s', String(err));
    }
  }

  updateSettings(next: UserSettings): void {
    this.settings = next.clone();
    this.syncSettingsToStorage();
    if (this.subtitleWin !== null) {
      this.applyFloatWindowChrome(this.subtitleWin, 16, this.settings.backgroundAlpha >= 0.05).catch(() => {});
      this.clampAndApply(false);
    }
  }

  setSameLanguageMode(enabled: boolean): void {
    if (this.sameLanguageMode === enabled) {
      return;
    }
    this.sameLanguageMode = enabled;
    this.syncSettingsToStorage();
  }

  updateTranscripts(input: string | null, output: string | null): void {
    if (input !== null) {
      AppStorage.setOrCreate<string>(OverlayStorageKeys.INPUT_TEXT, input);
    }
    if (output !== null) {
      AppStorage.setOrCreate<string>(OverlayStorageKeys.OUTPUT_TEXT, output);
    }
  }

  async hide(): Promise<void> {
    this.clearTimers();
    this.unregisterDisplayListener();
    this.controlsVisible = false;
    this.isLocked = false;
    this.sameLanguageMode = false;
    this.lockOffsetFromRightCenterPx = -1;
    this.lockOffsetFromTopCenterPx = -1;
    this.lockSizePx = -1;

    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.LOCKED, false);
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.CONTROLS_VISIBLE, false);
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.UNLOCK_DIMMED, false);
    AppStorage.setOrCreate<string>(OverlayStorageKeys.INPUT_TEXT, '');
    AppStorage.setOrCreate<string>(OverlayStorageKeys.OUTPUT_TEXT, '');

    await this.removeUnlockWindow();

    const win = this.subtitleWin;
    this.subtitleWin = null;
    if (win !== null) {
      try {
        await win.destroyWindow();
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'destroyWindow(subtitle) failed: %{public}s', String(err));
      }
    }
  }

  // ---- Interactions triggered from SubtitleOverlayPage & OverlayUnlockPage ----

  onCaptionTapped(): void {
    if (this.isLocked || this.subtitleWin === null) {
      return;
    }
    if (this.controlsVisible) {
      this.clearHideControlsTimer();
      this.setControlsVisible(false);
    } else {
      this.revealControlsTemporarily();
    }
  }

  beginMoveGesture(): void {
    if (this.isLocked || this.subtitleWin === null) {
      return;
    }
    this.holdControlsVisible();
    this.dragStartX = this.winX;
    this.dragStartY = this.winY;
  }

  updateMoveGesture(deltaVpX: number, deltaVpY: number): void {
    if (this.isLocked || this.subtitleWin === null) {
      return;
    }
    const metrics = this.getScreenMetrics();
    const dxPx = Math.round(deltaVpX * metrics.density);
    const dyPx = Math.round(deltaVpY * metrics.density);
    const nextX = this.clampRange(this.dragStartX + dxPx, 0, Math.max(0, metrics.widthPx - this.winW));
    const nextY = this.clampRange(this.dragStartY + dyPx, 0, Math.max(0, metrics.heightPx - this.winH));
    if (nextX === this.winX && nextY === this.winY) {
      return;
    }
    this.winX = nextX;
    this.winY = nextY;
    this.subtitleWin.moveWindowTo(this.winX, this.winY).catch((_err: Error) => {
    });
  }

  endMoveGesture(): void {
    if (this.isLocked || this.subtitleWin === null) {
      return;
    }
    this.clampAndApply(true);
    this.scheduleControlsHide();
  }

  beginResizeGesture(): void {
    if (this.isLocked || this.subtitleWin === null) {
      return;
    }
    this.resizeStartW = this.winW;
    this.resizeStartH = this.winH;
  }

  updateResizeGesture(deltaVpX: number, deltaVpY: number): void {
    if (this.isLocked || this.subtitleWin === null) {
      return;
    }
    const metrics = this.getScreenMetrics();
    const dwPx = Math.round(deltaVpX * metrics.density);
    const dhPx = Math.round(deltaVpY * metrics.density);
    const minW = Math.round(FloatingSubtitleController.MIN_WIDTH_VP * metrics.density);
    const minH = Math.round(FloatingSubtitleController.MIN_HEIGHT_VP * metrics.density);
    const marginPx = Math.round(FloatingSubtitleController.EDGE_MARGIN_VP * metrics.density);
    const maxW = Math.max(minW, metrics.widthPx - this.winX - marginPx);
    const maxH = Math.max(minH, Math.min(Math.round(metrics.heightPx * 0.5), metrics.heightPx - this.winY - marginPx));

    const nextW = this.clampRange(this.resizeStartW + dwPx, minW, maxW);
    const nextH = this.clampRange(this.resizeStartH + dhPx, minH, maxH);
    if (nextW === this.winW && nextH === this.winH) {
      return;
    }
    this.winW = nextW;
    this.winH = nextH;
    this.subtitleWin.resize(this.winW, this.winH).catch((_err: Error) => {
    });
  }

  endResizeGesture(): void {
    if (this.isLocked || this.subtitleWin === null) {
      return;
    }
    this.clampAndApply(true);
  }

  async requestLock(): Promise<void> {
    if (this.isLocked || this.subtitleWin === null || this.context === null) {
      return;
    }
    const createdUnlock = await this.createUnlockWindow();
    if (!createdUnlock) {
      // Never leave main subtitle window stuck untouchable if unlock badge fails.
      return;
    }
    try {
      await this.subtitleWin.setWindowTouchable(false);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'setWindowTouchable(false) failed: %{public}s', String(err));
      await this.removeUnlockWindow();
      return;
    }
    this.isLocked = true;
    this.clearHideControlsTimer();
    this.setControlsVisible(false);
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.LOCKED, true);
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.UNLOCK_DIMMED, false);
    this.scheduleDimUnlock();
  }

  async requestUnlock(): Promise<void> {
    if (!this.isLocked) {
      return;
    }
    this.isLocked = false;
    this.clearDimUnlockTimer();
    await this.removeUnlockWindow();
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.LOCKED, false);
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.UNLOCK_DIMMED, false);
    if (this.subtitleWin !== null) {
      try {
        await this.subtitleWin.setWindowTouchable(true);
      } catch (err) {
        hilog.error(DOMAIN, TAG, 'setWindowTouchable(true) failed: %{public}s', String(err));
      }
    }
    this.revealControlsTemporarily();
  }

  requestClose(): void {
    if (this.onCloseRequested !== null) {
      this.onCloseRequested();
    }
  }

  // ---- Internal helpers ----

  private revealControlsTemporarily(): void {
    if (this.isLocked || this.subtitleWin === null) {
      return;
    }
    this.setControlsVisible(true);
    this.scheduleControlsHide();
  }

  private holdControlsVisible(): void {
    if (this.isLocked) {
      return;
    }
    this.clearHideControlsTimer();
    this.setControlsVisible(true);
  }

  private scheduleControlsHide(): void {
    this.clearHideControlsTimer();
    this.hideControlsTimer = setTimeout(() => {
      this.hideControlsTimer = -1;
      if (!this.isLocked) {
        this.setControlsVisible(false);
      }
    }, FloatingSubtitleController.CONTROLS_AUTO_HIDE_MS);
  }

  private scheduleDimUnlock(): void {
    this.clearDimUnlockTimer();
    this.dimUnlockTimer = setTimeout(() => {
      this.dimUnlockTimer = -1;
      if (this.isLocked) {
        AppStorage.setOrCreate<boolean>(OverlayStorageKeys.UNLOCK_DIMMED, true);
      }
    }, FloatingSubtitleController.LOCK_IDLE_DIM_DELAY_MS);
  }

  private setControlsVisible(visible: boolean): void {
    this.controlsVisible = visible;
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.CONTROLS_VISIBLE, visible);
  }

  private syncSettingsToStorage(): void {
    const effectiveBilingual = this.settings.bilingual && !this.sameLanguageMode;
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.BILINGUAL, effectiveBilingual);
    AppStorage.setOrCreate<number>(OverlayStorageKeys.FONT_SIZE_FP, this.settings.fontSizeFp);
    AppStorage.setOrCreate<number>(OverlayStorageKeys.BG_ALPHA, this.settings.backgroundAlpha);
    AppStorage.setOrCreate<boolean>(OverlayStorageKeys.IMMERSIVE_GLASS, this.settings.immersiveOverlay);
    AppStorage.setOrCreate<number>(
      OverlayStorageKeys.UNLOCK_BACKDROP_ALPHA,
      this.computeUnlockBackdropAlpha(this.settings.backgroundAlpha)
    );
  }

  private computeUnlockBackdropAlpha(userAlpha: number): number {
    const clamped = Math.max(0, Math.min(1, userAlpha));
    if (clamped >= FloatingSubtitleController.UNLOCK_BACKDROP_THRESHOLD) {
      return 0;
    }
    return ((FloatingSubtitleController.UNLOCK_BACKDROP_THRESHOLD - clamped) /
      FloatingSubtitleController.UNLOCK_BACKDROP_THRESHOLD) * FloatingSubtitleController.UNLOCK_BACKDROP_MAX_ALPHA;
  }

  private async createUnlockWindow(): Promise<boolean> {
    if (this.context === null) {
      return false;
    }
    await this.removeUnlockWindow();
    const metrics = this.getScreenMetrics();
    const anchor = this.resolveLockAnchor(metrics);
    const badgeSize = anchor.sizePx;

    try {
      const cfg: window.Configuration = {
        name: UNLOCK_OVERLAY_NAME,
        windowType: window.WindowType.TYPE_FLOAT,
        ctx: this.context
      };
      const win = await window.createWindow(cfg);
      this.unlockWin = win;
      await win.resize(badgeSize, badgeSize);
      const actualRect = this.readWindowSize(win, badgeSize, badgeSize);
      this.unlockActualW = actualRect[0];
      this.unlockActualH = actualRect[1];
      const pos = this.centerUnlockWindow(metrics, anchor.centerX, anchor.centerY, this.unlockActualW, this.unlockActualH);
      await win.moveWindowTo(pos[0], pos[1]);
      await win.setUIContent('pages/OverlayUnlockPage');
      const cornerVp = this.unlockCornerRadiusVp(metrics, this.unlockActualW, this.unlockActualH);
      await this.applyFloatWindowChrome(win, cornerVp, false);
      try {
        await win.setWindowFocusable(false);
      } catch (_err) {
      }
      await win.showWindow();
      const postRect = this.readWindowSize(win, this.unlockActualW, this.unlockActualH);
      if (postRect[0] !== this.unlockActualW || postRect[1] !== this.unlockActualH) {
        this.unlockActualW = postRect[0];
        this.unlockActualH = postRect[1];
        const adjusted = this.centerUnlockWindow(metrics, anchor.centerX, anchor.centerY, this.unlockActualW, this.unlockActualH);
        await win.moveWindowTo(adjusted[0], adjusted[1]);
      }
      const postCornerVp = this.unlockCornerRadiusVp(metrics, this.unlockActualW, this.unlockActualH);
      await this.applyFloatWindowChrome(win, postCornerVp, false);
      return true;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'createUnlockWindow failed: %{public}s', String(err));
      await this.removeUnlockWindow();
      return false;
    }
  }

  private async removeUnlockWindow(): Promise<void> {
    const win = this.unlockWin;
    this.unlockWin = null;
    this.unlockActualW = 0;
    this.unlockActualH = 0;
    if (win !== null) {
      try {
        await win.destroyWindow();
      } catch (_err) {
      }
    }
  }

  private readWindowSize(win: window.Window, fallbackW: number, fallbackH: number): Array<number> {
    try {
      const rect = win.getWindowProperties().windowRect;
      if (rect.width > 0 && rect.height > 0) {
        return [rect.width, rect.height];
      }
    } catch (_err) {
    }
    return [fallbackW, fallbackH];
  }

  private unlockCornerRadiusVp(metrics: ScreenMetrics, actualW: number, actualH: number): number {
    // Only apply circular window corner radius when the surface closely matches
    // the 28vp circular badge; if a desktop WM clamps to a larger minimum size,
    // leave the transparent surface unclipped and let OverlayUnlockPage draw the circle.
    if (Math.abs(actualW - actualH) <= 2) {
      const radiusVp = Math.min(actualW, actualH) / (2 * Math.max(0.5, metrics.density));
      return Math.max(FloatingSubtitleController.LOCK_BTN_RADIUS_VP, radiusVp);
    }
    return 0;
  }

  private syncSubtitleWinRect(): void {
    const win = this.subtitleWin;
    if (win === null) {
      return;
    }
    try {
      const rect = win.getWindowProperties().windowRect;
      if (rect.width > 0 && rect.height > 0) {
        this.winX = rect.left;
        this.winY = rect.top;
        this.winW = rect.width;
        this.winH = rect.height;
      }
    } catch (_err) {
    }
  }

  private resolveLockAnchor(metrics: ScreenMetrics): LockAnchorPx {
    this.syncSubtitleWinRect();
    const win = this.subtitleWin;
    if (win !== null) {
      try {
        const info = win.getUIContext().getComponentUtils().getRectangleById(FloatingSubtitleController.LOCK_BTN_ID);
        if (info.size.width > 0 && info.size.height > 0) {
          const sizePx = Math.max(1, Math.round(Math.min(info.size.width, info.size.height)));
          const centerLocalX = info.windowOffset.x + info.size.width / 2;
          const centerLocalY = info.windowOffset.y + info.size.height / 2;
          this.lockSizePx = sizePx;
          this.lockOffsetFromRightCenterPx = this.winW - centerLocalX;
          this.lockOffsetFromTopCenterPx = centerLocalY;
          return new LockAnchorPx(
            Math.round(this.winX + centerLocalX),
            Math.round(this.winY + centerLocalY),
            sizePx
          );
        }
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'getRectangleById(overlay_lock_btn) failed: %{public}s', String(err));
      }
    }
    return this.computeFallbackLockAnchor(metrics);
  }

  private computeFallbackLockAnchor(metrics: ScreenMetrics): LockAnchorPx {
    const sizePx = this.lockSizePx > 0
      ? this.lockSizePx
      : Math.round(FloatingSubtitleController.LOCK_BTN_SIZE_VP * metrics.density);
    if (this.lockOffsetFromRightCenterPx > 0 && this.lockOffsetFromTopCenterPx > 0) {
      return new LockAnchorPx(
        Math.round(this.winX + this.winW - this.lockOffsetFromRightCenterPx),
        Math.round(this.winY + this.lockOffsetFromTopCenterPx),
        sizePx
      );
    }
    const borderPx = (this.settings.backgroundAlpha >= 0.05 || this.settings.immersiveOverlay)
      ? FloatingSubtitleController.BORDER_VP * metrics.density
      : 0;
    const padH = FloatingSubtitleController.PAD_H_VP * metrics.density;
    const padV = FloatingSubtitleController.PAD_V_VP * metrics.density;
    const closeW = FloatingSubtitleController.CLOSE_BTN_W_VP * metrics.density;
    const lockW = FloatingSubtitleController.LOCK_BTN_SIZE_VP * metrics.density;
    const gap = FloatingSubtitleController.BTN_GAP_VP * metrics.density;

    const anchorCenterX = Math.round(this.winX + this.winW - borderPx - padH - closeW - gap - lockW / 2);
    const anchorCenterY = Math.round(this.winY + borderPx + padV + lockW / 2);
    return new LockAnchorPx(anchorCenterX, anchorCenterY, sizePx);
  }

  private centerUnlockWindow(
    metrics: ScreenMetrics,
    centerX: number,
    centerY: number,
    winW: number,
    winH: number
  ): Array<number> {
    const x = this.clampRange(Math.round(centerX - winW / 2), 0, Math.max(0, metrics.widthPx - winW));
    const y = this.clampRange(Math.round(centerY - winH / 2), 0, Math.max(0, metrics.heightPx - winH));
    return [x, y];
  }

  private async clampAndApply(persist: boolean): Promise<void> {
    const win = this.subtitleWin;
    if (win === null) {
      return;
    }
    const metrics = this.getScreenMetrics();
    const nextW = this.clampWidthPx(this.winW, metrics);
    const nextH = this.clampHeightPx(this.winH, metrics);
    const nextX = this.clampRange(this.winX, 0, Math.max(0, metrics.widthPx - nextW));
    const nextY = this.clampRange(this.winY, 0, Math.max(0, metrics.heightPx - nextH));

    this.winW = nextW;
    this.winH = nextH;
    this.winX = nextX;
    this.winY = nextY;

    try {
      await win.resize(this.winW, this.winH);
      await win.moveWindowTo(this.winX, this.winY);
    } catch (_err) {
    }

    if (this.isLocked && this.unlockWin !== null) {
      const anchor = this.computeFallbackLockAnchor(metrics);
      const unlockW = this.unlockActualW > 0 ? this.unlockActualW : anchor.sizePx;
      const unlockH = this.unlockActualH > 0 ? this.unlockActualH : anchor.sizePx;
      const pos = this.centerUnlockWindow(metrics, anchor.centerX, anchor.centerY, unlockW, unlockH);
      this.unlockWin.moveWindowTo(pos[0], pos[1]).catch((_err: Error) => {
      });
    }

    if (persist) {
      this.persistGeometry();
    }
  }

  private persistGeometry(): void {
    if (this.onGeometryChanged === null) {
      return;
    }
    const metrics = this.getScreenMetrics();
    const d = Math.max(0.5, metrics.density);
    const widthVp = Math.max(1, Math.round(this.winW / d));
    const heightVp = Math.max(1, Math.round(this.winH / d));
    this.onGeometryChanged(this.winX, this.winY, widthVp, heightVp);
  }

  private getScreenMetrics(): ScreenMetrics {
    try {
      const disp = display.getDefaultDisplaySync();
      const density = disp.densityPixels > 0 ? disp.densityPixels : 3;
      return new ScreenMetrics(disp.width, disp.height, density);
    } catch (_err) {
      return new ScreenMetrics(1260, 2720, 3);
    }
  }

  private clampWidthPx(widthPx: number, metrics: ScreenMetrics): number {
    const minW = Math.min(Math.round(FloatingSubtitleController.MIN_WIDTH_VP * metrics.density), metrics.widthPx);
    const margin = Math.round(FloatingSubtitleController.EDGE_MARGIN_VP * metrics.density);
    const maxW = Math.max(minW, metrics.widthPx - margin);
    return this.clampRange(widthPx, minW, maxW);
  }

  private clampHeightPx(heightPx: number, metrics: ScreenMetrics): number {
    const minH = Math.min(Math.round(FloatingSubtitleController.MIN_HEIGHT_VP * metrics.density), metrics.heightPx);
    const margin = Math.round(FloatingSubtitleController.EDGE_MARGIN_VP * metrics.density);
    const maxH = Math.max(minH, Math.min(Math.round(metrics.heightPx * 0.5), metrics.heightPx - margin));
    return this.clampRange(heightPx, minH, maxH);
  }

  private clampRange(value: number, low: number, high: number): number {
    if (high < low) {
      return low;
    }
    if (value < low) {
      return low;
    }
    if (value > high) {
      return high;
    }
    return value;
  }

  private async destroyStaleWindow(name: string): Promise<void> {
    try {
      const existing = window.findWindow(name);
      await existing.destroyWindow();
    } catch (_err) {
    }
  }

  private registerDisplayListener(): void {
    if (this.displayListenerRegistered) {
      return;
    }
    try {
      display.on('change', this.displayChangeCallback);
      this.displayListenerRegistered = true;
    } catch (_err) {
    }
  }

  private unregisterDisplayListener(): void {
    if (!this.displayListenerRegistered) {
      return;
    }
    this.displayListenerRegistered = false;
    try {
      display.off('change', this.displayChangeCallback);
    } catch (_err) {
    }
  }

  private clearHideControlsTimer(): void {
    if (this.hideControlsTimer !== -1) {
      clearTimeout(this.hideControlsTimer);
      this.hideControlsTimer = -1;
    }
  }

  private clearDimUnlockTimer(): void {
    if (this.dimUnlockTimer !== -1) {
      clearTimeout(this.dimUnlockTimer);
      this.dimUnlockTimer = -1;
    }
  }

  private clearTimers(): void {
    this.clearHideControlsTimer();
    this.clearDimUnlockTimer();
  }
}
