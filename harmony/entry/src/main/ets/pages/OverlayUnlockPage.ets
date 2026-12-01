import { FloatingSubtitleController } from '../overlay/FloatingSubtitleController';
import { OverlayStorageKeys } from '../overlay/OverlaySharedState';

/**
 * Circular touchable floating padlock window positioned pixel-for-pixel over
 * the locked subtitle overlay's lock button. One tap unlocks click-through mode.
 */
@Entry
@Component
struct OverlayUnlockPage {
  @StorageProp(OverlayStorageKeys.UNLOCK_DIMMED) dimmed: boolean = false;
  @StorageProp(OverlayStorageKeys.UNLOCK_BACKDROP_ALPHA) backdropAlpha: number = 0;

  private readonly controller: FloatingSubtitleController = FloatingSubtitleController.getInstance();

  private circleBackgroundColor(): string {
    if (this.backdropAlpha > 0.005) {
      return `rgba(14, 17, 24, ${this.backdropAlpha.toFixed(3)})`;
    }
    // Match SubtitleOverlayPage's unlocked circular lock button fill.
    return 'rgba(255, 255, 255, 0.12)';
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.lock_fill'))
          .fontSize(14)
          .fontColor(['rgba(255, 255, 255, 0.92)'])
      }
      .width(28)
      .height(28)
      .borderRadius(14)
      .clip(true)
      .backgroundColor(this.circleBackgroundColor())
      .opacity(this.dimmed ? 0.55 : 1.0)
      .animation({ duration: 240, curve: Curve.EaseOut })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Transparent)
    .onClick(() => {
      this.controller.requestUnlock();
    })
  }
}
